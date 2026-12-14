# 네트워크

NixOS host inventory와 WireGuard peer 설정을 평가한 최신 구성은 [자동 생성 논리 네트워크 토폴로지](network-topology.md)에서 확인합니다. 설정 변경 후 `inv update-network-topology`으로 갱신합니다.

## 논리 네트워크 개요

Underlay host grouping, NAT gateway, `wg-admin` peer 관계와 평가된 주소는 [자동 생성 논리 네트워크 토폴로지](network-topology.md)를 source of truth로 사용합니다. 이 문서는 각 레이어의 운영 정책을 설명합니다.

| 레이어 | 기술 | 용도 | 대역 |
|--------|------|------|------|
| Underlay | VPS, KREN, 연구실 NAT | 호스트의 물리 IPv4 연결 | 네트워크별 상이 |
| WireGuard | `wg-admin` | 인프라 관리 (SSH, DB, 모니터링) | `10.100.0.0/24` |

## WireGuard (`wg-admin`)

인프라 관리용 메시 VPN입니다. SSH, DB, 모니터링 트래픽이 이 네트워크를 통합니다.

- 인터페이스: `wg-admin`
- 포트: `51820/UDP`
- 대역: `10.100.0.0/24`
- PersistentKeepalive: 25초

rho와 tau는 공개 WireGuard endpoint가 없으며, 공인 eta 또는 KREN NAT로 공개된 psi endpoint에 먼저 연결합니다.

## 사용자 접근 경로

사용자 기기는 어떤 사설망에도 참여하지 않습니다. 모든 사람의 접근은 eta의 공개 인터페이스에서 시작합니다.

| 경로 | 진입점 | 인증 | upstream |
|------|--------|------|----------|
| 웹 서비스 | eta nginx `443` | Authentik Forward Auth 또는 앱 OIDC | 대상 호스트의 wg-admin 주소 |
| SSH | eta bastion `jump.sjanglab.org:10022` | 공개키 | ProxyJump로 대상 호스트의 wg-admin `10022` |
| Nix gRPC 빌더 store | eta stream proxy `50051` | psi에서 종료하는 mTLS | psi wg-admin `50051` |

SSH 설정은 [SSH 접속](../dev/ssh-access.md)을 따릅니다. 인증이 없는 서비스를 공개해야 하면 eta edge vhost에서 Authentik Forward Auth로 보호합니다.

## 방화벽 정책

### 공통

- `wg-admin` 인터페이스: 신뢰 (모든 포트 허용)
- WireGuard: `51820/UDP`

### 호스트별

| 호스트 | 외부 개방 포트 | wg-admin 개방 포트 |
|--------|--------------|-------------------|
| eta | 80, 443, 10022 (공개키 SSH), 2323 (Upterm relay), 50051 (Nix gRPC stream proxy) | 10022, 8081 (Gatus) |
| psi | — | 80/443 (Nixbot·캐시 upstream), 10022, 5432 (PostgreSQL), 50051 (nix-grpc-daemon) |
| rho | — | 10022, 443 (인증 nginx; Grafana public edge의 upstream), 5432 (PostgreSQL), 3100/9090 (ingest만) |
| tau | — | 10022, 443 (Nextcloud public edge의 upstream) |

## ACME 인증서

TLS 인증서는 eta에서 발급합니다. 공개 nginx vhost는 HTTP-01을 사용하고, 공개 HTTP endpoint가 없는 비공개 certificate-only 항목은 Cloudflare DNS-01을 사용합니다. DNS-01 전파 확인은 시스템 resolver 대신 `8.8.8.8:53`을 사용합니다. Nixbot(`nixbot.sjanglab.org`)도 eta 인증서를 psi의 wg-admin upstream에 동기화하며 psi에서는 별도 발급하지 않습니다. rho, tau, psi의 인증서는 `acme-sync` 수신 계정을 통해 rsync로 동기화됩니다.
