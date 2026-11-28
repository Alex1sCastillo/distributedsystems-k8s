variable "nodes" {
  description = "Exactamente 3 servidores K3s. El primero hace cluster-init (conviene que sea un nodo por cable)."
  type = list(object({
    name  = string
    host  = string
    user  = string
    iface = string
    link  = string
  }))

  validation {
    condition     = length(var.nodes) == 3
    error_message = "Se necesitan exactamente 3 servidores para que etcd tenga quorum (2 de 3)."
  }
}

variable "k3s_version" {
  description = "Version fija de K3s (ej. v1.37.2+k3s1)."
  type        = string
}

variable "ssh_private_key_path" {
  description = "Llave privada SSH para entrar a los nodos."
  type        = string
}

variable "kubeconfig_path" {
  description = "Donde se guarda el kubeconfig del cluster en la laptop."
  type        = string
}

variable "extra_tls_sans" {
  description = "Nombres o IPs extra para el certificado del API server."
  type        = list(string)
  default     = []
}
