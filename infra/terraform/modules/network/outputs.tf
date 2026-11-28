output "metallb_range" {
  description = "Rango que se copia a deploy/platform/configs/metallb-pool.yaml."
  value       = var.metallb_range
}

output "node_ips" {
  description = "IPs de los nodos."
  value       = [for node in var.nodes : node.host]
}
