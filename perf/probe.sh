#!/usr/bin/env bash
# Sonda de disponibilidad desde la laptop: una peticion cada INTERVALO segundos a traves de la IP virtual
# (MetalLB -> Traefik). Mide cuanto dura una caida y cuantas peticiones fallan durante una falla.
# Uso:   bash perf/probe.sh [-u URL] [-d SEGUNDOS] [-i INTERVALO] [-n NOMBRE] [-q]
# Ej.:   bash perf/probe.sh -d 120 -n api-pod-kill
# Salida: perf/results/<nombre>-<fecha>.csv y un resumen al final.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
URL="http://tienda.lab/api/products/cheapest"; DURATION=60; INTERVAL=0.5; NAME=probe; QUIET=0
while getopts "u:d:i:n:qh" opt; do
  case "$opt" in
    u) URL="$OPTARG" ;; d) DURATION="$OPTARG" ;; i) INTERVAL="$OPTARG" ;; n) NAME="$OPTARG" ;; q) QUIET=1 ;;
    *) sed -n '2,6p' "$0"; exit 1 ;;
  esac
done
mkdir -p perf/results
OUT="perf/results/${NAME}-$(date +%Y%m%d-%H%M%S).csv"
echo "epoch,hora,codigo,tiempo_s,web,api" > "$OUT"
STOP=0; trap 'STOP=1' INT TERM
end=$(( $(date +%s) + DURATION )); prev=UP
[ "$QUIET" = 1 ] || echo "[$(date +%H:%M:%S)] Probando $URL cada ${INTERVAL}s durante ${DURATION}s"
while [ "$(date +%s)" -lt "$end" ] && [ "$STOP" = 0 ]; do
  out="$(curl -s -D - -o /dev/null -m 2 -w 'RES %{http_code} %{time_total}\n' "$URL" 2>/dev/null | tr -d '\r')"
  res="$(printf '%s\n' "$out" | grep '^RES ' | tail -1)"; [ -n "$res" ] || res="RES 000 2.000"
  code="$(echo "$res" | cut -d' ' -f2)"; t="$(echo "$res" | cut -d' ' -f3)"
  web="$(printf '%s\n' "$out" | grep -i '^x-web-node:' | head -1 | cut -d' ' -f2)"
  api="$(printf '%s\n' "$out" | grep -i '^x-app-node:' | head -1 | cut -d' ' -f2)"
  now=$(date +%s); hora=$(date +%H:%M:%S)
  echo "$now,$hora,$code,$t,$web,$api" >> "$OUT"
  case "$code" in 2*) state=UP ;; *) state=DOWN ;; esac
  if [ "$QUIET" = 0 ]; then
    [ "$state" = DOWN ] && [ "$prev" = UP ] && echo "!!! $hora CAIDA (codigo $code)"
    [ "$state" = UP ] && [ "$prev" = DOWN ] && echo "+++ $hora RECUPERADO"
    printf '%s  %s  %ss  %s  %s\n' "$hora" "$code" "$t" "$web" "$api"
  fi
  prev=$state; sleep "$INTERVAL"
done
{
awk -F, 'NR==1{next} {total++; if ($3 ~ /^2/) {good++; if (inbad) {d=last-start+1; if (d>longest) longest=d; inbad=0}} else {bad++; if (!inbad) {inbad=1; start=$1; streaks++} last=$1}}
  END {if (inbad) {d=last-start+1; if (d>longest) longest=d}
       printf "\n===== RESUMEN =====\nPeticiones: %d | correctas: %d | fallidas: %d\n", total, good, bad
       if (total) printf "Disponibilidad: %.2f %%\n", 100*good/total
       printf "Caidas: %d | caida mas larga: ~%d s\n", streaks, longest}' "$OUT"
awk -F, 'NR>1 && $3 ~ /^2/ {print $4}' "$OUT" | sort -n | awk '{v[NR]=$1; s+=$1} END {if (NR) printf "Latencia (s): media %.3f | p50 %.3f | p95 %.3f | p99 %.3f\n", s/NR, v[int(NR*0.5+0.5)], v[int(NR*0.95+0.5)], v[int(NR*0.99+0.5)]}'
echo "Pods web que respondieron: $(awk -F, 'NR>1 && $5!="" {print $5}' "$OUT" | sort -u | tr '\n' ' ')"
echo "Pods API que respondieron: $(awk -F, 'NR>1 && $6!="" {print $6}' "$OUT" | sort -u | tr '\n' ' ')"
} | tee "${OUT%.csv}-resumen.txt"
echo "CSV: $OUT"
