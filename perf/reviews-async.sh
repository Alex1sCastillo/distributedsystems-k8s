#!/usr/bin/env bash
# Prueba de la cola de resenas: envia N resenas, mide la respuesta 202, verifica que el worker las guardo
# todas una sola vez (idempotencia) y reenvia una repetida.
# Uso: bash perf/reviews-async.sh [N]
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
mkdir -p perf/results; exec > >(tee "perf/results/reviews-async-$(date +%Y%m%d-%H%M%S).txt") 2>&1
N="${1:-100}"; BASE="http://tienda.lab/api"; KEYS=()
echo ">> Enviando $N resenas"
start=$(date +%s.%N)
for i in $(seq 1 "$N"); do
  key="$(cat /proc/sys/kernel/random/uuid)"; KEYS+=("$key")
  code="$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/products/ST-001/reviews" \
    -H 'content-type: application/json' -H "idempotency-key: $key" \
    -d "{\"reviewer\":\"carga-$i\",\"rating\":5,\"comment\":\"prueba asincrona $i\"}")"
  [ "$code" = 202 ] || [ "$code" = 201 ] || echo "   peticion $i -> HTTP $code"
  sleep 0.06   # el Ingress limita escrituras a 20/s por IP
done
echo ">> Enviadas en $(echo "$(date +%s.%N) - $start" | bc) s. Esperando a que el worker las guarde..."
for attempt in $(seq 1 60); do
  missing=0
  for key in "${KEYS[@]}"; do
    [ "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/reviews/status/$key")" = 200 ] || missing=$((missing + 1))
  done
  echo "   intento $attempt: faltan $missing de $N"
  [ "$missing" = 0 ] && break
  sleep 5
done
echo ">> Reenvio de la primera resena con la misma clave (no debe duplicarse)"
curl -s -X POST "$BASE/products/ST-001/reviews" -H 'content-type: application/json' -H "idempotency-key: ${KEYS[0]}" \
  -d '{"reviewer":"carga-1","rating":5,"comment":"prueba asincrona 1"}'; echo
sleep 5
echo ">> Resenas con esa clave en MongoDB (debe ser 1):"
curl -s "$BASE/reviews/status/${KEYS[0]}"; echo
