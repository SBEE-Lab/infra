# 객체 스토리지 (RustFS)

`https://s3.sjanglab.org`는 psi에서 실행하는 RustFS S3 호환 객체 스토리지입니다. 관리자는 웹 콘솔에 Authentik으로 로그인하고, 서비스는 Terraform이 만든 전용 IAM 사용자로 S3 API를 호출합니다.

| 항목 | 값 |
|------|----|
| 공개 endpoint | `https://s3.sjanglab.org` (path-style 주소만 지원) |
| 콘솔 | `https://s3.sjanglab.org/rustfs/console/` |
| 데이터 위치 | psi `/data/rustfs` (HDD RAID1, `rustfs` 소유, mode `0700`) |
| 백업 | 없음 |
| NixOS 모듈 | `modules/rustfs/` |
| Terraform unit | `terraform/rustfs` |
| Root credential | `modules/rustfs/secrets.yaml`의 `rustfs-root-env` (psi와 관리자만 복호화) |
| OIDC client secret | `terraform/authentik/rustfs-secrets.yaml`의 `RUSTFS_OIDC_CLIENT_SECRET` |

## 요청 경로

```mermaid
flowchart LR
  client["S3 client / 브라우저"] -- "HTTPS 443" --> eta["eta nginx<br/>공개 TLS 종료"]
  eta -- "wg-admin HTTPS 443" --> psi["psi nginx<br/>s3.sjanglab.org vhost"]
  psi -- "127.0.0.1:9001" --> rustfs["RustFS"]
  local["psi 로컬 client"] -- "/etc/hosts" --> psi
```

eta가 Let's Encrypt 인증서를 발급하고 `acme-sync-rustfs-to-psi`가 psi의 `acme-sync-rustfs` 계정으로 동기화합니다. psi는 `s3.sjanglab.org`를 자기 wg-admin 주소로 해석하므로 psi 안의 client는 eta를 거치지 않습니다.

RustFS는 loopback에서만 listen합니다. S3 port `9000`과 console port `9001` 모두 어떤 인터페이스에도 열지 않습니다. Console port는 콘솔, S3 API, admin API, OIDC callback을 한 origin에서 제공하므로 두 nginx는 `9001`만 사용합니다.

두 proxy는 SigV4 서명을 깨지 않도록 다음 설정을 유지합니다.

- `proxy_pass`에 URI를 붙이지 않아 요청 경로를 그대로 전달합니다.
- `Host`는 `s3.sjanglab.org`와 `s3.sjanglab.org:443`만 그대로 전달하고, 다른 Host는 400으로 거부합니다. client가 `:443`을 붙여 서명해도 서명이 맞습니다.
- `client_max_body_size 0`과 `proxy_request_buffering off`로 크기 제한과 body buffering을 없앱니다.
- proxy timeout은 1800초입니다.

RustFS에 `RUSTFS_SERVER_DOMAINS`를 설정하지 않으므로 virtual-host 주소(`<bucket>.s3.sjanglab.org`)는 동작하지 않습니다. Client에서 path-style을 켭니다. 예를 들어 AWS CLI는 `addressing_style = path`, Terraform AWS provider는 `s3_use_path_style = true`입니다.

## 콘솔 로그인

Authentik application `rustfs`는 `sjanglab-admins` 그룹만 열 수 있습니다. Scope `rustfs`의 property mapping `rustfs-policy`가 관리자에게 `rustfs_policy: ["consoleAdmin"]` claim을 발급합니다.

RustFS는 `RUSTFS_IDENTITY_OPENID_CLAIM_NAME_authentik`과 `RUSTFS_IDENTITY_OPENID_GROUPS_CLAIM_authentik`을 모두 `rustfs_policy`로 설정해 이 claim에서만 policy 이름을 읽습니다. `groups` claim의 Authentik 그룹 이름은 policy가 되지 않습니다. Claim이 없는 로그인은 policy를 받지 않습니다.

Callback URL은 `https://s3.sjanglab.org/rustfs/admin/v3/oidc/callback/authentik`이며 Authentik provider에 strict로 등록되어 있습니다.

## 서비스 계정 추가 { #service-accounts }

서비스마다 IAM 사용자 하나를 만들고, 그 사용자의 policy는 목록에 적은 bucket에만 object 읽기, 쓰기, 삭제와 목록 조회를 허용합니다. 사용자 이름이 access key입니다.

1. `terraform/rustfs/main.tf`의 `local.service_accounts`에 항목을 추가합니다. Key는 사용자 이름(3자 이상)이고 값은 bucket 이름 목록입니다.

   ```hcl
   service_accounts = {
     nextcloud-backup = ["nextcloud-backup"]
   }
   ```

1. 승인된 관리자 환경에서 plan을 검토합니다. Bucket, policy, 사용자, policy attachment가 생성되는지 확인합니다.

   ```bash
   cd terraform
   terragrunt --working-dir rustfs plan
   ```

1. 별도 승인을 받은 뒤 apply합니다.

1. Secret key를 터미널에 출력하지 않고 소비하는 서비스의 SOPS 파일로 바로 옮깁니다.

   ```bash
   terragrunt --working-dir rustfs output -json service_account_secret_keys \
     | jq '."nextcloud-backup"' \
     | sops set --value-stdin modules/<service>/secrets.yaml '["rustfs-secret-key"]'
   ```

Secret key는 R2의 Terraform state에 저장됩니다. Plan, state, output을 공개 경로에 남기지 않습니다.

항목을 지우면 해당 사용자, policy, 빈 bucket이 삭제됩니다. Object가 남은 bucket은 provider가 삭제를 거부하므로 apply가 실패합니다. Bucket을 비우거나 state에서 제거할지는 데이터 소유자와 먼저 정합니다.

## 첫 배포 순서

psi nginx는 `enableReload`가 꺼져 있어 설정이 바뀌면 재시작하고, 시작 전 `nginx -t`가 인증서 파일을 읽습니다. vhost보다 인증서가 먼저 psi에 있어야 nginx 전체가 내려가지 않습니다. 그래서 수신 계정(`rustfs: receive the s3 certificate on psi`)과 eta 노출(`rustfs: expose s3.sjanglab.org through eta`)이 vhost(`rustfs: serve s3 storage on psi`)보다 앞선 커밋에 있습니다. 각 단계는 별도 승인이 필요합니다.

1. `terraform/dns`와 `terraform/authentik`을 apply합니다.
1. `rustfs: expose s3.sjanglab.org through eta` 커밋을 checkout하고 psi, eta 순서로 배포합니다. psi에는 `acme-sync-rustfs` 계정만 생기고 `nginx.conf`는 바뀌지 않습니다.
1. eta가 인증서를 발급하면 `systemctl start acme-sync-rustfs-to-psi`로 동기화하고, psi에 `/var/lib/acme/s3.sjanglab.org/fullchain.pem`이 있는지 확인합니다.
1. 최신 커밋으로 psi를 배포합니다. nginx가 `active`인지 확인합니다.
1. `https://s3.sjanglab.org/health`가 200을 반환하는지 확인합니다. Gatus의 `storage` 그룹 `RustFS` check도 같은 URL을 사용합니다.
1. `terraform/rustfs`를 plan하고 apply합니다.

## 검증 근거

RustFS 1.0.6과 `aminueza/minio` 3.46.3을 로컬에서 실행해 확인한 동작입니다.

- `minio_s3_bucket`, `minio_iam_policy`, `minio_iam_user`, `minio_iam_user_policy_attachment`가 생성되고, 두 번째 plan에서 변경이 없습니다.
- 생성한 사용자는 자기 bucket에서 put, get, list, delete가 되고 다른 bucket, bucket 생성, admin API는 403을 받습니다.
- Console port에서 서명한 S3 요청, admin API, AWS CLI multipart upload가 동작합니다.
- `_authentik` 접미사 OIDC 설정이 로드되고 authorize redirect에 `rustfs` scope가 포함됩니다.

실제 Authentik 로그인과 공개 경로의 SigV4 요청은 배포 후 확인합니다.
