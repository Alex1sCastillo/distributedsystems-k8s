#!/usr/bin/env bash
# Descarga a deploy/ los manifiestos de terceros que no tienen chart de Helm (version fija).
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
RABBITMQ_OPERATOR_VERSION="${RABBITMQ_OPERATOR_VERSION:-v2.22.3}"
DEST=deploy/platform/controllers/rabbitmq-operator/cluster-operator.yml
URL="https://github.com/rabbitmq/cluster-operator/releases/download/${RABBITMQ_OPERATOR_VERSION}/cluster-operator.yml"
echo ">> Descargando RabbitMQ Cluster Operator ${RABBITMQ_OPERATOR_VERSION}"
if ! curl -fsSL "$URL" -o "$DEST"; then
  echo "!! No existe ${RABBITMQ_OPERATOR_VERSION}. Usa la ultima version publicada:"
  echo "   RABBITMQ_OPERATOR_VERSION=\$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/rabbitmq/cluster-operator/releases/latest | sed 's#.*/##') bash scripts/fetch-vendor.sh"
  exit 1
fi
grep -q "kind: CustomResourceDefinition" "$DEST" && echo ">> OK: $DEST ($(wc -l < "$DEST") lineas)"
