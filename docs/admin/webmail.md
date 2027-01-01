# 웹메일

`https://mail.sjanglab.org`는 eta의 Bulwark 웹메일입니다. 메일 서버는 같은 호스트의 Stalwart(`stalwart.sjanglab.org`)이고, 로그인은 Authentik이 맡습니다. 토큰 검증과 메일함 이름 규칙은 [메일 서버](mail.md)에 있습니다.

## 로그인

1. `https://mail.sjanglab.org`를 엽니다. 로그인 화면에는 SSO 버튼만 있습니다.
1. SSO 버튼을 누르면 Authentik으로 이동합니다. Authentik 로그인 수단은 Slack 하나입니다.
1. 처음 로그인하면 Authentik이 동의 화면을 띄웁니다. 승인하면 웹메일로 돌아옵니다.

사용자에게는 Authentik 비밀번호도 Stalwart 비밀번호도 없습니다. 웹메일은 Authentik이 발급한 access token으로 Stalwart의 JMAP을 호출합니다. 메일 클라이언트용 app password는 웹메일 설정의 계정 보안 화면에서 만듭니다.

## 로그인할 수 있는 사람

역할 그룹 `sjanglab-admins`, `sjanglab-researchers`, `sjanglab-students`, `sjanglab-staff`의 멤버입니다. 목록은 `terraform/authentik/access.tf`의 `app_groups.bulwark`에 있습니다. Authentik은 권한이 없는 사람에게 토큰을 발급하지 않으므로 Stalwart에도 그 사람의 계정이 생기지 않습니다.

## 구성 요소

| 구성 요소 | 위치 | 역할 |
|-----------|------|------|
| Authentik application `bulwark` | `terraform/authentik/oidc.tf` | confidential client, `offline_access`, Stalwart scope |
| Bulwark | `modules/bulwark/default.nix` | 웹 UI. 토큰 교환은 서버에서 client secret으로 수행 |
| nginx `mail.sjanglab.org` | `modules/bulwark/default.nix` | `/`는 Bulwark, `/.well-known/jmap`·`/jmap/`·`/dav/`는 Stalwart로 프록시 |
| DNS `mail.sjanglab.org` | `terraform/dns/main.tf` | eta A 레코드 |

Bulwark의 JMAP 주소는 웹메일 origin 자체입니다. nginx가 Stalwart의 session 응답에 든 `https://stalwart.sjanglab.org/`와 `wss://stalwart.sjanglab.org/` 주소를 `mail.sjanglab.org`로 바꾸므로, 브라우저는 다른 origin을 호출하지 않고 Stalwart에 CORS 설정도 필요 없습니다.

Bulwark는 `openid email profile offline_access`에 더해 `urn:ietf:params:oauth:scope:`의 `mail`, `contacts`, `calendars`, `files`와 `urn:stalwart:oauth:scope:security`를 요청합니다. 이 다섯 scope가 모두 있어야 app password를 만들 수 있습니다. 이유는 [메일 서버](mail.md)의 웹메일 항목에 있습니다.

redirect URI는 `^https://mail\.sjanglab\.org/[a-zA-Z-]+/auth/callback$` 정규식입니다. Bulwark는 화면 언어를 callback 경로에 넣고, 지원 언어마다 경로가 다릅니다.

## 시크릿

| 값 | 위치 |
|----|------|
| OAuth client secret | `terraform/authentik/bulwark-secrets.yaml`의 `BULWARK_OIDC_CLIENT_SECRET` |
| 세션 암호화 키 | `modules/bulwark/secrets.yaml`의 `bulwark-session-secret` |
| 플러그인 번들 서명용 Ed25519 키 | `modules/bulwark/secrets.yaml`의 `bulwark-plugin-signing-key` |

Bulwark는 세 값을 systemd credential로 받습니다. 관리 설정 디렉터리가 Nix store에 있어 읽기 전용이므로 서명 키를 Bulwark가 직접 만들 수 없습니다.

## 플러그인

`external-link-warning`과 `external-mail-warning`을 강제로 켭니다. 두 플러그인은 `sjanglab.org`를 신뢰 도메인으로 봅니다. 플러그인 registry는 `modules/bulwark/default.nix`에서 빌드 단계로 만듭니다. NixOS 모듈의 `services.bulwark.plugins`는 평가 중에 manifest를 읽어 import-from-derivation이 필요하고 `bundleHash`를 넣지 않습니다. NixOS/nixpkgs#561326이 들어오면 모듈 옵션으로 바꿉니다.
