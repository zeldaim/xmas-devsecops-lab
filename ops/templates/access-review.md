# 월간 계정·권한 검토 YYYY-MM

근거: `evidence/YYYY-Www.md`의 "계정" 섹션 · 검토자: <이름>

| 계정 | 역할(그룹) | 필요한가 | 키 지문 확인 | 마지막 로그인 | 조치 |
|---|---|---|---|---|---|
| | ops-admin / ops-viewer | 예/아니요 | ✅ | YYYY-MM-DD | 유지 / 권한 축소 / 비활성화 |

## 확인 항목
- [ ] 공용 계정이 없다 (모든 계정이 사람 한 명과 연결)
- [ ] root 원격 로그인 불가, 비밀번호 로그인 불가 (`sshd -T | grep -E 'permitrootlogin|passwordauthentication'`)
- [ ] sudo 규칙이 `ansible/site.yml`과 일치 (수동 변경 없음)
- [ ] 퇴사·역할 변경자는 `vars.yml`에서 `state: disabled`로 바꾸고 Ansible로 반영
- [ ] 감사 로그에 예상하지 못한 계정·sudoers 변경이 없다

## 이번 달 변경
-
