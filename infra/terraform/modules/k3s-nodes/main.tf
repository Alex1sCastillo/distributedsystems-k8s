# Modulo "k3s-nodes": instala K3s en 3 servidores con etcd embebido (alta disponibilidad).
# Orden: primer servidor (cluster-init) -> segundo -> tercero. Se unen de uno en uno porque
# etcd no admite dos miembros nuevos a la vez.

resource "random_password" "token" {
  length  = 48
  special = false
}

locals {
  first    = var.nodes[0]
  second   = var.nodes[1]
  third    = var.nodes[2]
  all_ips  = [for node in var.nodes : node.host]
  tls_sans = distinct(concat(local.all_ips, var.extra_tls_sans))

  config = {
    for index, node in var.nodes : node.name => templatefile("${path.module}/templates/config.yaml.tftpl", {
      cluster_init = index == 0
      first_ip     = local.first.host
      token        = random_password.token.result
      node_name    = node.name
      node_ip      = node.host
      iface        = node.iface
      link         = node.link
      tls_sans     = local.tls_sans
    })
  }
  audit_policy = file("${path.module}/templates/audit-policy.yaml")
  installer    = file("${path.module}/scripts/install-k3s.sh")
}

resource "null_resource" "first_server" {
  triggers = {
    version = var.k3s_version
    config  = sha256(local.config[local.first.name])
    script  = sha256(local.installer)
    host    = local.first.host
    user    = local.first.user
    key     = var.ssh_private_key_path
  }

  connection {
    type        = "ssh"
    host        = self.triggers.host
    user        = self.triggers.user
    private_key = file(pathexpand(self.triggers.key))
    timeout     = "2m"
  }

  provisioner "file" {
    content     = local.config[local.first.name]
    destination = "/tmp/k3s-config.yaml"
  }
  provisioner "file" {
    content     = local.audit_policy
    destination = "/tmp/k3s-audit-policy.yaml"
  }
  provisioner "file" {
    content     = local.installer
    destination = "/tmp/install-k3s.sh"
  }
  provisioner "remote-exec" {
    inline = [
      "chmod +x /tmp/install-k3s.sh",
      "sudo K3S_VERSION='${var.k3s_version}' NODE_NAME='${local.first.name}' /tmp/install-k3s.sh",
    ]
  }

  # Copia el kubeconfig a la laptop y cambia 127.0.0.1 por la IP del primer servidor.
  provisioner "local-exec" {
    interpreter = ["bash", "-c"]
    command     = <<-EOT
      set -euo pipefail
      mkdir -p "$(dirname "${pathexpand(var.kubeconfig_path)}")"
      ssh -i "${pathexpand(var.ssh_private_key_path)}" -o StrictHostKeyChecking=accept-new \
        ${local.first.user}@${local.first.host} 'sudo cat /etc/rancher/k3s/k3s.yaml' \
        | sed "s#https://127.0.0.1:6443#https://${local.first.host}:6443#; s#: default#: k3s-lab#g" \
        > "${pathexpand(var.kubeconfig_path)}"
      chmod 600 "${pathexpand(var.kubeconfig_path)}"
    EOT
  }

  # Al destruir: desinstala K3s del nodo.
  provisioner "remote-exec" {
    when       = destroy
    on_failure = continue
    inline     = ["sudo /usr/local/bin/k3s-uninstall.sh || true"]
  }
}

resource "null_resource" "second_server" {
  depends_on = [null_resource.first_server]

  triggers = {
    version = var.k3s_version
    config  = sha256(local.config[local.second.name])
    script  = sha256(local.installer)
    host    = local.second.host
    user    = local.second.user
    key     = var.ssh_private_key_path
  }

  connection {
    type        = "ssh"
    host        = self.triggers.host
    user        = self.triggers.user
    private_key = file(pathexpand(self.triggers.key))
    timeout     = "2m"
  }

  provisioner "file" {
    content     = local.config[local.second.name]
    destination = "/tmp/k3s-config.yaml"
  }
  provisioner "file" {
    content     = local.audit_policy
    destination = "/tmp/k3s-audit-policy.yaml"
  }
  provisioner "file" {
    content     = local.installer
    destination = "/tmp/install-k3s.sh"
  }
  provisioner "remote-exec" {
    inline = [
      "chmod +x /tmp/install-k3s.sh",
      "sudo K3S_VERSION='${var.k3s_version}' NODE_NAME='${local.second.name}' /tmp/install-k3s.sh",
    ]
  }
  provisioner "remote-exec" {
    when       = destroy
    on_failure = continue
    inline     = ["sudo /usr/local/bin/k3s-uninstall.sh || true"]
  }
}

resource "null_resource" "third_server" {
  depends_on = [null_resource.second_server]

  triggers = {
    version = var.k3s_version
    config  = sha256(local.config[local.third.name])
    script  = sha256(local.installer)
    host    = local.third.host
    user    = local.third.user
    key     = var.ssh_private_key_path
  }

  connection {
    type        = "ssh"
    host        = self.triggers.host
    user        = self.triggers.user
    private_key = file(pathexpand(self.triggers.key))
    timeout     = "2m"
  }

  provisioner "file" {
    content     = local.config[local.third.name]
    destination = "/tmp/k3s-config.yaml"
  }
  provisioner "file" {
    content     = local.audit_policy
    destination = "/tmp/k3s-audit-policy.yaml"
  }
  provisioner "file" {
    content     = local.installer
    destination = "/tmp/install-k3s.sh"
  }
  provisioner "remote-exec" {
    inline = [
      "chmod +x /tmp/install-k3s.sh",
      "sudo K3S_VERSION='${var.k3s_version}' NODE_NAME='${local.third.name}' /tmp/install-k3s.sh",
    ]
  }
  provisioner "remote-exec" {
    when       = destroy
    on_failure = continue
    inline     = ["sudo /usr/local/bin/k3s-uninstall.sh || true"]
  }
}
