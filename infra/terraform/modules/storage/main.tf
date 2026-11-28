# Modulo "storage": clases de almacenamiento del cluster.
# K3s trae local-path (borra los datos al borrar el PVC). Para bases de datos se crea
# local-path-retain, que conserva el volumen aunque se borre el PVC por error.
resource "kubernetes_storage_class_v1" "local_retain" {
  metadata {
    name = var.retain_class_name
    labels = {
      "app.kubernetes.io/managed-by" = "opentofu"
    }
  }
  storage_provisioner    = "rancher.io/local-path"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = false
}
