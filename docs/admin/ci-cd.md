# CI/CD

## Nixbot

`https://nixbot.sjanglab.org` — GitHub 연동 Nix CI/CD입니다. 도메인과 check context는 기존 GitHub branch protection을 유지하기 위해 `buildbot` 이름을 계속 사용합니다.

### 구성

```mermaid
flowchart LR
  gh["GitHub App 웹훅"] --> edge["public nginx + TLS<br/>eta :443"]
  edge --> proxy["Nixbot nginx upstream<br/>psi wg-admin :443"]
  proxy --> svc["nixbot<br/>psi"]
  svc --> db["PostgreSQL<br/>psi"]
  svc -- "nix-eval-jobs → nix build" --> nix["local nix daemon<br/>psi"]
  nix --> result["빌드 결과"]
  result --> gh
```

- **Service host**: psi (`nixbot.service`)
- **Public reverse proxy/TLS**: eta (포트 443), wg-admin으로 psi nginx에 프록시
- **DB**: PostgreSQL (psi, local peer auth)
- **Build execution**: psi의 local nix daemon
- **Check context prefix**: `buildbot` (`buildbot/nix-eval`, `buildbot/nix-build ...`)

### 빌드 트리거

- GitHub App-level 웹훅으로 자동 트리거
- GitHub App이 접근 가능한 리포지토리를 Nixbot이 discovery
- 첫 import 때 `build-with-buildbot` 토픽 리포지토리 enable
- 이후에는 웹 UI에서 admin이 project enable/disable
- PR 생성/업데이트와 default branch push 때 `.#checks` 평가/빌드

### 권한

| 항목 | 값 | 설정 위치 |
|------|-----|-----------|
| 빌드 대상 | `SBEE-Lab` 조직, `mulatta` 사용자 | `modules/buildbot/master.nix`: `github.userAllowlist` |
| 웹 관리자 | `github:mulatta` | `modules/buildbot/master.nix`: `admins` |
| 인증 | GitHub OAuth | `services.nixbot.github.oauth*` |

관련 시크릿 (`modules/buildbot/secrets.yaml`, sops 암호화):

| 시크릿 | 용도 |
|--------|------|
| `github-app-private-key` | GitHub App 인증 |
| `github-oauth-secret` | 웹 UI 로그인 |
| `github-webhook-secret` | 웹훅 HMAC 검증 |
| `niks3-sjanglab-auth-token` | 인프라 cache를 `niks3.sjanglab.org`로 push |

### GitHub App 설정

GitHub App 설정은 Nixbot 형식으로 유지해야 합니다.

| 항목 | 값 |
|------|-----|
| Webhook URL | `https://nixbot.sjanglab.org/webhooks/github` |
| OAuth callback | `https://nixbot.sjanglab.org/auth/github/callback` |
| Repository permissions | Contents: Read & write, Checks: Read & write, Issues: Read & write, Metadata: Read-only, Pull requests: Read & write |
| Events | Push, Pull request, Check run, Check suite |

`Contents` 쓰기 권한은 docs effect의 `gh-pages` push와 updater의 update branch push에 필요합니다. `Pull requests` 쓰기 권한은 updater PR 생성에, `Issues` 쓰기 권한은 `auto-merge` label 추가에 필요합니다. 권한을 변경하면 각 installation에서 새 권한 승인이 필요합니다.

### 관리자 변경

Nixbot 관리자를 변경하려면:

1. `modules/buildbot/master.nix`에서 `admins` 목록 수정 (`github:<login>` 형식)
1. GitHub App 설정에서 조직/사용자 권한 업데이트
1. OAuth 시크릿 갱신 필요 시 `sops modules/buildbot/secrets.yaml`로 편집
1. `inv deploy --hosts psi`

### 빌드/effect 재트리거

실패한 빌드와 effect는 Nixbot 웹 UI에서 수동으로 재트리거할 수 있습니다. `https://nixbot.sjanglab.org`에 GitHub 계정으로 로그인한 뒤, 해당 빌드 페이지에서 재시작 버튼을 클릭합니다.

### Hercules-style effects

리포지토리의 `flake.herculesCI`가 Nixbot effect를 정의합니다. Nixbot은 effect 실행 시 GitHub App installation token을 `GitToken` secret으로 전달하고, effect는 이 token으로 git push와 GitHub CLI 작업을 수행합니다.

| Effect | Trigger | 동작 |
|--------|---------|------|
| `docs-pages` | `main` push | `.#docs` 결과를 `gh-pages` 브랜치로 force-push합니다. GitHub Pages source는 `terraform/github/repo.tf`에서 `gh-pages` `/`로 관리합니다. |
| `update-packages` | 매일 03:00 UTC | `.#updater -- --pr`를 실행해 updateable package별 PR을 생성합니다. |

### GitHub Actions release runner

`psi`에는 Docker/BuildKit 및 GPU 검증이 필요한 신뢰된 release workflow 전용 GitHub Actions runner 구성이 있습니다. Runner는 NixOS의 `services.github-runners` systemd service와 dynamic user로 직접 실행되며, k3s Pod나 Docker container 안에서 실행되지 않습니다. Dockerfile의 각 build step은 BuildKit이 별도 container root filesystem에서 실행합니다.

Runner configuration은 `hosts/psi.nix`의 `services.github-runners.release-runner`에 있습니다. 기본 labels는 `self-hosted`, `Linux`, `X64`와 다음 custom labels입니다.

- `psi`
- `gpu`
- `trusted-release`
- `container-release`

Workflow는 네 custom labels를 모두 지정해야 합니다.

```yaml
runs-on: [self-hosted, psi, gpu, trusted-release, container-release]
```

Runner는 host Docker socket을 사용할 수 있으므로 사실상 `psi`의 root와 동등한 권한을 가집니다. Runner group에는 fork/PR workflow를 허용하지 않고, protected branch나 수동 승인된 release workflow만 허용합니다. Runner에는 release Registry의 push-only credential만 workflow secret으로 제공하고 삭제 권한이 있는 Registry 관리자 credential이나 GitHub App private key는 제공하지 않습니다.

#### 최초 활성화

1. `terraform/github/runners.tf`로 `release-runner` group의 접근 정책을 관리합니다. Import block은 기존 group ID `3`을 state에 편입하므로 group을 새로 만들지 않습니다.

1. `terraform/github`에서 `terragrunt plan`을 확인한 뒤 `terragrunt apply`합니다. 저장소는 `SBEE-Lab/containers`, workflow는 `.github/workflows/release.yaml@refs/heads/main`만 허용합니다. 두 허용 목록을 모두 설정해야 작업을 받을 수 있습니다. 다른 리소스의 예상치 못한 변경은 적용하지 않습니다.

1. Organization을 resource owner로 하는 fine-grained PAT를 만들고 Organization permissions의 `Self-hosted runners`를 read/write로 설정합니다. Workflow repository의 contents 권한은 필요하지 않습니다.

1. Token을 출력하거나 저장소에 평문으로 기록하지 말고 다음 명령으로 `hosts/psi.yaml`에 추가합니다.

   ```console
   sops hosts/psi.yaml
   ```

   추가할 key는 다음과 같습니다.

   ```yaml
   github-actions-runner-token: github_pat_...
   ```

1. Configuration 평가와 native CI를 확인한 뒤 승인된 범위만 배포합니다. macOS에서 routine Linux toplevel 빌드를 실행하지 않습니다.

   ```console
   nix eval --raw .#nixosConfigurations.psi.config.system.build.toplevel.drvPath
   inv deploy --hosts psi
   systemctl status github-runner-release-runner.service
   ```

Runner는 persistent registration을 사용하지만 systemd service를 재구성할 때 work directory를 정리합니다. BuildKit의 local/Registry cache와 workflow 자체 cleanup은 별도로 관리합니다. PAT를 갱신하면 sops-nix가 runner service를 재시작하고 재등록합니다.

### 바이너리 캐시 푸시

Nixbot은 인프라 cache 대상으로 선택된 성공 build를 `https://niks3.sjanglab.org`로 push합니다. Token은 systemd credential로 전달되어 command line에 노출되지 않습니다. niks3는 closure metadata와 garbage collection 상태를 psi PostgreSQL에서 추적하고 NAR와 narinfo를 Cloudflare R2에 직접 저장합니다.

## Merge queue

`https://mq.sjanglab.org` — GitHub auto-merge 요청을 default branch별로 직렬화하는 gitea-mq 서비스입니다.

```mermaid
flowchart LR
  pr["auto-merge가 활성화된 PR"] --> mq["gitea-mq<br/>eta"]
  mq --> branch["gitea-mq/batch/*"]
  branch --> ci["Nixbot required checks"]
  ci -- "성공" --> main["default branch"]
  ci -- "실패" --> eject["auto-merge 취소"]
```

- **Service host**: eta (`gitea-mq.service`)
- **Public endpoint/TLS**: eta nginx + ACME
- **DB**: eta PostgreSQL, local peer auth
- **Repository discovery**: `sbee-mq` GitHub App installation
- **Queue policy**: 최대 5개 PR을 한 batch로 검사하고 실패 batch를 분할합니다.
- **Protection policy**: gitea-mq가 default branch에 `gitea-mq` required check ruleset을 관리하고, 기존 repository ruleset의 `sbee-mq` App bypass는 `terraform/github/repo.tf`가 유지합니다.

Default branch의 별도 보호 ruleset은 batch commit에서 실행되는 required checks, 삭제 방지, non-fast-forward 방지만 요구합니다. `pull_request` rule은 검사된 batch commit의 직접 반영을 차단하므로 사용하지 않습니다. `sbee-mq` App에는 기술적인 bypass 권한이 있지만, gitea-mq는 required checks 통과 전 batch를 반영하지 않습니다.

GitHub built-in merge queue는 사용하지 않습니다. Nixbot의 `buildbot/nix-eval`과 `buildbot/nix-build` checks가 통과한 merged tree만 gitea-mq가 반영합니다.

관련 시크릿은 `modules/gitea-mq/secrets.yaml`에 sops로 암호화합니다.

## Package 자동 업데이트

Nixbot scheduled effect가 매일 03:00 UTC에 `.#updater -- --pr`를 실행합니다. Updater는 `packages/*/nix-update-args` 또는 `packages/*/update.py`를 발견해 package별 update branch와 PR을 만듭니다. 현재 `slack-cli`가 `nix-update`/GitHub releases 기반 업데이트 대상으로 등록되어 있습니다.

생성된 PR에는 `auto-merge` label이 붙습니다. auto-merge 워크플로우는 병합 요청을 활성화하고, gitea-mq가 batch의 required checks를 통과한 tree만 반영합니다.

## Flake 입력 자동 업데이트

Dependabot이 매일 `flake.lock`을 검사하여 flake input 최신 커밋 PR을 생성합니다.

```mermaid
flowchart LR
  cron["Dependabot<br/>(매일 03:00 KST)"] -- "flake.lock 검사" --> pr["PR 자동 생성<br/>(flake.lock 변경)"]
  pr -- "auto-merge 요청" --> mq["gitea-mq batch<br/>required checks"]
  mq -- "검사 통과" --> main["main 브랜치"]
  main -- "매시간 update-prefetch" --> prefetch["호스트<br/>/run/next-system"]
  prefetch -- "관리자 승인" --> deploy["inv deploy"]
```

| 항목 | 설정 |
|------|------|
| 설정 파일 | `.github/dependabot.yml` |
| 스케줄 | 매일 03:00 KST |
| 도구 | Dependabot `nix` ecosystem |
| 대상 | 루트 `flake.lock` |
| 그룹 | `flake-inputs` (모든 flake input을 한 PR로 묶음) |
| 병합 | auto-merge 워크플로우와 gitea-mq가 PR을 자동 merge commit으로 병합 |

흐름: flake.lock 변경 → PR 생성 → auto-merge 요청 → gitea-mq batch 검증 → main 반영입니다. 호스트는 main 빌드를 미리 가져오기만 하고 자동으로 적용하거나 재부팅하지 않습니다. 적용은 [배포](deployment.md)의 수동 배포를 따릅니다.

> Flake input 갱신 PR은 Dependabot이 생성합니다. Nixbot은 PR/default-branch의 checks와 선언된 effects를 실행하며, 별도 scheduled effect는 패키지 갱신 PR도 생성합니다.

## Nix 바이너리 캐시

### Harmonia 병행 게시

psi의 Nixbot은 성공한 결과의 closure를 `/var/lib/harmonia-store`에도 복사한다. `127.0.0.1:5752`의 Harmonia는 이 store만 읽고 기존 캐시 키로 서명한다. 마지막 게시 후 30일이 지나면 전용 GC가 해당 root를 해제한다. 다른 root에서 참조하는 경로는 남는다. 게시 실패는 Nixbot 단계 로그에서 확인한다.

### 공개 주소 이전 준비

1. R2에 `cache-r2.sjanglab.org`를 먼저 연결하고 기존 closure를 이 주소에서 복원한다. DNS가 해석되기 전에 eta의 nginx를 재시작하지 않는다.

1. psi와 eta에 프록시를 배포한다. eta는 DNS 챌린지로 `cache.sjanglab.org`의 인증서를 미리 받는다. 공개 주소는 아직 R2에 연결된 상태다.

1. 시험 클라이언트의 hosts 파일에서만 `cache.sjanglab.org`를 eta로 지정한다. 빈 store에서 Harmonia 전용 closure와 R2 전용 closure를 각각 복원한다. 캐시 키를 바꾸지 않는다. `/metrics`, `/serve/`, 쓰기 요청은 공개하지 않는다.

1. 앞 단계의 실측 결과와 롤백 승인을 받은 뒤 `terraform/r2`에서 기존 `cache.sjanglab.org` custom domain만 분리한다. 곧바로 `terraform/dns`에서 eta의 A 레코드를 적용한다. 두 상태는 원자적으로 바뀌지 않으므로 전환 중 짧은 중단이 가능하다. 버킷과 `cache-r2` 도메인은 두 plan에서 모두 유지해야 한다.

1. 외부 소비자에서 두 closure를 다시 복원한다. 실패하면 A 레코드를 제거한 뒤 이전 R2 custom domain을 복구한다. 관찰 중에는 R2 쓰기를 끄지 않는다.

### niks3와 Cloudflare R2

Nixbot은 성공한 closure를 niks3에 등록한 뒤 presigned URL로 R2에 직접 업로드합니다. 모든 호스트는 공개 read endpoint `https://cache.sjanglab.org`를 Nix substituter로 사용하므로 eta를 거쳐 psi에서 읽습니다. psi가 응답하지 않거나 경로가 없으면 eta가 R2를 조회합니다.

| 항목 | 값 |
|------|-----|
| control plane | psi niks3 (`wg-admin:5751`) |
| push endpoint | `https://niks3.sjanglab.org` |
| read endpoint | `https://cache.sjanglab.org` |
| object storage | Cloudflare R2 `niks3` bucket |
| 서명 키 | `modules/niks3/secrets.yaml` (sops 암호화) |
