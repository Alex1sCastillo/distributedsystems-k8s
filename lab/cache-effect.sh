#!/usr/bin/env bash
# lab/cache-effect.sh - compara la latencia de /api/products/cheapest con la cache de Redis
# vacia (cada consulta va a MariaDB) contra la cache llena (responde Redis).
#
# Uso:   ./lab/cache-effect.sh [-n MUESTRAS]        (por defecto 100 por caso)
# Salida: pantalla y lab/results/cache-<fecha>.txt

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SAMPLES=100
while getopts "n:" opt; do case "$opt" in n) SAMPLES="$OPTARG" ;; *) exit 1 ;; esac; done
OUT="$RESULTS_DIR/cache-$(ts).txt"
exec > >(tee "$OUT") 2>&1
URL="$BASE_URL/api/products/cheapest"

stats() {  # lee tiempos en segundos por stdin y muestra media/p50/p95/p99 en ms
  sort -n | awk -v label="$1" '
    { v[NR] = $1 * 1000; s += v[NR] }
    END { printf "%-22s media %7.1f ms | p50 %7.1f | p95 %7.1f | p99 %7.1f | muestras %d\n", label, s / NR, v[int(0.50 * NR + 0.5)], v[int(0.95 * NR + 0.5)], v[int(0.99 * NR + 0.5)], NR }'
}

say "Caso 1: SIN cache (se limpia Redis antes de cada consulta), $SAMPLES muestras"
cold="$(mktemp)"
for i in $(seq 1 "$SAMPLES"); do
  curl -s -o /dev/null -m 10 -X POST "$BASE_URL/api/cache/clear"
  curl -s -o /dev/null -m 10 -w '%{time_total}\n' "$URL" >> "$cold"
done

say "Caso 2: CON cache (Redis ya lleno), $SAMPLES muestras"
curl -s -o /dev/null -m 10 "$URL"
warm="$(mktemp)"
for i in $(seq 1 "$SAMPLES"); do curl -s -o /dev/null -m 10 -w '%{time_total}\n' "$URL" >> "$warm"; done

echo
cat "$cold" | stats "SIN cache (MariaDB)"
cat "$warm" | stats "CON cache (Redis)"
c="$(awk '{ s += $1 } END { print s / NR }' "$cold")"; w="$(awk '{ s += $1 } END { print s / NR }' "$warm")"
awk -v c="$c" -v w="$w" 'BEGIN { if (w > 0) printf "\nLa cache reduce la latencia media %.1fx (%.1f ms -> %.1f ms)\n", c / w, c * 1000, w * 1000 }'
rm -f "$cold" "$warm"
