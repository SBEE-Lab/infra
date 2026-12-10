locals {
  service_accounts = {}

  buckets = toset(flatten(values(local.service_accounts)))
}

resource "minio_s3_bucket" "bucket" {
  for_each = local.buckets

  bucket = each.key
}

resource "minio_iam_policy" "service_account" {
  for_each = local.service_accounts

  name = each.key
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetBucketLocation",
          "s3:ListBucket",
          "s3:ListBucketMultipartUploads",
        ]
        Resource = [for bucket in each.value : "arn:aws:s3:::${bucket}"]
      },
      {
        Effect = "Allow"
        Action = [
          "s3:AbortMultipartUpload",
          "s3:DeleteObject",
          "s3:GetObject",
          "s3:ListMultipartUploadParts",
          "s3:PutObject",
        ]
        Resource = [for bucket in each.value : "arn:aws:s3:::${bucket}/*"]
      },
    ]
  })
}

resource "minio_iam_user" "service_account" {
  for_each = local.service_accounts

  name = each.key
}

resource "minio_iam_user_policy_attachment" "service_account" {
  for_each = local.service_accounts

  user_name   = minio_iam_user.service_account[each.key].name
  policy_name = minio_iam_policy.service_account[each.key].name
}

output "service_account_secret_keys" {
  value     = { for name, user in minio_iam_user.service_account : name => user.secret }
  sensitive = true
}
