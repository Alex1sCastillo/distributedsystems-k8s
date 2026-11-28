# Estado remoto con bloqueo (plan, fase 1). El estado se guarda como Secret del propio cluster
# (kube-system/tfstate-default-store-dev, cifrado en etcd por secrets-encryption) y OpenTofu toma un
# Lease de Kubernetes como candado mientras hace plan o apply. Asi la laptop y el runner de CI comparten
# el mismo estado sin pisarse.
#
# Se activa DESPUES de crear el cluster (guia, paso 6.5), porque este backend vive dentro del cluster:
#   cp backend.tf backend-local.tf.example
#   cp backend-kubernetes.tf.example backend.tf
#   tofu init -migrate-state -force-copy
terraform {
  backend "kubernetes" {
    secret_suffix = "store-dev"
    namespace     = "kube-system"
    config_path   = "~/.kube/k3s-lab.yaml"
  }
}
