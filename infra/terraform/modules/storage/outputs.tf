output "retain_class_name" {
  value = kubernetes_storage_class_v1.local_retain.metadata[0].name
}
