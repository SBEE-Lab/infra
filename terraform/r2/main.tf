resource "cloudflare_r2_bucket" "stalwart_mail_blobs" {
  account_id    = data.sops_file.secrets.data["CLOUDFLARE_ACCOUNT_ID"]
  name          = "stalwart-mail-blobs"
  location      = "apac"
  storage_class = "Standard"

  lifecycle {
    prevent_destroy = true
  }
}

resource "cloudflare_r2_bucket" "stalwart_mail_blobs_backup" {
  account_id    = data.sops_file.secrets.data["CLOUDFLARE_ACCOUNT_ID"]
  name          = "stalwart-mail-blobs-backup"
  location      = "apac"
  storage_class = "Standard"

  lifecycle {
    prevent_destroy = true
  }
}

resource "cloudflare_r2_bucket" "eta_restic_backups" {
  account_id    = data.sops_file.secrets.data["CLOUDFLARE_ACCOUNT_ID"]
  name          = "eta-restic-backups"
  location      = "apac"
  storage_class = "Standard"

  lifecycle {
    prevent_destroy = true
  }
}
