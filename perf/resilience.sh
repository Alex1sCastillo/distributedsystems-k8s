#!/usr/bin/env bash
# Pruebas de resiliencia portadas de la practica en Compose a Kubernetes.
# Arranca la sonda (perf/probe.sh) en segundo plano, inyecta la falla, espera la recuperacion y resume.
# Uso: bash perf/resilience.sh <escenario> [duracion_s]
# Escenarios: web-pod api-pod traefik-pod proxysql-pod galera-primary mongo-primary redis-master
#             rabbitmq-pod worker-all node-drain node-loss
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
SCENARIO="${1:?indica el escenario (ver cabecera del script)}"
DURATION="${2:-120}"
# Toda la salida (eventos y resumen) queda tambien en perf/results/ para la evidencia.
mkdir -p perf/results; exec > >(tee "perf/results/res-${SCENARIO}-$(date +%Y%m%d-%H%M%S).txt") 2>&1
say() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
first_pod() { kubectl -n "$1" get pods -l "$2" -o jsonpath='{.items[0].metadata.name}'; }

bash perf/probe.sh -d "$DURATION" -n "res-${SCENARIO}" -q &
PROBE=$!
sleep 10
say "Inyectando falla: $SCENARIO"
case "$SCENARIO" in
  web-pod)      kubectl -n store delete pod "$(first_pod store app.kubernetes.io/name=store-web)" --wait=false ;;
  api-pod)      kubectl -n store delete pod "$(first_pod store app.kubernetes.io/name=store-api)" --wait=false ;;
  traefik-pod)  kubectl -n kube-system delete pod "$(first_pod kube-system app.kubernetes.io/name=traefik)" --wait=false ;;
  proxysql-pod) kubectl -n mariadb delete pod "$(first_pod mariadb app.kubernetes.io/name=proxysql)" --wait=false ;;
  galera-primary)
    primary="$(kubectl -n mariadb get mariadb store-galera -o jsonpath='{.status.currentPrimary}')"
    say "Primario actual de Galera (segun el operador): ${primary:-desconocido}"
    case "$primary" in store-galera-[0-9]) ;; *) primary=store-galera-0 ;; esac
    kubectl -n mariadb delete pod "$primary" --wait=false ;;
  mongo-primary)
    primary="$(kubectl -n mongodb exec store-mongo-0 -c mongod -- mongosh --quiet --eval 'db.hello().primary' 2>/dev/null | cut -d. -f1 || true)"
primary=$(printf "%s\n" "$primary" | grep -oE "store-mongo-[0-9]+" | tail -n1)
    say "Primario actual de MongoDB: ${primary:-desconocido}"
    kubectl -n mongodb delete pod "${primary:-store-mongo-0}" --wait=false ;;
  redis-master)
    ip="$(kubectl -n redis exec redis-sentinel-0 -- redis-cli -p 26379 SENTINEL get-master-addr-by-name myMaster | head -1 | tr -d '\r')"
    pod="$(kubectl -n redis get pods -o wide --no-headers | awk -v ip="$ip" '{for(i=1;i<=NF;i++) if($i==ip) print $1}')"
    say "Maestro de Redis: $pod ($ip)"
    kubectl -n redis delete pod "$pod" --wait=false ;;
  rabbitmq-pod) kubectl -n messaging delete pod rabbitmq-server-0 --wait=false ;;
  worker-all)
    kubectl -n store scale deploy/store-worker --replicas=0
    say "Workers detenidos 60 s: las resenas se acumulan en la cola (no se pierden)"
    sleep 60
    kubectl -n store scale deploy/store-worker --replicas=2 ;;
  node-drain)
    NODE="${NODE:-k3s-vm2}"
    kubectl drain "$NODE" --ignore-daemonsets --delete-emptydir-data --timeout=5m || true
    sleep $(( DURATION / 2 ))
    kubectl uncordon "$NODE" ;;
  node-loss)
    say "PRUEBA MANUAL: apaga ahora el nodo (VM k3s-vm2 en la PC, o 'sudo systemctl stop k3s' en la laptop)."
    BACK="$(date -d "@$(( $(date +%s) + DURATION - 90 ))" +%H:%M:%S)"
    say "La sonda sigue midiendo. Vuelve a encender el nodo a las ${BACK} (deja ~1 min para que se recupere)."
    ;;
  *) echo "Escenario desconocido: $SCENARIO"; kill "$PROBE"; exit 1 ;;
esac
wait "$PROBE"
say "Estado final de los pods:"
kubectl get pods -A -o wide | grep -E 'store|mariadb|mongodb|redis|messaging' | grep -v Completed | awk '{print $1, $2, $3, $4, $8}' | column -t
