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
| NixOS 모듈 | `modules/stalwart/` (`server.nix`가 서버 선언, `default.nix`가 eta의 비밀 연결) |
| VM check | `modules/stalwart/test/` |

## 설정 구조

Stalwart 1.x의 설정 파일에는 데이터 저장소만 들어갑니다. 나머지 설정은 DB 안의 registry에 있고, `stalwart-provision.service`가 `stalwart-cli apply`로 registry를 `server.nix`의 `services.stalwart.provision` 선언에 맞춥니다.

- listener, 도메인, 인증서, 외부 발송 route, tracer는 reconcile합니다. 선언에 없는 객체는 지워지므로 관리 화면에서 고친 내용은 다음 provision에서 되돌아갑니다. 바꿀 내용은 `server.nix`에 씁니다.
- 관리자 비밀번호, R2 키, Resend 키와 ACME 인증서는 systemd credential로 전달하고, registry에는 `/run/credentials/stalwart.service/` 아래 경로만 남습니다.
- 관리자 계정 `admin`은 `STALWART_RECOVERY_ADMIN`으로 만드는 fallback 관리자입니다.
- 설정 reload는 listener 소켓과 blob 저장소를 다시 열지 않습니다. 이 둘을 바꾼 뒤에는 provision이 끝나고 `systemctl restart stalwart.service`를 실행해야 적용됩니다.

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
