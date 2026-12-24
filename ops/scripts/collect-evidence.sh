#!/usr/bin/env bash
# Weekly evidence snapshot for the ops journal. Prints Markdown to stdout:
#   sudo /opt/workshop-ops/collect-evidence.sh > ops/evidence/$(date +%G-W%V).md
# Review the output before committing (it contains user names, package names and log excerpts).
# Public IPv4 addresses are masked by default; set KEEP_IPS=1 to keep them.
set -uo pipefail

mask() {
  if [ "${KEEP_IPS:-0}" = 1 ]; then cat; else sed -E 's/([0-9]{1,3}\.){3}[0-9]{1,3}/x.x.x.x/g'; fi
}
section() { printf '\n## %s\n\n```\n' "$1"; }
end() { printf '```\n'; }

printf '# 운영 증거 %s (%s)\n' "$(date +%G-W%V)" "$(hostname)"

section "가동 시간·커널"
uptime; uname -r; [ -f /var/run/reboot-required ] && echo "REBOOT REQUIRED: $(cat /var/run/reboot-required.pkgs 2>/dev/null | tr '\n' ' ')"
end

section "가용성 (지난 7일, 1분 간격 점검)"
if [ -f /var/log/workshop-availability.log ]; then
  since=$(date -d '7 days ago' --iso-8601=seconds)
  awk -v s="$since" '$1 >= s { n++; if ($2 == "UP") u++ } END { if (n) printf "checks=%d up=%d availability=%.3f%%\n", n, u, 100*u/n; else print "no data" }' /var/log/workshop-availability.log
  echo "-- DOWN 구간 (최근 20건)"; grep ' DOWN ' /var/log/workshop-availability.log | tail -20
else
  echo "no availability log yet"
fi
end

section "컨테이너 상태"
docker ps --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}'
end

section "계정 (UID ≥ 1000) · 그룹 · 잠금 상태"
getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 { print $1, $3, $7 }' | while read -r u uid sh; do
  printf '%-14s uid=%-6s shell=%-18s lock=%s groups=%s\n' "$u" "$uid" "$sh" "$(passwd -S "$u" 2>/dev/null | awk '{print $2}')" "$(id -nG "$u" | tr ' ' ',')"
done
echo "-- sudo 규칙"; grep -hv '^\s*#' /etc/sudoers.d/* 2>/dev/null | sed '/^\s*$/d'
echo "-- authorized_keys 지문"
for h in /home/*; do f="$h/.ssh/authorized_keys"; [ -f "$f" ] && ssh-keygen -lf "$f" | sed "s|^|$(basename "$h"): |"; done
end

section "로그인 (지난 7일)"
echo "-- 성공"; journalctl -u ssh --since '7 days ago' --no-pager -q | grep -c 'Accepted publickey' || true
echo "-- 실패";  journalctl -u ssh --since '7 days ago' --no-pager -q | grep -cE 'Invalid user|Failed|authentication failure' || true
echo "-- fail2ban"; fail2ban-client status sshd 2>/dev/null | grep -E 'Currently banned|Total banned' | mask
end

section "패치"
echo "-- 대기 중인 업데이트"; apt list --upgradable 2>/dev/null | sed 1d
echo "-- 최근 자동 업데이트"; grep -h 'Packages that will be upgraded' /var/log/unattended-upgrades/unattended-upgrades.log 2>/dev/null | tail -5
end

section "백업 (최근 스냅샷)"
if [ -f /etc/workshop-backup.env ]; then
  # shellcheck source=/dev/null
  source /etc/workshop-backup.env; export RESTIC_REPOSITORY RESTIC_PASSWORD_FILE
  restic snapshots --tag workshop --compact 2>/dev/null | tail -8
  echo "-- 마지막 실행 결과"; journalctl -u workshop-backup -n 50 --no-pager -q | grep -E 'BACKUP_OK|error|Failed' | tail -3
fi
end

section "디스크"
df -h --output=target,size,used,avail,pcent -x tmpfs -x devtmpfs -x overlay
end

section "감사 로그 (권한·계정 변경, 지난 7일)"
for k in sudoers identity sshd; do
  ausearch -k "$k" --start week-ago -i 2>/dev/null | grep -E '^type=SYSCALL' \
    | awk '{for(i=1;i<=NF;i++) if ($i ~ /^(auid|comm|key)=/) printf "%s ", $i; print ""}'
done | sort | uniq -c | sort -rn | head -20
end
