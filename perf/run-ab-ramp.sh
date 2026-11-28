#!/usr/bin/env bash
# Rampa de estres con ApacheBench dentro del cluster. Uso: bash perf/run-ab-ramp.sh
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
wait_job() { # espera a que el Job termine bien o mal (k6 falla el Job si no se cumplen los umbrales)
  for _ in $(seq 1 1100); do
    st="$(kubectl -n perf get job "$1" -o jsonpath='{.status.succeeded}{.status.failed}' 2>/dev/null)"
    [ -n "$st" ] && return 0
    sleep 5
  done
}
STAMP="$(date +%Y%m%d-%H%M%S)"; JOB="ab-ramp-${STAMP//[^0-9]/}"
mkdir -p perf/results
sed "s/__JOB__/${JOB}/" perf/k8s/ab-ramp-job.yaml | kubectl apply -f -
wait_job "${JOB}"
kubectl -n perf logs "job/${JOB}" | tee "perf/results/ab-ramp-${STAMP}.txt"
