output "kubeconfig" {
  description = "Exporta esta ruta en KUBECONFIG para usar kubectl."
  value       = module.k3s_nodes.kubeconfig_path
}

output "api_endpoint" {
  value = module.k3s_nodes.api_endpoint
}

output "metallb_range" {
  value = module.network.metallb_range
}
