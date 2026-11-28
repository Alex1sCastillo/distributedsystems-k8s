# Entorno prod (definido pero no aplicado en el laboratorio: solo hay un juego de maquinas): crea el cluster K3s de 3 nodos y arranca Flux.
# Se aplica en dos pasos (ver guia):
#   1) tofu apply -target=module.network -target=module.k3s_nodes   (crea el cluster y el kubeconfig)
#   2) tofu apply                                                    (storage + Flux)

module "network" {
  source               = "../../modules/network"
  nodes                = var.nodes
  ssh_private_key_path = var.ssh_private_key_path
  lan_cidr             = var.lan_cidr
  metallb_range        = var.metallb_range
}

module "k3s_nodes" {
  source               = "../../modules/k3s-nodes"
  depends_on           = [module.network]
  nodes                = var.nodes
  k3s_version          = var.k3s_version
  ssh_private_key_path = var.ssh_private_key_path
  kubeconfig_path      = var.kubeconfig_path
}

module "storage" {
  source     = "../../modules/storage"
  depends_on = [module.k3s_nodes]
}

module "flux_bootstrap" {
  source       = "../../modules/flux-bootstrap"
  count        = var.bootstrap_flux ? 1 : 0
  depends_on   = [module.storage]
  cluster_path = "clusters/${var.environment}"
  age_key_path = var.age_key_path
}
