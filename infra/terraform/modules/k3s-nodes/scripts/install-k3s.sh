#!/usr/bin/env bash
# Instala (o reconfigura) K3s en este nodo y espera a que quede Ready.
# Variables: K3S_VERSION (obligatoria), NODE_NAME (obligatoria).
set -euo pipefail
: "${K3S_VERSION:?falta K3S_VERSION}"
: "${NODE_NAME:?falta NODE_NAME}"

mkdir -p /etc/rancher/k3s /var/lib/rancher/k3s/server/logs
install -m 0600 /tmp/k3s-config.yaml /etc/rancher/k3s/config.yaml
install -m 0644 /tmp/k3s-audit-policy.yaml /etc/rancher/k3s/audit-policy.yaml
rm -f /tmp/k3s-config.yaml /tmp/k3s-audit-policy.yaml

if command -v k3s >/dev/null 2>&1 && k3s --version | grep -qF "${K3S_VERSION}"; then
  echo ">> K3s ${K3S_VERSION} ya esta instalado: reinicio para aplicar la configuracion"
  systemctl restart k3s
else
  echo ">> Instalando K3s ${K3S_VERSION}"
  curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="${K3S_VERSION}" INSTALL_K3S_EXEC="server" sh -
fi

echo ">> Esperando a que el nodo ${NODE_NAME} quede Ready (hasta 6 minutos)"
for i in $(seq 1 72); do
  if k3s kubectl get node "${NODE_NAME}" --no-headers 2>/dev/null | awk '{print $2}' | grep -qx Ready; then
    echo ">> ${NODE_NAME} Ready"
    exit 0
  fi
  sleep 5
done
echo "!! ${NODE_NAME} no quedo Ready. Revisa: sudo journalctl -u k3s -n 100 --no-pager" >&2
exit 1
