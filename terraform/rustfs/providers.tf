terraform {
  required_providers {
    minio = {
      source = "aminueza/minio"
    }
    sops = {
      source = "carlpett/sops"
    }
  }
}

locals {
  root_env = data.sops_file.rustfs.data["rustfs-root-env"]
}

provider "minio" {
  minio_server   = "s3.sjanglab.org"
  minio_ssl      = true
  minio_region   = "us-east-1"
  minio_user     = regex("(?m)^RUSTFS_ACCESS_KEY=(.*)$", local.root_env)[0]
  minio_password = regex("(?m)^RUSTFS_SECRET_KEY=(.*)$", local.root_env)[0]
}
