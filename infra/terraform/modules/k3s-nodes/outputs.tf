output "kubeconfig_path" {
  description = "Ruta del kubeconfig generado."
  value       = var.kubeconfig_path
  depends_on  = [null_resource.third_server]
}

output "api_endpoint" {
  description = "Direccion del API server."
  value       = "https://${local.first.host}:6443"
}
