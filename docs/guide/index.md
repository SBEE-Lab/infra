# 사용자 가이드

SBEE Lab 웹 서비스의 계정과 로그인 절차를 안내합니다.

## 시작하기 전에

| 준비물 | 설명 |
|--------|------|
| **Authentik 계정** | 관리자에게 [접근 권한 요청](requesting-access.md) 후 이메일로 초대 수신 |

## 온보딩 순서

```mermaid
flowchart LR
  A["접근 권한 요청"] --> C["첫 로그인<br/>(Authentik SSO)"]
  C --> D["서비스 사용"]
```

1. 관리자에게 [접근 권한 요청](requesting-access.md)
1. [첫 로그인](first-login.md) (Authentik SSO)

## 서비스 접속 경로

| 서비스 | URL | 네트워크 | 인증 |
|--------|-----|----------|------|
| [Nextcloud](nextcloud.md) | `cloud.sjanglab.org` | 공개 | OIDC |
| [Vaultwarden](vaultwarden.md) | `vault.sjanglab.org` | 공개 | OIDC |
| [Upterm](upterm.md) | `upterm.sjanglab.org` | 공개 relay | GitHub user allow-list |

모든 웹 서비스는 공개 주소로 접속합니다. 별도 클라이언트 설치는 필요 없으며, 로그인은 Authentik SSO가 처리합니다.

## 접근 권한

| 서비스 | 관리자 | 연구원 | 학생 |
|--------|--------|--------|------|
| Nextcloud | O | O | O |
| Vaultwarden | O | O | O |
| Upterm | O | O | O |

> **SSH 접속이 필요한 경우**: 서버에 SSH로 직접 접속하여 연구 작업을 수행하려면 [연구·개발 환경](../dev/index.md)을 참조하세요.
