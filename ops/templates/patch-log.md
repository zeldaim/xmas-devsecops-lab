# 패치·취약점 조치 기록

| 날짜 | 대상 | 내용 (패키지 / CVE / Lynis 항목) | 위험도 | 조치 | 재부팅 | 확인 방법 |
|---|---|---|---|---|---|---|
| | OS | 예: openssl 보안 업데이트 | 높음 | unattended-upgrades 자동 적용 | 아니요 | `apt list --upgradable` 비어 있음 |
| | 이미지 | 예: `santa-workshop-api:secure` CRITICAL 1건 | 높음 | 베이스 이미지 갱신 후 재배포 | - | `trivy image` 0건 |
| | 설정 | 예: Lynis SSH-7408 | 중간 | sshd 설정 변경 | - | Lynis 재점검 |

## Lynis 점수 변화
| 날짜 | Hardening index | 경고 | 제안 | 메모 |
|---|---|---|---|---|
| | | | | 1차 (조치 전) |
| | | | | 2차 (조치 후) |

`sudo lynis audit system --quick` 실행 후 `/var/log/lynis-report.dat`의 `hardening_index`를 적는다.
