variable "retain_class_name" {
  description = "Nombre de la StorageClass que conserva los datos al borrar un PVC."
  type        = string
  default     = "local-path-retain"
}
