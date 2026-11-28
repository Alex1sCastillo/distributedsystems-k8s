variable "cluster_path" {
  description = "Carpeta del repo que Flux sincroniza (ej. clusters/dev)."
  type        = string
}

variable "age_key_path" {
  description = "Llave privada age con la que Flux descifra los secretos SOPS."
  type        = string
}
