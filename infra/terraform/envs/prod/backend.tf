# En prod el estado debe ser remoto y con bloqueo. Ejemplo con un bucket S3 compatible:
# terraform {
#   backend "s3" {
#     bucket       = "store-tofu-state"
#     key          = "prod/terraform.tfstate"
#     region       = "us-east-1"
#     use_lockfile = true
#   }
# }
terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}
