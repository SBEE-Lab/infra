# Cloudflare R2

This stack owns R2 buckets for object-heavy services:

- `niks3`, plus its fallback read domain `cache-r2.sjanglab.org`
- Stalwart mail blob buckets
- `eta-restic-backups`, reserved for eta PostgreSQL and Vaultwarden Restic repositories

The niks3 bucket is protected from accidental Terraform destruction because
niks3 tracks object reachability separately in PostgreSQL.

Each service needs its own R2 S3 API token scoped to Object Read & Write on only
its bucket. Cloudflare reveals that token's secret once, so bootstrap it outside
Terraform and store the pairs in the matching module secrets file. The eta Restic
bucket needs a dedicated token scoped to that bucket; PostgreSQL and Vaultwarden
use separate repository prefixes. Bucket declarations do not copy existing archives or configure backup client destinations. Configure `hosts/eta/restic/` separately and validate backup and isolated recovery before retiring any old repository. Do not reuse
the Terraform state or Cloudflare provider credentials.
