# Cloudflare R2

This stack owns R2 buckets for object-heavy services:

- `niks3`, plus its public read domain `cache.sjanglab.org`
- Stalwart mail blob buckets
- `eta-restic-backups`, reserved for eta PostgreSQL and Vaultwarden Restic repositories
- `rho-restic-backups` and `tau-restic-backups`, each holding only that host's Restic
  repository of its own service state

The niks3 bucket is protected from accidental Terraform destruction because
niks3 tracks object reachability separately in PostgreSQL.

Each service needs its own R2 S3 API token scoped to Object Read & Write on only
its bucket. Cloudflare reveals that token's secret once, so bootstrap it outside
Terraform and store the pairs in the matching module secrets file. The eta Restic
bucket needs a dedicated token scoped to that bucket; PostgreSQL and Vaultwarden
use separate repository prefixes. rho and tau each get their own bucket and token
rather than prefixes in a shared bucket, because a token is scoped to buckets, not
prefixes, so a shared bucket would let one host read and delete the other's backups. Bucket declarations do not copy existing archives or configure backup client destinations. Configure `modules/backup/restic.nix` and the host files separately and validate backup and isolated recovery before retiring any old repository. Do not reuse
the Terraform state or Cloudflare provider credentials.
