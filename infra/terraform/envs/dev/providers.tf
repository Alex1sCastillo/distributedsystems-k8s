provider "kubernetes" {
  config_path = pathexpand(var.kubeconfig_path)
}

provider "flux" {
  kubernetes = {
    config_path = pathexpand(var.kubeconfig_path)
  }
  git = {
    url    = "https://github.com/${var.github_owner}/${var.github_repo}.git"
    branch = "main"
    http = {
      username = "git"
      password = var.github_token
    }
  }
}
