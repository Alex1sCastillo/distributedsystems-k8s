#!/usr/bin/env bash
# Verificacion base del cluster (equivalente a lab/checks.sh de la practica en Compose).
# Uso: bash perf/checks-k8s.sh      (necesita KUBECONFIG apuntando al cluster y tienda.lab en /etc/hosts)
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
PASSFILE="$HOME/.config/store-lab/passwords.env"; [ -f "$PASSFILE" ] && source "$PASSFILE"
ok=0; bad=0
pass() { printf '  [OK]     %s\n' "$1"; ok=$((ok + 1)); }
fail() { printf '  [FALLA]  %s\n' "$1"; bad=$((bad + 1)); }
info() { printf '           %s\n' "$1"; }
mkdir -p perf/results; exec > >(tee "perf/results/checks-$(date +%Y%m%d-%H%M%S).txt") 2>&1
echo "Verificacion base K3s - $(date '+%Y-%m-%d %H:%M:%S')"

echo; echo "== 1. Nodos"
ready=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"' | wc -l)
[ "$ready" -eq 3 ] && pass "3 nodos Ready" || fail "$ready de 3 nodos Ready"
kubectl get nodes -o custom-columns=NODO:.metadata.name,ESTADO:.status.conditions[-1].type,IP:.status.addresses[0].address,ENLACE:.metadata.labels.lab\\.store/link --no-headers | sed 's/^/           /'

echo; echo "== 2. Flux (GitOps)"
notready=$(flux get kustomizations --no-header 2>/dev/null | grep -v -w True | grep -v suspended | wc -l)
[ "$notready" -eq 0 ] && pass "todas las Kustomizations de Flux en Ready" || fail "$notready Kustomizations sin Ready (flux get kustomizations)"

echo; echo "== 3. Pods"
badpods=$(kubectl get pods -A --no-headers | grep -v -E 'Running|Completed' | wc -l)
[ "$badpods" -eq 0 ] && pass "todos los pods Running o Completed" || { fail "$badpods pods en otro estado"; kubectl get pods -A --no-headers | grep -v -E 'Running|Completed' | sed 's/^/           /'; }
for d in store-web store-api store-worker; do
  nodes=$(kubectl -n store get pods -l app.kubernetes.io/name=$d -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | sort -u | wc -l)
  info "$d repartido en $nodes nodo(s)"
done

echo; echo "== 4. API de punta a punta (IP virtual -> Traefik -> web -> API)"
code=$(curl -s -o /dev/null -m 5 -w '%{http_code}' http://tienda.lab/api/health)
[ "$code" = 200 ] && pass "GET http://tienda.lab/api/health -> 200" || fail "GET /api/health -> $code"
webs=$(for i in $(seq 1 15); do curl -s -D - -o /dev/null http://tienda.lab/api/ | tr -d '\r' | awk -F': ' 'tolower($1)=="x-web-node"{print $2}'; done | sort -u | wc -l)
apis=$(for i in $(seq 1 15); do curl -s -D - -o /dev/null http://tienda.lab/api/ | tr -d '\r' | awk -F': ' 'tolower($1)=="x-app-node"{print $2}'; done | sort -u | wc -l)
[ "$webs" -ge 2 ] && pass "las peticiones se repartieron entre $webs pods web" || fail "solo $webs pod web respondio"
[ "$apis" -ge 2 ] && pass "las peticiones se repartieron entre $apis pods de API" || fail "solo $apis pod de API respondio"
tls=$(curl -s -k -o /dev/null -m 5 -w '%{http_code}' https://tienda.lab/)
[ "$tls" = 200 ] && pass "HTTPS (cert-manager) responde 200" || fail "HTTPS -> $tls"

echo; echo "== 5. MariaDB Galera"
st=$(kubectl -n mariadb get mariadb store-galera -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
[ "$st" = True ] && pass "MariaDB store-galera Ready (primario: $(kubectl -n mariadb get mariadb store-galera -o jsonpath='{.status.currentPrimary}'))" || fail "MariaDB no esta Ready"
if [ -n "${MARIADB_ROOT_PASSWORD:-}" ]; then
  size=$(kubectl -n mariadb exec store-galera-0 -c mariadb -- mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -N -e "SHOW STATUS LIKE 'wsrep_cluster_size'" 2>/dev/null | awk '{print $2}')
  [ "$size" = 3 ] && pass "wsrep_cluster_size = 3" || fail "wsrep_cluster_size = ${size:-?}"
fi

echo; echo "== 6. ProxySQL (lecturas y escrituras)"
if [ -n "${PROXYSQL_RADMIN_PASSWORD:-}" ]; then
  pod=$(kubectl -n mariadb get pods -l app.kubernetes.io/name=proxysql -o jsonpath='{.items[0].metadata.name}')
  rows=$(kubectl -n mariadb exec "$pod" -- mysql -h127.0.0.1 -P6032 -uradmin -p"$PROXYSQL_RADMIN_PASSWORD" -N -e "SELECT hostgroup_id, hostname, status FROM runtime_mysql_servers ORDER BY hostgroup_id" 2>/dev/null)
  online=$(echo "$rows" | grep -c ONLINE)
  [ "$online" -ge 3 ] && pass "$online entradas ONLINE en runtime_mysql_servers" || fail "solo $online entradas ONLINE"
  echo "$rows" | sed 's/store-galera-\([0-9]\)\.[^ \t]*/store-galera-\1/; s/^/           /'
fi

echo; echo "== 7. MongoDB replica set"
hello=$(kubectl -n mongodb exec store-mongo-0 -c mongod -- mongosh --quiet --eval 'JSON.stringify({p: db.hello().primary, h: db.hello().hosts.length})' 2>/dev/null | tail -1)
echo "$hello" | grep -q '"h":3' && pass "replica set con 3 miembros, primario: $(echo "$hello" | sed 's/.*"p":"\([^".]*\).*/\1/')" || fail "replica set: ${hello:-sin respuesta}"

echo; echo "== 8. Redis + Sentinel"
master=$(kubectl -n redis exec redis-sentinel-0 -- redis-cli -p 26379 SENTINEL get-master-addr-by-name myMaster 2>/dev/null | head -1)
[ -n "$master" ] && pass "Sentinel conoce al maestro ($master)" || fail "Sentinel no devuelve maestro"
curl -s -o /dev/null -X POST http://tienda.lab/api/cache/clear
c1=$(curl -s -D - -o /dev/null http://tienda.lab/api/products/cheapest | tr -d '\r' | awk -F': ' 'tolower($1)=="x-cache"{print $2}')
c2=$(curl -s -D - -o /dev/null http://tienda.lab/api/products/cheapest | tr -d '\r' | awk -F': ' 'tolower($1)=="x-cache"{print $2}')
[ "$c1" = miss ] && pass "1a consulta tras limpiar: cache miss" || fail "1a consulta: ${c1:-?}"
[ "$c2" = hit ] && pass "2a consulta: cache hit" || fail "2a consulta: ${c2:-?}"

echo; echo "== 9. RabbitMQ + worker"
running=$(kubectl -n messaging exec rabbitmq-server-0 -c rabbitmq -- rabbitmq-diagnostics -q cluster_status 2>/dev/null | grep -A 5 "Running Nodes" | grep -c rabbit@)
[ "$running" -eq 3 ] && pass "RabbitMQ con 3 nodos corriendo" || fail "RabbitMQ con $running nodos corriendo"
key=$(cat /proc/sys/kernel/random/uuid)
code=$(curl -s -o /dev/null -w '%{http_code}' -X POST http://tienda.lab/api/products/ST-001/reviews -H 'content-type: application/json' -H "idempotency-key: $key" -d '{"reviewer":"checks","rating":5,"comment":"verificacion"}')
{ [ "$code" = 201 ] || [ "$code" = 202 ]; } && pass "POST resena -> 202 (en cola)" || fail "POST resena -> $code"
for i in $(seq 1 20); do s=$(curl -s -o /dev/null -w '%{http_code}' "http://tienda.lab/api/reviews/status/$key"); [ "$s" = 200 ] && break; sleep 1; done
[ "$s" = 200 ] && pass "el worker guardo la resena en MongoDB (${i} s)" || fail "la resena no aparecio en 20 s"

echo; echo "== 10. Observabilidad"
g=$(curl -s -k -o /dev/null -m 5 -w '%{http_code}' https://grafana.lab/api/health)
[ "$g" = 200 ] && pass "Grafana responde en https://grafana.lab" || fail "Grafana -> $g"
gw=$(kubectl -n observability get deploy otel-gateway -o jsonpath='{.status.readyReplicas}' 2>/dev/null)
[ "${gw:-0}" -ge 1 ] && pass "colector gateway listo" || fail "colector gateway no listo"
ag=$(kubectl -n observability get ds otel-agent-agent -o jsonpath='{.status.numberReady}' 2>/dev/null)
[ "${ag:-0}" -eq 3 ] && pass "agente de OpenTelemetry en los 3 nodos" || fail "agente listo en ${ag:-0} nodos"

echo; echo "RESULTADO: $ok correctas, $bad con falla"
