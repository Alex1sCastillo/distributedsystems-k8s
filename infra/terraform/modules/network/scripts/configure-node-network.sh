#!/usr/bin/env bash
# Prepara firewall y hora de un nodo K3s. Uso: configure-node-network.sh <LAN_CIDR> <POD_CIDR> <SVC_CIDR>
set -euo pipefail
LAN="$1"; PODS="$2"; SVCS="$3"

timedatectl set-ntp true 2>/dev/null || true

# Modulos y sysctl que necesita Kubernetes (K3s tambien intenta cargarlos; aqui quedan fijos tras reiniciar).
printf 'overlay\nbr_netfilter\n' > /etc/modules-load.d/k3s.conf
modprobe overlay 2>/dev/null || true
modprobe br_netfilter 2>/dev/null || true
printf 'net.ipv4.ip_forward=1\nnet.bridge.bridge-nf-call-iptables=1\nnet.bridge.bridge-nf-call-ip6tables=1\n' > /etc/sysctl.d/90-k3s.conf
sysctl --system >/dev/null 2>&1 || true

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  echo "ufw activo: agregando reglas para K3s"
  ufw allow from "$LAN" to any port 22 proto tcp comment 'ssh lab'
  ufw allow from "$LAN" to any port 6443 proto tcp comment 'k3s api'
  ufw allow from "$LAN" to any port 2379:2380 proto tcp comment 'etcd'
  ufw allow from "$LAN" to any port 10250 proto tcp comment 'kubelet'
  ufw allow from "$LAN" to any port 8472 proto udp comment 'flannel vxlan'
  ufw allow from "$LAN" to any port 7946 comment 'metallb memberlist'
  ufw allow from "$LAN" to any port 80 proto tcp comment 'traefik http'
  ufw allow from "$LAN" to any port 443 proto tcp comment 'traefik https'
  ufw allow from "$PODS" comment 'k3s pods'
  ufw allow from "$SVCS" comment 'k3s services'
  # Trafico reenviado entre pods de distintos nodos (ufw bloquea "routed" por defecto).
  ufw route allow from "$PODS" comment 'k3s pods fwd' || true
  ufw route allow to "$PODS" comment 'k3s pods fwd' || true
  ufw reload
elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state 2>/dev/null | grep -q running; then
  echo "firewalld activo: agregando reglas para K3s"
  firewall-cmd --permanent --zone=trusted --add-source="$PODS"
  firewall-cmd --permanent --zone=trusted --add-source="$SVCS"
  firewall-cmd --permanent --zone=trusted --add-source="$LAN"
  firewall-cmd --reload
else
  echo "sin firewall activo: no se agregan reglas"
fi
echo "red del nodo lista"
