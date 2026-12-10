data "sops_file" "secrets" {
  source_file = "./secrets.yaml"
}

data "sops_file" "oidc_secrets" {
  source_file = "./oidc-secrets.yaml"
}

data "sops_file" "rustfs_secrets" {
  source_file = "./rustfs-secrets.yaml"
}
