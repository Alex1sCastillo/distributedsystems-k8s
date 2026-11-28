variable "nodes" {
  description = "Nodos del cluster (el primero hace cluster-init)."
  type = list(object({
    name  = string
    host  = string
    user  = string
    iface = string
    link  = string
  }))
}

variable "ssh_private_key_path" {
  description = "Llave privada SSH con la que OpenTofu entra a cada nodo."
  type        = string
}

variable "lan_cidr" {
  description = "Red local donde viven los nodos (ej. 192.168.1.0/24)."
  type        = string
}

variable "metallb_range" {
  description = "Rango de IPs libres de la LAN que MetalLB puede anunciar (ej. 192.168.1.240-192.168.1.242)."
  type        = string
}

variable "pod_cidr" {
  description = "Red de pods de K3s."
  type        = string
  default     = "10.42.0.0/16"
}

variable "service_cidr" {
  description = "Red de Services de K3s."
  type        = string
  default     = "10.43.0.0/16"
}
