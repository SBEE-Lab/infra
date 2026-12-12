# 메일 (Stalwart)

eta의 Stalwart 1.x가 `sjanglab.org` 메일을 받습니다. 바깥으로 나가는 메일은 Resend relay로 보내고, DKIM 서명은 Resend가 합니다. Stalwart는 서명하지 않습니다.

| 항목 | 값 |
|------|----|
| 서버 이름 | `stalwart.sjanglab.org`. MX, SMTP 배너와 EHLO, 관리 화면과 JMAP이 모두 이 이름을 씁니다 |
| 포트 | SMTP `25`, submission `465`(implicit TLS)와 `587`(STARTTLS), IMAP `993`, ManageSieve `4190` |
| HTTP | `127.0.0.1:8082`. eta nginx가 `https://stalwart.sjanglab.org`로 공개합니다 |
| `mail.sjanglab.org` | 웹메일용으로 남겨 둔 이름입니다. 지금은 아무것도 제공하지 않습니다 |
| PTR | `terraform/vultr`의 `vultr_reverse_ipv4.eta`가 eta IP의 PTR을 `stalwart.sjanglab.org`로 둡니다 |
| 데이터 | eta 로컬 PostgreSQL DB `stalwart-mail` |
| 메일 blob | R2 `stalwart-mail-blobs`. 백업은 [백업](backup.md)을 따릅니다 |
| 패키지 | `overlays/stalwart/`가 Stalwart를 1.2.4에 고정합니다. nixpkgs가 버전을 올려도 바뀌지 않으므로, 올릴 때는 이 overlay와 VM check를 함께 고칩니다. 1.x NixOS 모듈은 아직 upstream에 머지되지 않은 NixOS/nixpkgs#552103을 SBEE-Lab/nixpkgs fork에 실어 씁니다 |
| NixOS 모듈 | `modules/stalwart/` (`server.nix`가 서버 선언, `authentik.nix`가 OIDC 디렉터리, `default.nix`가 eta의 비밀 연결) |
| VM check | `modules/stalwart/test/` |

## 설정 구조

Stalwart 1.x의 설정 파일에는 데이터 저장소만 들어갑니다. 나머지 설정은 DB 안의 registry에 있고, `stalwart-provision.service`가 `stalwart-cli apply`로 registry를 `server.nix`의 `services.stalwart.provision` 선언에 맞춥니다.

- listener, 도메인, 인증서, 외부 발송 route, tracer, OIDC 디렉터리는 reconcile합니다. 선언에 없는 객체는 지워지므로 관리 화면에서 고친 내용은 다음 provision에서 되돌아갑니다. 바꿀 내용은 `server.nix`나 `authentik.nix`에 씁니다.
- 관리자 비밀번호, R2 키, Resend 키와 ACME 인증서는 systemd credential로 전달하고, registry에는 `/run/credentials/stalwart.service/` 아래 경로만 남습니다.
- 관리자 계정 `admin`은 `STALWART_RECOVERY_ADMIN`으로 만드는 fallback 관리자입니다.
- 설정 reload는 listener 소켓과 blob 저장소를 다시 열지 않습니다. 이 둘을 바꾼 뒤에는 provision이 끝나고 `systemctl restart stalwart.service`를 실행해야 적용됩니다.

## 로그인

Stalwart의 인증 디렉터리는 Authentik `bulwark` provider를 issuer로 두는 OIDC 디렉터리입니다. 사람 계정에는 비밀번호가 없습니다. 웹메일은 Authentik access token으로, 메일 클라이언트는 app password로 로그인합니다. 비밀번호로 로그인하는 계정은 fallback 관리자 `admin`뿐입니다.

### 웹메일

웹메일(Bulwark)은 Authentik에서 받은 access token을 Stalwart에 그대로 보냅니다. Stalwart는 디렉터리를 열 때 받아 둔 provider의 JWKS로 토큰 서명을 eta 안에서 확인합니다. 그래서 요청마다 Authentik을 부르지 않습니다. 토큰은 다음 조건을 모두 만족해야 합니다.

| 항목 | 조건 |
|------|------|
| 형식 | JWT. opaque token은 거부합니다 |
| `aud` | `bulwark` |
| `exp` | 지나지 않았을 것. Authentik은 5분짜리 토큰을 발급합니다 |
| scope | `urn:ietf:params:oauth:scope:`의 `mail`, `contacts`, `calendars`, `files`와 `urn:stalwart:oauth:scope:security` 중 하나 이상 |
| `mail_name` | 토큰에 있으면 userinfo를 부르지 않습니다. 없으면 새 토큰마다 Authentik userinfo를 부릅니다 |

메일 주소는 `<Slack 이메일의 @ 앞부분>@sjanglab.org`이고, Stalwart는 첫 요청에서 이 계정을 만듭니다. Slack으로 가입한 계정은 username과 email이 모두 Slack 이메일입니다([사용자 관리](user-management.md)). 관리자가 Authentik에서 따로 설정할 것은 없습니다.

다른 Authentik 사용자의 이메일 앞부분이 같으면 mapping은 `mail_name`을 주지 않습니다. 두 사람이 같은 메일함을 열지 않게 하려는 것입니다. 그 사람은 메일에 로그인할 수 없고, 계정도 만들어지지 않습니다. 이 경우는 관리자가 따로 처리합니다.

이메일 앞부분이 공용 메일함 이름(`infra`, `orders`, `receipts`, `postmaster`, `abuse`)과 같아도 mapping은 `mail_name`을 주지 않습니다. Stalwart는 같은 이름의 그룹 계정이 있으면 그 사람의 로그인을 거부합니다.

Stalwart는 Authentik 기본 `groups` 클레임을 읽지 않고 `mail_groups`만 읽습니다. Stalwart는 읽은 그룹 이름마다 그룹 계정을 만드는데, `groups`에는 모든 Authentik 그룹이 들어 있기 때문입니다.

`terraform/authentik/oidc.tf`의 `bulwark` provider에는 위 scope 다섯 개의 mapping이 붙어 있습니다.

- mail scope mapping이 `mail_name`을 돌려주고, `include_claims_in_id_token`이 그 값을 access token에 넣습니다.
- 웹메일이 app password를 만들려면 토큰에 `urn:stalwart:oauth:scope:security`가 있어야 합니다.
- 새 app password는 계정의 모든 권한을 요청합니다. Stalwart는 토큰 scope 밖의 권한을 거부하고, Bulwark는 거부된 권한을 빼고 최대 10번 다시 요청합니다. mail과 security scope만 있으면 빼야 할 권한이 100개를 넘어 10번 안에 끝나지 않습니다. mail, contacts, calendars, files scope가 모두 있으면 settings 권한 14개만 빠집니다.

### 공용 메일함

공용 메일함은 하는 일마다 하나씩 둡니다. 직책은 Slack이 동기화하는 역할 그룹이 정하고, 그 위에 하는 일 그룹을 더합니다.

| 메일함 | 받는 메일 | Authentik 그룹 |
|--------|-----------|----------------|
| `infra@` | 서버 알림, DMARC 보고서. `postmaster@`와 `abuse@`도 여기로 옵니다 | `sjanglab-admins` |
| `orders@` | 업체의 견적, 주문 확인, 배송 안내 | `sjanglab-orders` |
| `receipts@` | 영수증과 청구서. Paperless가 가져갑니다 | `sjanglab-receipts` |

- 세 메일함은 `modules/stalwart/server.nix`가 그룹 계정으로 미리 만듭니다. 멤버가 없어도 메일을 받습니다. 메일은 멤버에게 나눠 보내지 않고 메일함 하나에 쌓입니다.
- 그룹과 메일함의 대응은 `terraform/authentik/oidc.tf`의 mail mapping이 `mail_groups` 클레임으로 넘깁니다. 대응표에 없는 그룹은 넘기지 않습니다.
- Stalwart는 웹메일 로그인마다 `mail_groups`로 멤버십을 다시 맞춥니다. 그룹에서 빠진 사람은 다음 웹메일 로그인부터 메일함을 볼 수 없습니다. app password 로그인은 멤버십을 다시 맞추지 않으므로, 메일 클라이언트만 쓰는 사람은 웹메일에 다시 로그인할 때까지 메일함이 남습니다.
- 멤버는 웹메일에서 메일함을 추가 계정으로 보고, IMAP에서는 `Shared Folders/<메일함>@sjanglab.org` 아래에서 봅니다.
- `sjanglab-orders`와 `sjanglab-receipts`는 지금 Authentik에서 관리합니다. Slack user group `@orders`, `@receipts`로 옮기려면 Slack 그룹에 사람을 먼저 넣은 뒤 `slack-group-sync`의 `TASK_GROUPS`와 `terraform/authentik/slack-group-sync.tf`의 `slack_synced_groups`에 더합니다. 순서가 바뀌면 동기화가 빈 Slack 그룹에 맞춰 지금 멤버를 뺍니다.

### 메일 클라이언트

IMAP과 SMTP는 app password로 로그인합니다. 사용자는 웹메일 설정의 계정 보안 화면에서 app password를 만듭니다. 값은 `app_`로 시작합니다.

| 항목 | 값 |
|------|----|
| 서버 | `stalwart.sjanglab.org` |
| IMAP | `993`, TLS |
| SMTP | `465`(TLS) 또는 `587`(STARTTLS) |
| 사용자 이름 | 전체 주소 `<username>@sjanglab.org` |
| 비밀번호 | app password |

app password가 아닌 비밀번호는 OIDC 디렉터리로 갑니다. OIDC 디렉터리는 비밀번호를 받지 않으므로 로그인이 거부됩니다.

### 계정 끄기

Authentik에서 계정을 비활성화하면 Authentik이 그 사람의 refresh token을 지웁니다. 웹메일은 이미 받은 access token이 끝나는 5분 안에 끊깁니다. app password 로그인은 Authentik을 거치지 않으므로, 이미 만든 app password로는 IMAP과 SMTP를 계속 쓸 수 있습니다. Authentik 비활성화를 Stalwart에 자동으로 옮기는 작업은 아직 없습니다.

그때까지 관리자가 eta에서 Stalwart 계정의 `authenticate` 권한을 끕니다. Stalwart의 SCIM 비활성화와 같은 방식이고, app password와 웹메일 로그인이 함께 막힙니다. `modules/stalwart/test`의 T12가 같은 변경으로 app password가 막히는지 확인합니다.

```bash
export STALWART_URL=http://127.0.0.1:8082 STALWART_USER=admin
export STALWART_PASSWORD="$(cat /run/secrets/stalwart-admin-password)"
nix run nixpkgs#stalwart-cli -- query Account --where name=<username> --fields id,emailAddress
nix run nixpkgs#stalwart-cli -- update Account <id> --json \
  '{"permissions": {"@type": "Merge", "enabledPermissions": {}, "disabledPermissions": {"authenticate": true}}}'
```

다시 켤 때는 `permissions`를 `{"@type": "Inherit"}`로 돌립니다.

### Authentik이 늦게 뜬 경우

Stalwart는 시작할 때와 설정을 reload할 때만 OIDC 디렉터리를 열고, Authentik discovery를 30초 동안 다시 시도합니다. eta가 재부팅되어 Authentik이 그보다 늦게 준비되면 웹메일 로그인이 실패합니다. 메일 수신과 app password 로그인은 영향을 받지 않습니다. `systemctl restart stalwart-provision.service`를 실행하면 provision 끝의 설정 reload가 디렉터리를 다시 엽니다.

## 빈 DB로 처음 시작하기

빈 DB로 시작한 Stalwart는 기본 listener를 `443`과 `8080`에 엽니다. provision은 `127.0.0.1:8082`로 접속하므로 Stalwart에 닿지 못하고, `stalwart-provision.service`는 300초 뒤 실패합니다. eta에서는 `443`을 nginx가 이미 씁니다. 처음 한 번은 recovery mode로 `127.0.0.1:8082`에 띄워 provision합니다. `modules/stalwart/test`가 같은 절차를 VM에서 실행합니다.

1. DB가 없으면 `systemctl restart postgresql-setup.service`로 빈 DB `stalwart-mail`을 만듭니다.

1. 일시적인 drop-in으로 recovery mode를 켭니다. `/run` 아래 파일이므로 재부팅하면 사라집니다.

   ```bash
   mkdir -p /run/systemd/system/stalwart.service.d
   cat > /run/systemd/system/stalwart.service.d/bootstrap.conf <<'EOF'
   [Service]
   Environment=STALWART_RECOVERY_MODE=true
   Environment=STALWART_RECOVERY_MODE_BIND=127.0.0.1
   Environment=STALWART_RECOVERY_MODE_PORT=8082
   EOF
   systemctl daemon-reload
   ```

1. `systemctl start stalwart-provision.service`가 성공하는지 확인합니다. Stalwart가 멈춰 있으면 함께 시작합니다.

1. drop-in을 지우고 일반 모드로 다시 시작합니다.

   ```bash
   rm /run/systemd/system/stalwart.service.d/bootstrap.conf
   systemctl daemon-reload
   systemctl restart stalwart.service
   ```

1. `systemctl start stalwart-provision.service`를 한 번 더 실행합니다. `journalctl -u stalwart-provision`에 `Removed` 줄이 없고 `Done:` 줄의 `created`가 1이면 registry가 선언과 같습니다. 1은 마지막의 설정 reload 요청입니다. `stalwart-cli`는 일치한 객체를 모두 `updated`로 셉니다.
