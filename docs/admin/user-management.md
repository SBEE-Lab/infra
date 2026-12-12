# 사용자 관리

사용자 관리는 크게 두 시스템으로 나뉩니다:

| 시스템 | 관리 대상 | 용도 |
|--------|----------|------|
| **NixOS** (`modules/users/`) | SSH 계정, 로컬 사용자 | 서버 접속, 파일시스템, Docker |
| **Authentik** (`auth.sjanglab.org`) | SSO 계정, 그룹 | 웹 서비스 인증, Headscale ACL |

사람 계정은 Terraform에 두지 않습니다. Terraform은 그룹·앱 접근 binding 같은 구조만 관리합니다.

역할 그룹의 멤버는 Slack user group이 정하고, `sjanglab-admins`와 하는 일 그룹 `sjanglab-orders`, `sjanglab-receipts`는 Authentik UI에서 관리합니다.

Headscale ACL은 사용자별 membership 없이 관리자 목록과 `autogroup:member`로 구성합니다.

______________________________________________________________________

## Part 1: SSH 사용자 관리 (NixOS)

### 파일 구조

각 역할별 파일은 `let-in` 바인딩으로 `extraGroups`와 SSH 키를 정의합니다:

| 역할 | 파일 | extraGroups |
|------|------|-------------|
| 관리자 | `modules/users/admins.nix` | `wheel`, `docker`, `admin`, `input` |
| 연구원 | `modules/users/researchers.nix` | `docker`, `researcher`, `input` |
| 학생 | `modules/users/students.nix` | `docker`, `student`, `input` |

> **GPU 그룹**: GPU 접근을 위한 별도 그룹(`video`, `render`)은 사용하지 않습니다. 모든 GPU 작업은 Docker + NVIDIA Container Toolkit 또는 시스템에 설치된 CUDA를 통해 수행됩니다.

### 관리자 계정 (`admins.nix`)

관리자 계정은 다른 역할과 달리 추가 권한이 있습니다:

| 항목 | 설정 | 설명 |
|------|------|------|
| `extraGroups` | `wheel`, `docker`, `admin`, `input` | `wheel`로 sudo 사용 가능 |
| `allowedHosts` | `[ "all" ]` | 모든 호스트 SSH 접근 |
| `root` 키 | `openssh.authorizedKeys.keys` | 관리자 키를 root에도 등록 |
| `trusted-users` | `nix.settings.trusted-users` | Nix 원격 빌드, 캐시 서명 등 가능 |

관리자 추가 시 위 4가지를 모두 설정해야 합니다. `root` 키와 `trusted-users`는 `admins.nix` 내에서 직접 관리됩니다.

### 사용자 추가

파일 상단의 `let` 블록에 SSH 키를 정의하고, `in` 블록에 사용자를 추가합니다. 기존 사용자 아래, 주석 템플릿 위에 작성합니다:

```nix
let
  extraGroups = [
    "docker"
    "student"
    "input"
  ];

  jdoeKeys = [
    "ssh-ed25519 AAAA..."
  ];
in
{
  users.users = {
    # Jane Doe
    jdoe = {
      isNormalUser = true;
      home = "/home/jdoe";
      inherit extraGroups;
      shell = "/run/current-system/sw/bin/bash";
      uid = 3100;  # 고유 UID (학생/연구원: 3000+)
      allowedHosts = [ "rho" "tau" ];
      openssh.authorizedKeys.keys = jdoeKeys;
      expires = "2026-08-31";  # 학생 필수
    };
  };

  # ...주석 템플릿은 그대로 유지...
}
```

주의사항 (파일 상단 NOTICE):

- 주석 템플릿을 수정하지 말 것 (참고용으로만 사용)
- `extraGroups`, `users.deletedUsers`를 직접 수정하지 말 것
- 새 사용자는 주석 위에 작성할 것

### `allowedHosts` 동작

- `[ "all" ]` — 모든 호스트에 SSH 접근 가능 (관리자 기본값)
- `[ "rho" "tau" ]` — 지정 호스트만 접근 가능
- `[ ]` — 어디에도 접근 불가 (학생 기본값이므로 반드시 명시적 지정 필요)

`allowedHosts`에 포함되지 않은 호스트에서는 셸이 `nologin`으로 자동 강제됩니다.

### 배포

```bash
inv deploy --hosts <allowed-hosts>
```

### 사용자 삭제

1. 해당 `.nix` 파일에서 사용자 정의와 키 바인딩을 제거합니다
1. **같은 파일**의 `users.deletedUsers` 목록에 사용자명을 추가합니다

```nix
users.deletedUsers = [ "jdoe" ];
```

배포 시 `systemd.tmpfiles.rules`가 해당 사용자의 홈 디렉토리(`/home/jdoe`)를 자동으로 삭제합니다.

> `/project/<username>/` 등 홈 디렉토리 외 데이터는 자동 삭제되지 않습니다. 필요 시 수동으로 정리합니다.

### 만료 계정 확인

```bash
# 만료/만료 예정 계정 확인
inv expired-accounts

# GitHub 이슈 자동 생성 (만료된 계정)
inv expired-accounts-create-issues

# JSON 출력 (CI 자동화용)
inv expired-accounts-json
```

______________________________________________________________________

## Part 2: Authentik 사용자 관리 (SSO/ACL)

Authentik은 웹 서비스(Nextcloud, Vaultwarden, n8n)의 SSO 인증과 Headscale VPN 접근 제어를 담당합니다. Headscale 사람 계정은 Terraform에서 사전 생성하지 않고, Authentik 그룹 인가를 통과한 사용자의 첫 VPN 로그인 때 OIDC identity로 생성됩니다.

### 그룹 구조

| Authentik 그룹 | Headscale ACL 접근 | 서비스 |
|----------------|-------------------|--------|
| `sjanglab-admins` | `tag:ai` + `tag:apps` + `tag:monitoring` | 전체 |
| `sjanglab-researchers` | `tag:apps` (member) | Nextcloud, Vaultwarden, n8n |
| `sjanglab-students` | `tag:apps` (member) | Nextcloud, Vaultwarden |

> Nextcloud는 public edge에서도 접근 가능하지만 OIDC 인증이 필요합니다. Vaultwarden은 tau의 tailnet proxy를 사용하므로 Headscale VPN과 Authentik 계정이 모두 필요합니다.

### 사용자 추가

역할 그룹(`sjanglab-researchers`, `sjanglab-students`, `sjanglab-staff`)의 멤버는 Slack user group(`@researchers`, `@students`, `@staff`)이 정합니다. eta의 `slack-group-sync`가 Slack 그룹 변경을 받아 몇 초 안에 Authentik 그룹을 맞춥니다. Authentik UI에서 이 세 그룹을 바꾸면 다음 동기화가 되돌립니다. `sjanglab-admins`는 동기화하지 않으며 Authentik UI에서 관리합니다.

1. 요청자를 Slack에 초대하고, 역할에 맞는 Slack user group에 넣습니다
1. 요청자가 `https://auth.sjanglab.org`에서 Slack으로 처음 로그인하면 계정이 만들어집니다. username과 email은 Slack 이메일, 이름은 Slack 실명이며, `sjanglab-pending` 그룹에 들어갑니다
1. 동기화가 Slack user group에 맞춰 역할 그룹을 넣고 `sjanglab-pending`에서 뺍니다. 요청자는 그때부터 앱을 쓸 수 있습니다

Slack user group에 넣기 전에 로그인한 사람은 `sjanglab-pending`에 머물며 어떤 앱도 쓸 수 없습니다. 승인 대기자는 Authentik UI의 `sjanglab-pending` 그룹에서 볼 수 있습니다. 가입은 SBEE Lab workspace의 Slack 계정만 가능합니다.

하는 일 그룹은 역할 그룹에 더해 넣습니다. 주문 담당자는 `sjanglab-orders`에 넣고, 영수증을 처리하는 담당자는 `sjanglab-receipts`에 넣습니다. 두 그룹은 [메일 서버](mail.md)의 공용 메일함을 열고, `sjanglab-receipts`는 Paperless도 엽니다. 담당자는 Slack 역할 그룹에도 그대로 남고, 동기화는 두 그룹을 건드리지 않습니다.

### 역할 변경

Slack user group을 옮기면 됩니다. 동기화는 새 그룹을 먼저 넣고 이전 그룹을 빼므로, 옮기는 동안 접근이 끊기지 않습니다.

### ACL 정책 반영

Headscale ACL에는 사용자별 membership이 없습니다. Headscale OIDC `allowed_groups`가 Authentik 그룹으로 VPN 로그인을 인가합니다. `terraform/headscale`은 관리자 목록이 바뀔 때만 apply합니다.

### 사용자 비활성화

졸업·퇴사 시 Slack에서 처리합니다.

1. Slack user group에서 뺍니다. 동기화가 Authentik 역할 그룹에서 빼므로 앱 접근이 끊깁니다
1. Slack에서 계정을 비활성화합니다. 동기화가 Authentik 계정도 비활성화하고 `slack-group-sync/deactivated` 표시를 남깁니다. Slack에서 다시 활성화하면 이 표시가 있는 계정만 다시 활성화됩니다

이미 열린 앱 세션은 앱이 만료시킬 때까지 남습니다. 즉시 끊어야 하면 Authentik UI의 Directory → Users에서 직접 비활성화합니다. 직접 비활성화한 계정은 동기화가 다시 활성화하지 않습니다.

동기화의 동작과 안전장치는 `packages/slack-group-sync/README.md`를 참조하세요.

______________________________________________________________________

## 온보딩 워크플로우

```mermaid
flowchart LR
  A["users/&lt;role&gt;.nix에<br/>사용자 추가"] --> B["inv deploy"]
  B --> C["Authentik<br/>사용자 생성 · 그룹 배정"]
  C --> D["VPN 설정 안내 발송"]
```

| 단계 | 시스템 | 작업 |
|------|--------|------|
| 1 | NixOS | `modules/users/<role>.nix`에 사용자 추가 |
| 2 | NixOS | `inv deploy --hosts <hosts>` |
| 3 | Authentik | 사용자 생성, 그룹 배정 |
| 4 | — | 사용자에게 VPN 설정 안내 발송 |

## 오프보딩 워크플로우

```mermaid
flowchart LR
  A["사용자 정의 제거<br/>deletedUsers에 추가"] --> B["inv deploy<br/>(홈 디렉토리 삭제)"]
  B --> C["Authentik<br/>비활성화 · 그룹 제거"]
  C --> D["/project 데이터 정리"]
```

| 단계 | 시스템 | 작업 |
|------|--------|------|
| 1 | NixOS | 사용자 정의 제거, `deletedUsers`에 추가 |
| 2 | NixOS | `inv deploy` (홈 디렉토리 자동 삭제) |
| 3 | Authentik | 사용자 비활성화, 그룹에서 제거 |
| 4 | 수동 | `/project/<username>/` 데이터 정리 (필요 시) |

## 그룹별 권한 요약

| 그룹 | NixOS | Authentik | 설명 |
|------|-------|-----------|------|
| `wheel` | O | — | sudo 권한 (관리자만) |
| `docker` | O | — | Docker 사용 |
| `input` | O | — | 입력 장치 접근 |
| `admin` | O | — | 관리자 역할 (NixOS) |
| `researcher` | O | — | 연구원 역할 (NixOS) |
| `student` | O | — | 학생 역할 (NixOS) |
| `sjanglab-admins` | — | O | 전체 서비스 + ACL |
| `sjanglab-researchers` | — | O | 앱 ACL (member) |
| `sjanglab-students` | — | O | 앱 ACL (member) |
| `sjanglab-orders` | — | O | `orders@` 메일함 |
| `sjanglab-receipts` | — | O | `receipts@` 메일함, Paperless |
