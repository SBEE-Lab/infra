# FAQ

## 접속

**Q: 웹 서비스에 접근이 안 됩니다.**

A: 웹 서비스는 모두 eta의 공개 주소로 접속합니다. `nslookup cloud.sjanglab.org`가 eta 공인 IP `141.164.53.203`을 반환하는지 확인합니다. 로그인 화면에서 막히면 Authentik 계정에 역할이 지정되었는지 관리자에게 확인합니다.

**Q: SSH 접속이 거부됩니다.**

A:

- 포트가 `10022`인지 확인합니다
- 공개키가 등록되어 있는지 확인합니다
- `allowedHosts`에 해당 호스트가 포함되어 있는지 확인합니다
- eta 외 서버는 `jump.sjanglab.org`를 경유하는 ProxyJump가 필요합니다 ([SSH 접속](../dev/ssh-access.md) 참조)

**Q: eta SSH 연결이 거부되거나 느립니다.**

A:

- `ssh -o ControlMaster=no -o ControlPath=none eta`로 multiplex 문제를 배제합니다
- `fail2ban-client status sshd`에서 인증 실패 차단 여부를 확인합니다
- eta의 `sshd`는 `MaxStartups 64:30:256`으로 동시 미인증 연결을 제한하지만, 정상적인 순차 연결 횟수는 제한하지 않습니다
- WireGuard와 독립된 장애 대응은 공인 `jump.sjanglab.org:10022`(`ssh eta`)를 사용합니다

eta는 공개키 인증만 허용합니다. 일반 `sshd` fail2ban jail은 10분 내 인증 실패 3회를 기본 5분 차단하며, 반복 차단 시간은 최대 7일까지 증가합니다.

## 서비스

**Q: Nextcloud에서 "Authentik으로 로그인" 버튼이 안 보입니다.**

A: `https://cloud.sjanglab.org` 도메인으로 접속해야 합니다. 직접 IP 접근은 지원하지 않습니다.

## 연구 환경

**Q: GPU를 다른 사람이 사용 중입니다.**

A: `nvidia-smi`로 현재 사용량을 확인합니다. GPU 자원은 공유이므로 장시간 점유 시 다른 사용자와 조율하세요.

**Q: `/workspace/` 데이터가 사라졌습니다.**

A: `/workspace/`는 백업 대상이 아닙니다. psi root filesystem의 `/project/<username>/`는 로컬 Borg에 포함되지만, 같은 호스트의 사본이므로 독립적인 사본도 유지하세요. `/home`·HDD data·별도 filesystem은 자동으로 보호되지 않습니다. 복구가 필요하면 호스트·경로·시점을 관리자에게 전달하세요. [백업 범위와 복구](../admin/backup.md)를 참조합니다.

**Q: 특정 생물정보 DB가 오래되었습니다.**

A: `sudo systemctl start db-sync-<database>.service`로 수동 동기화하거나, `sudo db-sync-all`로 전체를 동기화할 수 있습니다. `db-sync-status`로 현재 상태를 확인하세요. 자동 동기화 주기는 [생물정보 DB](../dev/bioinformatics-db.md)를 참조하세요.
