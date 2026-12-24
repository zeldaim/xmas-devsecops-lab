# ops/ — 이 랩을 Linux 서버에서 실제로 운영한 기록

`terraform/secure` 버전의 위시리스트 서비스를 Ubuntu 서버 한 대에 올리고, **몇 주 동안 실제로 운영하면서** 아래 여섯 가지 기록을 남기는 파트다. 템플릿과 자동화는 준비돼 있고, **기록은 운영하면서 직접 채운다.**

| 운영 역량 | 자동화 | 기록이 쌓이는 곳 |
|---|---|---|
| 장기 운영 기록 | `collect-evidence.sh` (주간) | `journal/` 주간 보고서, `evidence/` |
| 로그 수집·장애 복구 | journald 영구 저장, Docker 로그 순환, auditd | `incidents/`, `drills/DRILLS.md`의 훈련 6개 |
| 계정·권한 관리 | Ansible: 개인 계정, 역할 그룹, SSH 키 전용, sudo 최소 권한, 퇴사자 잠금 | `access/` 월간 검토 |
| 백업·복구 시험 | `backup.sh` + systemd 타이머(매일 02:30), restic 암호화·보관 정책 | `backups/restore-tests/` (`restore-test.sh` 출력) |
| 패치·취약점 조치 | unattended-upgrades, Lynis, Trivy 이미지 스캔 | `patching/` |
| 가용성·장애 대응 | `health-check.sh` (1분마다), 가용성 % 자동 계산 | `journal/`, `incidents/` |

## 시작하기

**준비:** Ubuntu 24.04 서버 1대(VM 또는 클라우드), 제어용 PC에 Ansible, 서버에 백업용 두 번째 디스크(또는 S3 버킷).

```bash
# 제어용 PC에서
cp ops/ansible/inventory.example.ini ops/ansible/inventory.ini     # 호스트 주소 입력 (gitignore됨)
vi ops/ansible/vars.yml                                            # 내 공개 키 넣기
ansible-galaxy collection install -r ops/ansible/requirements.yml
ansible-playbook -i ops/ansible/inventory.ini ops/ansible/site.yml --check --diff   # 먼저 미리보기
ansible-playbook -i ops/ansible/inventory.ini ops/ansible/site.yml

# 서버에서
sudo git clone https://github.com/zeldaim/xmas-devsecops-lab /srv/xmas-devsecops-lab
sudo install -m 600 /dev/null /etc/workshop-restic.pass && sudo sh -c 'openssl rand -base64 32 > /etc/workshop-restic.pass'
cd /srv/xmas-devsecops-lab/terraform/secure
sudo terraform init
sudo terraform apply -var docker_host=unix:///var/run/docker.sock

sudo systemctl start workshop-backup.service && journalctl -u workshop-backup -n 5   # BACKUP_OK 확인
sudo /opt/workshop-ops/collect-evidence.sh > ../../ops/evidence/$(date +%G-W%V).md
```

> ⚠️ **SSH 잠김 주의:** 플레이북은 비밀번호 로그인과 root 로그인을 끄고 `ops-admin`·`ops-viewer` 그룹만 SSH를 허용한다. 첫 실행 전에 `vars.yml`에 **접속하는 사용자를 `ops-admin`으로** 넣었는지 확인한다(플레이북이 이것부터 검사한다). 클라우드 VM이면 콘솔 접속 방법을 먼저 확인해 둔다.

> ⚠️ **restic 비밀번호 파일은 서버 밖에도 따로 보관한다.** 서버를 통째로 잃으면(훈련 6) 이 비밀번호 없이는 백업을 열 수 없다.

## 운영 루틴

| 주기 | 할 일 | 결과물 |
|---|---|---|
| 자동 · 1분 | 가용성 점검 | `/var/log/workshop-availability.log` |
| 자동 · 매일 | 백업 + 보관 정책 + 무결성 일부 검사 | `journalctl -u workshop-backup` |
| 자동 · 매일 | 보안 패치 (재부팅은 수동) | unattended-upgrades 로그 |
| 매주 | 증거 수집 → 주간 보고서 | `evidence/`, `journal/` |
| 매주~격주 | 장애 훈련 1개 | `incidents/` |
| 매월 | 복구 시험, 권한 검토, Lynis, 계획된 재부팅 | `backups/restore-tests/`, `access/`, `patching/` |

## 알아 두면 좋은 함정 (면접 단골)

- **Docker 공개 포트는 ufw를 우회한다.** Docker가 iptables에 자기 규칙을 ufw보다 앞에 넣기 때문이다. 그래서 이 랩은 프록시를 `127.0.0.1`에만 공개하고, 외부 감시가 필요하면 SSH 터널이나 VPN(예: Tailscale) 주소로 묶는다.
- **백업은 복구해 봐야 백업이다.** `restore-test.sh`는 네트워크 없는 임시 컨테이너에 복구해서 행 수까지 비교하고 RTO·RPO를 적는다.
- **계정은 지우지 않고 잠근다.** 지우면 감사 로그의 소유자가 사라진다. `state: disabled` → 잠금, 만료, nologin.
- **자동 패치와 자동 재부팅은 따로.** 보안 패치는 자동으로 받되, 재부팅은 계획해서 기록한다(`/var/run/reboot-required` 확인).

## 공개하기 전에

`evidence/`와 보고서에는 사용자 이름, 패키지 목록, 로그 일부가 들어간다. 공인 IP는 기본으로 가려지지만(`collect-evidence.sh`), 저장소를 공개로 바꾸기 전에 한 번 더 읽어 본다.
