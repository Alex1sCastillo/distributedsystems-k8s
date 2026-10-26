#!/usr/bin/env bash
# lab/chaos-monkey.sh - "Chaos Monkey" a nivel de contenedores (inspirado en el de Netflix).
# En cada ronda elige al azar uno o varios contenedores, les provoca una falla (stop, kill
# o pause), la mantiene unos segundos, los repara y deja respirar al sistema.
# Mientras tanto una sonda mide disponibilidad y latencia, y al final dice si se cumplio
# la hipotesis de estado estable.
#
# Uso:   ./lab/chaos-monkey.sh [-m safe|aggressive] [-r RONDAS] [-t SEG_FALLA] [-w SEG_ESPERA]
#                              [-a stop,kill,pause] [-s SEMILLA] [-A DISPONIBILIDAD_MIN] [-L P95_MAX_S] [-n]
#   -m safe        1 victima por ronda (por defecto)
#   -m aggressive  2 o 3 victimas por ronda, sin romper el quorum de Galera ni de MongoDB
#   -n             simulacro: solo muestra lo que haria
# Ej.:   ./lab/chaos-monkey.sh -m safe -r 6 -t 25 -w 25
#
# Nunca toca: galera1, presentation-entry, nagios, proxysql.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

MODE=safe; ROUNDS=5; FAULT=25; WAIT=25; ACTIONS="stop,kill,pause"
SEED="$(date +%s)"; MIN_AVAIL=99; MAX_P95=0.5; DRY=0
while getopts "m:r:t:w:a:s:A:L:nh" opt; do
  case "$opt" in
    m) MODE="$OPTARG" ;; r) ROUNDS="$OPTARG" ;; t) FAULT="$OPTARG" ;; w) WAIT="$OPTARG" ;;
    a) ACTIONS="$OPTARG" ;; s) SEED="$OPTARG" ;; A) MIN_AVAIL="$OPTARG" ;; L) MAX_P95="$OPTARG" ;;
    n) DRY=1 ;; *) sed -n '2,16p' "$0"; exit 1 ;;
  esac
done

CANDIDATES="web1 web2 web3 app1 app2 app3 presentation-lb-master presentation-lb-backup application-lb-master application-lb-backup galera2 galera3 mongo1 mongo2 mongo3 redis"
IFS=',' read -r -a ACTION_LIST <<< "$ACTIONS"

LOG="$RESULTS_DIR/chaos-$(ts).log"
log() { say "$*" | tee -a "$LOG"; }

# Numeros pseudoaleatorios repetibles con la semilla, en bash puro (igual en Windows, Mac y Linux).
# rnd N deja en R un numero entre 0 y N-1. Se llama SIN $(...) para que el estado avance.
STATE=$(( SEED % 2147483647 )); [ "$STATE" -le 0 ] && STATE=1
R=0
rnd() {
  STATE=$(( (STATE * 1103515245 + 12345) & 2147483647 ))
  R=$(( (STATE >> 8) % $1 ))
}
SHUFFLED=()
shuffle_candidates() {  # mezcla CANDIDATES (Fisher-Yates) y la deja en SHUFFLED
  local arr=($CANDIDATES) i j tmp
  for (( i = ${#arr[@]} - 1; i > 0; i-- )); do
    rnd $((i + 1)); j=$R; tmp="${arr[i]}"; arr[i]="${arr[j]}"; arr[j]="$tmp"
  done
  SHUFFLED=("${arr[@]}")
}

VICTIMS=()
count_in() {  # cuantas victimas ya elegidas coinciden con el patron
  local pat="$1" c=0 v
  for v in ${VICTIMS[@]+"${VICTIMS[@]}"}; do case "$v" in $pat) c=$((c + 1)) ;; esac; done
  echo "$c"
}
allowed() {  # reglas para no romper el quorum ni dejar una capa vacia
  case "$1" in
    galera*)           [ "$(count_in 'galera*')" -ge 1 ] && return 1 ;;
    mongo*)            [ "$(count_in 'mongo*')" -ge 1 ] && return 1 ;;
    web*)              [ "$(count_in 'web*')" -ge 2 ] && return 1 ;;
    app[0-9])          [ "$(count_in 'app[0-9]')" -ge 2 ] && return 1 ;;
    presentation-lb-*) [ "$(count_in 'presentation-lb-*')" -ge 1 ] && return 1 ;;
    application-lb-*)  [ "$(count_in 'application-lb-*')" -ge 1 ] && return 1 ;;
  esac
  return 0
}
pick_victims() {
  local want=1 s
  if [ "$MODE" = aggressive ]; then rnd 2; want=$((2 + R)); fi
  VICTIMS=()
  shuffle_candidates
  for s in "${SHUFFLED[@]}"; do
    allowed "$s" && VICTIMS+=("$s")
    [ "${#VICTIMS[@]}" -ge "$want" ] && break
  done
}

# Para no apilar fallas: espera a que Galera y MongoDB vuelvan a tener sus 3 nodos.
cluster_ok() {
  local g m
  g="$(galera_sql "SHOW STATUS LIKE 'wsrep_cluster_size';" galera1 | awk '{print $2}')"
  m="$(mongo_js 'rs.status().members.filter(m => m.stateStr == "PRIMARY" || m.stateStr == "SECONDARY").length' mongo1 | sed 's/^.*> //' | grep -E '^[0-9]+$' | tail -1)"
  [ "$g" = 3 ] && [ "$m" = 3 ]
}
wait_cluster() {
  local t=0
  until cluster_ok; do
    sleep 5; t=$((t + 5))
    if [ "$t" -ge 150 ]; then log "AVISO: Galera/MongoDB no volvieron a 3 nodos tras 150 s"; return 1; fi
  done
}

ACTIVE=()  # pares accion:servicio con falla activa, para repararlos si se interrumpe
restore_all() {
  local pair a s
  for pair in ${ACTIVE[@]+"${ACTIVE[@]}"}; do
    a="${pair%%:*}"; s="${pair##*:}"; log "Reparando $s (limpieza final)"; recover "$a" "$s"
  done
  ACTIVE=()
}
PROBE_PID=""
on_interrupt() {
  log "Interrumpido: reparando todo..."
  restore_all
  [ -n "$PROBE_PID" ] && kill -TERM "$PROBE_PID" 2>/dev/null
  exit 130
}
trap on_interrupt INT TERM

duration=$(( ROUNDS * (FAULT + WAIT + 20) + 30 ))
log "Chaos Monkey | modo=$MODE rondas=$ROUNDS falla=${FAULT}s espera=${WAIT}s acciones=$ACTIONS semilla=$SEED"
log "Hipotesis de estado estable: disponibilidad >= ${MIN_AVAIL}% y p95 < ${MAX_P95}s"
if [ "$DRY" = 0 ]; then
  code="$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$BASE_URL/api/health" || true)"
  if [ "$code" != 200 ]; then log "ABORTO: $BASE_URL/api/health responde $code. Corre ./lab/checks.sh primero."; exit 1; fi
  bash "$LAB_DIR/probe.sh" -q -d "$duration" -n chaos-probe > "$RESULTS_DIR/.chaos-probe-$$.txt" 2>&1 &
  PROBE_PID=$!
  sleep 5
fi

for r in $(seq 1 "$ROUNDS"); do
  pick_victims
  plan=()
  for v in "${VICTIMS[@]}"; do rnd "${#ACTION_LIST[@]}"; plan+=("${ACTION_LIST[$R]}:$v"); done
  log "--- Ronda $r/$ROUNDS: ${plan[*]}"
  [ "$DRY" = 1 ] && continue
  for pair in "${plan[@]}"; do
    inject "${pair%%:*}" "${pair##*:}"; ACTIVE+=("$pair"); log "FALLA    ${pair%%:*} -> ${pair##*:}"
  done
  sleep "$FAULT"
  for pair in "${plan[@]}"; do recover "${pair%%:*}" "${pair##*:}"; log "REPARADO ${pair##*:}"; done
  ACTIVE=()
  case " ${plan[*]} " in *galera*|*mongo*) wait_cluster; proxysql_refresh ;; esac
  sleep "$WAIT"
done

if [ "$DRY" = 1 ]; then log "Simulacro terminado (no se toco ningun contenedor)."; exit 0; fi

log "Esperando el cierre de la sonda..."
kill -TERM "$PROBE_PID" 2>/dev/null; wait "$PROBE_PID" 2>/dev/null
tee -a "$LOG" < "$RESULTS_DIR/.chaos-probe-$$.txt"; rm -f "$RESULTS_DIR/.chaos-probe-$$.txt"

CSV="$(ls -t "$RESULTS_DIR"/chaos-probe-*.csv 2>/dev/null | head -1)"
avail="$(awk -F, 'NR > 1 { t++; if ($3 ~ /^2/) g++ } END { printf "%.2f", (t ? 100 * g / t : 0) }' "$CSV")"
p95="$(awk -F, 'NR > 1 && $3 ~ /^2/ { print $4 }' "$CSV" | sort -n | awk '{ v[NR] = $1 } END { if (NR) print v[int(0.95 * NR + 0.5)]; else print 99 }')"
pass="$(awk -v a="$avail" -v p="$p95" -v amin="$MIN_AVAIL" -v lmax="$MAX_P95" 'BEGIN { print (a + 0 >= amin + 0 && p + 0 < lmax + 0) ? "CUMPLIDA" : "NO CUMPLIDA" }')"
log "RESULTADO: disponibilidad ${avail}% | p95 ${p95}s | hipotesis $pass"
log "Bitacora: $LOG"
