# Estado de OpenTofu.
# En este laboratorio el estado vive en la laptop (archivo local, ignorado por git) porque los nodos
# estan en una red de casa y no hay un bucket compartido. OpenTofu bloquea el archivo mientras aplica.
#
# Este backend local solo se usa para CREAR el cluster (no puede guardar el estado en un cluster que
# todavia no existe). Despues, la guia (paso 6.5) migra el estado al backend "kubernetes" con bloqueo:
# ver backend-kubernetes.tf.example. En un entorno con nube, la alternativa es un bucket S3 compatible
# (AWS S3, Cloudflare R2, MinIO) con bloqueo nativo:
#
# terraform {
#   backend "s3" {
#     bucket       = "store-tofu-state"
#     key          = "dev/terraform.tfstate"
#     region       = "us-east-1"
#     use_lockfile = true
#   }
# }
terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}
