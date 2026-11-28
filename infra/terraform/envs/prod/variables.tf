variable "environment" {
  description = "Nombre del entorno (dev o prod)."
  type        = string
  default     = "prod"
}

variable "nodes" {
  description = "Los 3 servidores K3s. El primero (cluster-init) debe ser una VM por cable."
  type = list(object({
    name  = string
    host  = string
    user  = string
    iface = string
    link  = string
  }))
}

variable "k3s_version" {
  description = "Version fija de K3s."
  type        = string
}

variable "lan_cidr" {
  description = "Red de casa (ej. 192.168.1.0/24)."
  type        = string
}

variable "metallb_range" {
  description = "IPs libres para MetalLB (ej. 192.168.1.240-192.168.1.242)."
  type        = string
}

variable "ssh_private_key_path" {
  description = "Llave privada SSH."
  type        = string
  default     = "~/.ssh/k3s_lab"
}

variable "kubeconfig_path" {
  description = "Kubeconfig que se genera en la laptop."
  type        = string
  default     = "~/.kube/k3s-lab.yaml"
}

variable "age_key_path" {
  description = "Llave privada age para SOPS."
  type        = string
  default     = "~/.config/sops/age/keys.txt"
}

variable "github_owner" {
  description = "Usuario de GitHub dueno del repo."
  type        = string
}

variable "github_repo" {
  description = "Nombre del repo."
  type        = string
}

variable "github_token" {
  description = "Token de GitHub (se pasa con la variable de entorno TF_VAR_github_token, nunca en archivos)."
  type        = string
  sensitive   = true
}

variable "bootstrap_flux" {
  description = "false en la primera aplicacion (crea el cluster), true en la segunda (instala Flux)."
  type        = bool
  default     = true
}
