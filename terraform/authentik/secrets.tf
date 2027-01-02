data "sops_file" "secrets" {
  source_file = "./secrets.yaml"
}

data "sops_file" "oidc_secrets" {
  source_file = "./oidc-secrets.yaml"
}

data "sops_file" "rustfs_secrets" {
  source_file = "./rustfs-secrets.yaml"
}

data "sops_file" "paperless_secrets" {
  source_file = "./paperless-secrets.yaml"
}

data "sops_file" "bulwark_secrets" {
  source_file = "./bulwark-secrets.yaml"
}
