#!/usr/bin/env bash
# Construye cada carpeta de Kustomize y valida el resultado contra los esquemas de Kubernetes.
# Requiere kustomize y kubeconform. Los Secret cifrados con SOPS y los CRD sin esquema se omiten.
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
SCHEMAS=(-schema-location default
         -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json')
fail=0
for dir in deploy/overlays/dev deploy/overlays/prod deploy/platform/controllers-base deploy/platform/configs \
           deploy/platform/data deploy/platform/queues deploy/platform/observability \
           deploy/platform/observability-configs deploy/platform/image-automation deploy/platform/notifications \
           deploy/platform/security deploy/platform/chaos deploy/platform/controllers; do
  echo "== $dir"
  if ! kustomize build --load-restrictor LoadRestrictionsNone "$dir" > /tmp/out.yaml; then
    echo "!! kustomize build fallo en $dir"; fail=1; continue
  fi
  kubeconform -strict -summary -ignore-missing-schemas -skip Secret "${SCHEMAS[@]}" /tmp/out.yaml || fail=1
done
for f in clusters/dev/*.yaml clusters/prod/*.yaml; do
  kubeconform -strict -summary -ignore-missing-schemas "${SCHEMAS[@]}" "$f" || fail=1
done
exit $fail
