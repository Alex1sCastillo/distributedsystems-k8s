# Modulo "flux-bootstrap": instala Flux en el cluster y lo conecta con el repo de GitHub.
# OpenTofu solo hace el arranque; todo lo demas (plataforma y aplicaciones) lo aplica Flux desde Git.

resource "kubernetes_namespace_v1" "flux_system" {
  metadata {
    name = "flux-system"
  }
  lifecycle {
    ignore_changes = [metadata]
  }
}

# Llave para descifrar secretos SOPS (la publica va en .sops.yaml; la privada nunca va a Git).
resource "kubernetes_secret_v1" "sops_age" {
  metadata {
    name      = "sops-age"
    namespace = kubernetes_namespace_v1.flux_system.metadata[0].name
  }
  data = {
    "age.agekey" = file(pathexpand(var.age_key_path))
  }
}

resource "flux_bootstrap_git" "this" {
  depends_on = [kubernetes_secret_v1.sops_age]

  embedded_manifests = true
  path               = var.cluster_path
  components_extra   = ["image-reflector-controller", "image-automation-controller"]
  interval           = "1m0s"
}
