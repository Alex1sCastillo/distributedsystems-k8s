#!/usr/bin/env bash
# Exporta (respaldo) o importa (restauracion) las definiciones de RabbitMQ: usuarios, colas, exchanges, politicas.
# Uso: bash ops/backup/rabbitmq-definitions.sh export|import [archivo]
set -euo pipefail
ACTION="${1:?export o import}"; FILE="${2:-rabbitmq-definitions-$(date +%Y%m%d-%H%M%S).json}"
USER="$(kubectl -n messaging get secret rabbitmq-default-user -o jsonpath='{.data.username}' | base64 -d)"
PASS="$(kubectl -n messaging get secret rabbitmq-default-user -o jsonpath='{.data.password}' | base64 -d)"
kubectl -n messaging port-forward svc/rabbitmq 15672:15672 >/dev/null 2>&1 &
PF=$!; trap 'kill $PF' EXIT; sleep 3
if [ "$ACTION" = export ]; then
  curl -sf -u "$USER:$PASS" http://127.0.0.1:15672/api/definitions -o "$FILE" && echo "Exportado: $FILE"
else
  curl -sf -u "$USER:$PASS" -X POST -H 'content-type: application/json' --data-binary @"$FILE" http://127.0.0.1:15672/api/definitions && echo "Importado: $FILE"
fi
