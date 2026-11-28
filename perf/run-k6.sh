#!/usr/bin/env bash
# Ejecuta un escenario de k6 dentro del cluster y guarda el resumen en perf/results/.
# Uso: bash perf/run-k6.sh smoke|load|stress|spike|soak|cache [DURACION]
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
wait_job() { # espera a que el Job termine bien o mal (k6 falla el Job si no se cumplen los umbrales)
  for _ in $(seq 1 1100); do
    st="$(kubectl -n perf get job "$1" -o jsonpath='{.status.succeeded}{.status.failed}' 2>/dev/null)"
    [ -n "$st" ] && return 0
    sleep 5
  done
}
SCENARIO="${1:?indica el escenario: smoke|load|stress|spike|soak|cache}"
DURATION="${2:-}"
STAMP="$(date +%Y%m%d-%H%M%S)"
JOB="k6-${SCENARIO}-${STAMP//[^0-9]/}"
mkdir -p perf/results

kubectl -n perf create configmap k6-script --from-file=store.js=perf/k6/store.js --dry-run=client -o yaml | kubectl apply -f -
sed -e "s/__JOB__/${JOB}/" -e "s/__SCENARIO__/${SCENARIO}/" -e "s/__DURATION__/${DURATION}/" perf/k8s/k6-job.yaml | kubectl apply -f -
echo ">> Job ${JOB} creado. Esperando a que termine (las pruebas largas tardan lo que dure el escenario)..."
wait_job "${JOB}"
kubectl -n perf logs "job/${JOB}" > "perf/results/k6-${SCENARIO}-${STAMP}.txt"
tail -n 45 "perf/results/k6-${SCENARIO}-${STAMP}.txt"
echo ">> Resultado completo: perf/results/k6-${SCENARIO}-${STAMP}.txt"
