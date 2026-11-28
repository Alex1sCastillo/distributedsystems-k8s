#!/usr/bin/env bash
# Toma una foto de CPU y memoria de nodos y pods (para comparar con docker stats de la practica anterior).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"; mkdir -p perf/results
OUT="perf/results/recursos-$(date +%Y%m%d-%H%M%S).txt"
{ echo "== Nodos"; kubectl top nodes; echo; echo "== Pods (todos los namespaces, ordenados por memoria)"; kubectl top pods -A --sort-by=memory; } | tee "$OUT"
