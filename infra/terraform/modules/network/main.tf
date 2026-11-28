# Modulo "network": prepara la red de cada nodo para K3s.
# - Abre en el firewall (ufw o firewalld, si estan activos) solo los puertos que K3s, Flannel,
#   etcd y MetalLB necesitan, y solo desde la LAN y las redes internas del cluster.
# - Activa la sincronizacion de hora (etcd y los certificados la necesitan).
# La LAN fisica no se crea aqui (es la red de tu casa); se documenta en variables.

resource "null_resource" "firewall" {
  for_each = { for node in var.nodes : node.name => node }

  triggers = {
    script  = filesha256("${path.module}/scripts/configure-node-network.sh")
    lan     = var.lan_cidr
    pods    = var.pod_cidr
    service = var.service_cidr
  }

  connection {
    type        = "ssh"
    host        = each.value.host
    user        = each.value.user
    private_key = file(pathexpand(var.ssh_private_key_path))
    timeout     = "2m"
  }

  provisioner "file" {
    source      = "${path.module}/scripts/configure-node-network.sh"
    destination = "/tmp/configure-node-network.sh"
  }

  provisioner "remote-exec" {
    inline = [
      "chmod +x /tmp/configure-node-network.sh",
      "sudo /tmp/configure-node-network.sh '${var.lan_cidr}' '${var.pod_cidr}' '${var.service_cidr}'",
    ]
  }
}
