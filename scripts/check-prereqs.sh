#!/usr/bin/env bash
# Revisa que la laptop (maquina de control) tenga todo lo necesario. Uso: bash scripts/check-prereqs.sh
# Opcional: NODES="192.168.1.201 192.168.1.202 192.168.1.11" SSH_USERS="alexis alexis alekseil" para probar SSH.
ok=0; bad=0
pass() { printf '  [OK]    %s\n' "$1"; ok=$((ok + 1)); }
fail() { printf '  [FALTA] %s\n' "$1"; bad=$((bad + 1)); }
check_cmd() { if command -v "$1" >/dev/null 2>&1; then pass "$1 ($("$@" 2>&1 | head -1))"; else fail "$1 no esta instalado"; fi; }

echo "== Herramientas"
check_cmd git --version
check_cmd tofu version
check_cmd kubectl version --client
check_cmd flux --version
check_cmd helm version --short
check_cmd sops --version
check_cmd age --version
check_cmd jq --version
check_cmd openssl version
check_cmd ssh -V
check_cmd curl --version

echo "== Archivos"
[ -f "$HOME/.ssh/k3s_lab" ] && pass "llave SSH ~/.ssh/k3s_lab" || fail "llave SSH ~/.ssh/k3s_lab (ssh-keygen -t ed25519 -f ~/.ssh/k3s_lab)"
[ -f "$HOME/.config/sops/age/keys.txt" ] && pass "llave age ~/.config/sops/age/keys.txt" || fail "llave age (la crea scripts/generate-secrets.sh)"
[ -f infra/terraform/envs/dev/terraform.tfvars ] && pass "infra/terraform/envs/dev/terraform.tfvars" || fail "terraform.tfvars (copia terraform.tfvars.example)"
[ -n "${TF_VAR_github_token:-}" ] && pass "TF_VAR_github_token definido" || fail "TF_VAR_github_token vacio (export TF_VAR_github_token=...)"
[ -f deploy/platform/controllers/rabbitmq-operator/cluster-operator.yml ] && pass "operador RabbitMQ descargado" || fail "operador RabbitMQ (bash scripts/fetch-vendor.sh)"
for f in deploy/platform/data/mariadb/secrets.sops.yaml deploy/overlays/dev/store-secrets.sops.yaml; do
  if [ -f "$f" ] && grep -q '^sops:' "$f"; then pass "$f cifrado"; else fail "$f (bash scripts/generate-secrets.sh)"; fi
done

echo "== Hosts y red"
grep -q 'tienda.lab' /etc/hosts && pass "tienda.lab en /etc/hosts" || fail "tienda.lab en /etc/hosts"
if [ -n "${NODES:-}" ]; then
  read -r -a users <<< "${SSH_USERS:-}"; i=0
  for ip in $NODES; do
    u="${users[$i]:-$USER}"; i=$((i + 1))
    if ssh -i "$HOME/.ssh/k3s_lab" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$u@$ip" 'sudo -n true' 2>/dev/null; then
      pass "SSH + sudo sin contrasena en $u@$ip"
    else
      fail "SSH + sudo sin contrasena en $u@$ip"
    fi
  done
fi
if [ -f "$HOME/.kube/k3s-lab.yaml" ]; then
  KUBECONFIG="$HOME/.kube/k3s-lab.yaml" kubectl get nodes >/dev/null 2>&1 && pass "kubectl llega al cluster" || fail "kubectl no llega al cluster"
fi
echo
echo "Resultado: $ok OK, $bad pendientes"
