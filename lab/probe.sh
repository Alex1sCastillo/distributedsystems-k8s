#!/usr/bin/env bash
# lab/probe.sh - mide disponibilidad y latencia haciendo una peticion cada INTERVALO segundos.
# Sirve para ver cuanto dura una caida y cuantas peticiones fallan durante una prueba.
#
# Uso:   ./lab/probe.sh [-u URL] [-d SEGUNDOS] [-i INTERVALO] [-n NOMBRE] [-q]
# Ej.:   ./lab/probe.sh -d 90 -n prueba-web2
# Salida: lab/results/<nombre>-<fecha>.csv y un resumen al final.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

URL="$BASE_URL/api/health"
DURATION=60
INTERVAL=0.5
NAME="probe"
QUIET=0

usage() { sed -n '2,8p' "$0"; exit 1; }
while getopts "u:d:i:n:qh" opt; do
  case "$opt" in
    u) URL="$OPTARG" ;;
    d) DURATION="$OPTARG" ;;
    i) INTERVAL="$OPTARG" ;;
    n) NAME="$OPTARG" ;;
    q) QUIET=1 ;;
    *) usage ;;
  esac
done

OUT="$RESULTS_DIR/${NAME}-$(ts).csv"
echo "epoch,hora,codigo,tiempo_s,traza" > "$OUT"
STOP=0
trap 'STOP=1' INT TERM

summary() {
  local file="$1"
  awk -F, -v interval="$INTERVAL" '
    NR == 1 { next }
    {
      total++
      ok = ($3 ~ /^2/)
      if (ok) { good++ } else {
        bad++
        if (!inbad) { inbad = 1; streak_start = $1; streak_n = 0; first_bad_clock = $2 }
        streak_n++; streak_end = $1
      }
      if (ok && inbad) { close_streak() }
      if (!ok && !firstfail) { firstfail = $2 }
    }
    function close_streak(   dur) {
      dur = streak_end - streak_start + 1
      streaks++
      if (dur > longest) { longest = dur; longest_n = streak_n; longest_clock = first_bad_clock }
      inbad = 0
    }
    END {
      if (inbad) close_streak()
      printf "\n===== RESUMEN (%s) =====\n", FILENAME
      printf "Peticiones totales : %d\n", total
      printf "Correctas (2xx)    : %d\n", good
      printf "Fallidas           : %d\n", bad
      if (total > 0) printf "Disponibilidad     : %.2f %%\n", 100 * good / total
      printf "Caidas detectadas  : %d\n", streaks
      if (streaks > 0) printf "Caida mas larga    : ~%d s (+-1 s), %d peticiones fallidas seguidas, desde %s\n", longest, longest_n, longest_clock
    }
  ' "$file"

  # Latencia de las peticiones correctas
  awk -F, 'NR > 1 && $3 ~ /^2/ { print $4 }' "$file" | sort -n | awk '
    { v[NR] = $1; s += $1 }
    END {
      if (NR == 0) { print "Latencia           : sin peticiones correctas"; exit }
      printf "Latencia (s)       : media %.3f | p50 %.3f | p95 %.3f | p99 %.3f | max %.3f\n", s / NR, v[int(0.50 * NR + 0.5)], v[int(0.95 * NR + 0.5)], v[int(0.99 * NR + 0.5)], v[NR]
    }'

  # Que componentes atendieron las peticiones (se lee de la cabecera X-Request-Trace)
  echo "Componentes que atendieron (balanceadores, web y API):"
  awk -F, 'NR > 1 && $3 ~ /^2/ { n = split($5, p, " -> "); for (i = 1; i <= n; i++) if (p[i] ~ /(lb|webnode|app[0-9])/) c[p[i]]++ }
           END { for (k in c) printf "  %-26s %d\n", k, c[k] }' "$file" | sort
  echo "CSV completo: $file"
}

end=$(( $(date +%s) + DURATION ))
prev_state=UP; down_clock=""
[ "$QUIET" = 1 ] || say "Probando $URL cada ${INTERVAL}s durante ${DURATION}s (Ctrl+C para terminar antes)"

while [ "$(date +%s)" -lt "$end" ] && [ "$STOP" = 0 ]; do
  # Las cabeceras salen por stdout (-D -): no se usan archivos temporales, porque el curl de
  # Windows no entiende rutas como /tmp/... cuando MSYS no las convierte.
  out="$(curl -s -o /dev/null -D - -m 2 -w 'RES %{http_code} %{time_total}' "$URL" 2>/dev/null | tr -d '\r')" || true
  res="$(printf '%s' "$out" | grep -o 'RES [0-9]* [0-9.,]*' | tail -1 | cut -d' ' -f2-)"
  [ -n "$res" ] || res="000 2.000"
  code="${res%% *}"; t="${res##* }"; t="${t/,/.}"
  trace="$(printf '%s\n' "$out" | grep -i '^x-request-trace:' | head -1 | cut -d' ' -f2- | tr ',' '_')"
  now="$(date +%s)"; hora="$(clock)"
  echo "$now,$hora,$code,$t,$trace" >> "$OUT"

  case "$code" in 2*) state=UP ;; *) state=DOWN ;; esac
  if [ "$QUIET" = 0 ]; then
    if [ "$state" = DOWN ] && [ "$prev_state" = UP ]; then echo "!!! $hora CAIDA detectada (codigo $code)"; down_clock="$hora"; fi
    if [ "$state" = UP ] && [ "$prev_state" = DOWN ]; then echo "+++ $hora SERVICIO RECUPERADO (caida iniciada a las $down_clock)"; fi
    printf '%s  %s  %ss  %s\n' "$hora" "$code" "$t" "$trace"
  fi
  prev_state="$state"
  sleep "$INTERVAL"
done

summary "$OUT"
