#!/usr/bin/env bash
# lab/stats.sh - mide CPU y memoria de cada contenedor mientras corre una prueba.
# Dejalo corriendo en otra terminal durante la prueba de carga.
#
# Uso:   ./lab/stats.sh [-d SEGUNDOS] [-i INTERVALO]        (por defecto 60 s, cada 5 s)
# Salida: lab/results/stats-<fecha>.csv y una tabla con los 12 contenedores que mas CPU usaron.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
DURATION=60; INTERVAL=5
while getopts "d:i:" opt; do case "$opt" in d) DURATION="$OPTARG" ;; i) INTERVAL="$OPTARG" ;; *) exit 1 ;; esac; done

OUT="$RESULTS_DIR/stats-$(ts).csv"
echo "epoch,contenedor,cpu_pct,mem_mib" > "$OUT"
end=$(( $(date +%s) + DURATION ))
say "Midiendo CPU y memoria durante ${DURATION}s (cada ${INTERVAL}s)..."
while [ "$(date +%s)" -lt "$end" ]; do
  now="$(date +%s)"
  docker stats --no-stream --format '{{.Name}};{{.CPUPerc}};{{.MemUsage}}' | awk -F';' -v t="$now" '
    {
      cpu = $2; gsub(/%/, "", cpu)
      split($3, m, " / "); v = m[1]; n = v; u = v
      gsub(/[^0-9.]/, "", n); gsub(/[0-9.]/, "", u)
      if (u == "GiB") n = n * 1024; else if (u == "KiB") n = n / 1024; else if (u == "B") n = n / 1048576
      printf "%s,%s,%s,%.1f\n", t, $1, cpu, n
    }' >> "$OUT"
  sleep "$INTERVAL"
done

echo
printf '%-45s %-10s %-10s %-10s\n' CONTENEDOR CPU_MAX% CPU_MEDIA% MEM_MAX_MiB
awk -F, 'NR > 1 { c = $3 + 0; if (c > mx[$2]) mx[$2] = c; s[$2] += c; k[$2]++; if ($4 + 0 > mm[$2]) mm[$2] = $4 + 0 }
         END { for (n in mx) printf "%s %.1f %.1f %.1f\n", n, mx[n], s[n] / k[n], mm[n] }' "$OUT" \
  | sort -k2 -n -r | head -12 | awk '{ printf "%-45s %-10s %-10s %-10s\n", $1, $2, $3, $4 }'
echo; say "CSV completo: $OUT"
