# nginx ingress

공통 nginx 정책은 호스트 역할별 모듈이, endpoint의 경로·프로토콜·제한은 해당 서비스 모듈이 소유합니다. 새 서비스를 추가한다는 이유만으로 공개 ingress를 만들지 않습니다.

## 공개 edge

`modules/nginx/edge.nix`는 eta만 import합니다. nginx 기본값과 TLS·압축·HSTS, 공개 TCP 80·443, 인증서 동기화 SSH 키를 관리합니다.

공개 hostname은 서비스 모듈의 vhost에 `edge`를 설정해 등록합니다. `modules/nginx/vhost.nix`가 모든 호스트에서 이 옵션을 제공하고, `edge`는 `public-ip` 태그가 있는 호스트에서만 허용합니다.

```nix
# eta에서 도는 서비스
services.nginx.virtualHosts.${domain} = {
  edge = { };
  locations."/".proxyPass = "http://127.0.0.1:${toString port}";
};
```

| 설정 | 결과 |
| --- | --- |
| `edge = { }` | forceSSL과 공개 HTTP-01 인증서 |
| `edge.cert = "dns01"` | 공개 challenge endpoint 없이 Cloudflare DNS-01 인증서 |
| `edge.backend = "psi"` | `/`를 psi wg-admin 주소로 HTTPS proxy, SNI와 `proxy_ssl_name`을 hostname으로 설정, nixpkgs 권장 proxy 헤더(`Host`, `X-Forwarded-*`) 전달, 인증서를 psi로 동기화 |
| `edge.reloadServices`, `edge.group` | 인증서 갱신 후 reload할 unit과 인증서 group |

다른 호스트에서 도는 서비스는 eta가 import하는 `edge.nix`에 공개 vhost를, 서비스가 도는 호스트의 모듈에 내부 vhost를 둡니다.

```nix
# modules/buildbot/edge.nix (eta)
services.nginx.virtualHosts."nixbot.sjanglab.org".edge.backend = "psi";

# modules/buildbot/reverse-proxy.nix (psi)
services.nginx.virtualHosts."nixbot.sjanglab.org".fromEdge = true;
```

Host header, 경로 allowlist, 인증 예외, 업로드 제한, buffering·timeout은 서비스 옆에 유지합니다. 평문 HTTP나 Naru 주소로 보내는 경우처럼 `edge.backend`가 맞지 않으면 `proxyPass`를 직접 씁니다.

TLS passthrough가 필요한 서비스는 자신의 모듈에서 `services.nginx.streamConfig`와 공개 포트를 직접 선언합니다.

## 내부 endpoint

`fromEdge = true`인 vhost는 eta가 동기화한 `/var/lib/acme/<hostname>` 인증서로 forceSSL을 켜고 wg-admin 443을 엽니다. 수신 계정 `acme-sync-<첫 label>`, 인증서 변경 감지 path unit, nginx reload unit이 함께 생깁니다. `public-ip` 호스트의 wg-admin 주소에서 온 `X-Forwarded-For`만 신뢰해 접근 로그와 애플리케이션이 실제 클라이언트 주소를 봅니다. 권장 proxy 헤더가 서명을 깨는 location(s3의 `Host`)은 `recommendedProxySettings = false`로 직접 씁니다. 이 호스트들에 공개 edge 모듈을 import하지 않습니다.

## 인증서 소유권과 검증

발급 주체는 eta입니다. DNS 전파 확인 resolver는 `8.8.8.8:53`이며 시스템 resolver를 변경하는 설정이 아닙니다.

eta의 `acme-sync-<첫 label>-to-<host>` unit이 인증서 갱신 직후와 12시간마다 rsync로 인증서를 보냅니다. 예를 들어 Nixbot 인증서는 `acme-sync-nixbot-to-psi`가 psi의 `acme-sync-nixbot` 계정으로 보냅니다. 수신 호스트는 로컬 ACME 발급이나 Cloudflare 토큰을 사용하지 않습니다.

`checks.x86_64-linux.edge-pairs`는 모든 호스트 설정을 읽어 `edge.backend`와 `fromEdge`가 짝을 이루지 않으면 실패합니다. 한 vhost에 `edge`와 `fromEdge`를 함께 쓰면 평가가 실패합니다.

변경 후 발급 unit, rsync sender/receiver 권한, 대상 path watcher와 nginx reload, 실제 사용자 경로의 인증서·인증·차단 응답을 확인합니다. 인증서 파일 존재만으로 HTTPS 경로의 정상성을 판정하지 않습니다. 장애 대응은 [보안 — TLS 인증서](security.md#tls-certificates)를 따릅니다.
