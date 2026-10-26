#!/usr/bin/env bash
# lab/failover.sh - prueba de failover sencilla.
# Con una peticion cada 0.5 s corriendo, inyecta UNA falla conocida, la mantiene un rato,
# la repara y muestra cuanto duro la caida y cuantas peticiones fallaron.
#
# Uso:   ./lab/failover.sh lista
#        ./lab/failover.sh <escenario> [-b SEG_ANTES] [-f SEG_FALLA] [-a SEG_DESPUES]
# Ej.:   ./lab/failover.sh lb-pres-stop
#        ./lab/failover.sh web-2 -f 40
# Salida: lab/results/failover-<escenario>-<fecha>.txt (y el CSV de la sonda)

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

BEFORE=10; FAULT=30; AFTER=30

list_scenarios() {
  cat <<'EOF'
Escenarios disponibles:
  lb-pres-stop | lb-pres-kill | lb-pres-pause | lb-pres-checkfail   HAProxy MASTER de presentacion
  lb-app-stop  | lb-app-kill  | lb-app-pause  | lb-app-checkfail    HAProxy MASTER de aplicacion
  lb-pres-both | lb-app-both                                        los dos HAProxy de una capa (prueba negativa)
  web-1 | web-2                                                     1 o 2 de los 3 nodos web
  app-1 | app-2                                                     1 o 2 de los 3 nodos de la API
  galera1 | galera2 | galera3                                       un nodo de MariaDB Galera
  mongo1 | mongo-all                                                un nodo o todo MongoDB
  redis                                                             cache Redis
  entry                                                             presentation-entry (prueba negativa)
EOF
}

define() {  # llena SVCS, ACTION, SPECIAL, TIER, EXPECT segun el escenario
  SVCS=(); ACTION=stop; SPECIAL=""; TIER=""
  local lbmsg="La IP virtual pasa al HAProxy de respaldo en ~3-4 s; pocas o ninguna peticion fallida."
  local PAUSEMSG="Hipotesis: con HAProxy en pausa el puerto sigue aceptando conexiones, el chequeo de Keepalived (nc -z) pasa y la IP virtual NO se mueve; las peticiones se quedan colgadas hasta reanudar. Si la IP si se mueve, anotalo y explica por que."
  case "$1" in
    lb-pres-stop)      SVCS=(presentation-lb-master); ACTION=stop;  TIER=presentation; EXPECT="$lbmsg" ;;
    lb-pres-kill)      SVCS=(presentation-lb-master); ACTION=kill;  TIER=presentation; EXPECT="$lbmsg" ;;
    lb-pres-pause)     SVCS=(presentation-lb-master); ACTION=pause; TIER=presentation; EXPECT="$PAUSEMSG" ;;
    lb-pres-checkfail) SVCS=(presentation-lb-master); SPECIAL=checkfail; TIER=presentation
                       EXPECT="El chequeo de Keepalived falla, la prioridad baja 20 y el respaldo toma la IP virtual." ;;
    lb-app-stop)       SVCS=(application-lb-master); ACTION=stop;  TIER=application; EXPECT="$lbmsg" ;;
    lb-app-kill)       SVCS=(application-lb-master); ACTION=kill;  TIER=application; EXPECT="$lbmsg" ;;
    lb-app-pause)      SVCS=(application-lb-master); ACTION=pause; TIER=application; EXPECT="$PAUSEMSG" ;;
    lb-app-checkfail)  SVCS=(application-lb-master); SPECIAL=checkfail; TIER=application
                       EXPECT="El chequeo de Keepalived falla, la prioridad baja 20 y el respaldo toma la IP virtual." ;;
    lb-pres-both)      SVCS=(presentation-lb-master presentation-lb-backup); TIER=presentation
                       EXPECT="Caida total mientras dure la falla y recuperacion al reiniciar (prueba negativa)." ;;
    lb-app-both)       SVCS=(application-lb-master application-lb-backup); TIER=application
                       EXPECT="Caida total mientras dure la falla y recuperacion al reiniciar (prueba negativa)." ;;
    web-1)             SVCS=(web1); EXPECT="HAProxy saca el nodo con su chequeo de salud; cero o casi cero errores." ;;
    web-2)             SVCS=(web1 web2); EXPECT="Menos capacidad pero el servicio sigue respondiendo." ;;
    app-1)             SVCS=(app1); EXPECT="HAProxy saca el nodo con su chequeo de salud; cero o casi cero errores." ;;
    app-2)             SVCS=(app1 app2); EXPECT="Menos capacidad pero el servicio sigue respondiendo." ;;
    galera1)           SVCS=(galera1); EXPECT="Con ProxySQL el servicio deberia seguir. (Con DB_HOST=galera1 original fallaba: punto unico de falla.)" ;;
    galera2)           SVCS=(galera2); EXPECT="El cluster mantiene el quorum (2 de 3) y el servicio sigue." ;;
    galera3)           SVCS=(galera3); EXPECT="El cluster mantiene el quorum (2 de 3) y el servicio sigue." ;;
    mongo1)            SVCS=(mongo1);  EXPECT="El replica set elige otro primario (unos segundos de error posibles) y las resenas siguen." ;;
    mongo-all)         SVCS=(mongo1 mongo2 mongo3); EXPECT="Las resenas dejan de funcionar; idealmente el catalogo sigue (hoy /health tambien falla)." ;;
    redis)             SVCS=(redis); EXPECT="Degradacion elegante: lecturas mas lentas desde la base de datos, sin errores 500." ;;
    entry)             SVCS=(presentation-entry); EXPECT="Caida total (limitacion aceptada de Docker Desktop: un solo punto de entrada)." ;;
    *) return 1 ;;
  esac
  return 0
}

SCEN="${1:-}"
if [ -z "$SCEN" ] || [ "$SCEN" = lista ] || [ "$SCEN" = -h ]; then list_scenarios; exit 0; fi
shift
while getopts "b:f:a:" opt; do
  case "$opt" in b) BEFORE="$OPTARG" ;; f) FAULT="$OPTARG" ;; a) AFTER="$OPTARG" ;; *) exit 1 ;; esac
done
if ! define "$SCEN"; then echo "Escenario desconocido: $SCEN"; list_scenarios; exit 1; fi

OUT="$RESULTS_DIR/failover-${SCEN}-$(ts).txt"
exec > >(tee "$OUT") 2>&1

do_inject() {
  if [ "$SPECIAL" = checkfail ]; then inject_checkfail "${SVCS[0]}"; return; fi
  local s; for s in "${SVCS[@]}"; do inject "$ACTION" "$s"; done
}
do_recover() {
  if [ "$SPECIAL" = checkfail ]; then recover_checkfail "${SVCS[0]}"; return; fi
  local s; for s in "${SVCS[@]}"; do recover "$ACTION" "$s"; done
}
galera_ready() {
  local q=galera1; [ "${SVCS[0]}" = galera1 ] && q=galera2
  [ "$(galera_sql "SHOW STATUS LIKE 'wsrep_cluster_size';" "$q" | awk '{print $2}')" = 3 ]
}
show_vip() { [ -n "$TIER" ] && say "IP virtual de $TIER la tiene: $(vip_holder "$TIER")"; }

say "=== Escenario: $SCEN | falla: ${ACTION}${SPECIAL:+ ($SPECIAL)} sobre ${SVCS[*]} ==="
say "Esperado: $EXPECT"

code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$BASE_URL/api/health" || true)"
if [ "$code" != 200 ]; then
  say "ABORTO: $BASE_URL/api/health responde $code antes de empezar. Corre ./lab/checks.sh y arregla eso primero."
  exit 1
fi
show_vip

TOTAL=$((BEFORE + FAULT + AFTER + 25))
bash "$LAB_DIR/probe.sh" -q -d "$TOTAL" -n "failover-${SCEN}" > "$RESULTS_DIR/.probe-$$.txt" 2>&1 &
PROBE_PID=$!

sleep "$BEFORE"
say ">>> INYECTANDO la falla"
do_inject
sleep 8
show_vip
sleep $((FAULT > 8 ? FAULT - 8 : 0))
say ">>> REPARANDO"
do_recover
case "${SVCS[0]}" in
  galera*) say "Esperando a que Galera vuelva a tener 3 nodos (maximo 120 s)..."
           t=0; until galera_ready; do sleep 5; t=$((t + 5)); [ "$t" -ge 120 ] && { say "AVISO: Galera no volvio a 3 nodos"; break; }; done ;;
esac
sleep "$AFTER"
show_vip

kill -TERM "$PROBE_PID" 2>/dev/null
wait "$PROBE_PID" 2>/dev/null
cat "$RESULTS_DIR/.probe-$$.txt"; rm -f "$RESULTS_DIR/.probe-$$.txt"
echo
say "ESPERADO : $EXPECT"
say "Compara con el resumen de arriba y anota ambos en el reporte."
