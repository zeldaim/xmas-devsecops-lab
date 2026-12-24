#!/usr/bin/env bash
# Monthly restore test: restore the latest snapshot into a throwaway PostgreSQL container
# (no network), compare row counts with production, and print a Markdown record.
#
#   sudo /opt/workshop-ops/restore-test.sh | tee ops/backups/restore-tests/$(date +%F).md
#
# RTO here = time from "start restore" to "data verified". RPO = age of the snapshot used.
set -euo pipefail

# shellcheck source=/dev/null
source /etc/workshop-backup.env
export RESTIC_REPOSITORY RESTIC_PASSWORD_FILE

IMAGE="${RESTORE_IMAGE:-postgres:17.2-alpine}"
WORK="$(mktemp -d /var/tmp/workshop-restore.XXXXXX)"
NAME="restore-test-$$"
cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; rm -rf "$WORK"; }
trap cleanup EXIT

t0=$(date +%s)
snap_json=$(restic snapshots --tag workshop --latest 1 --json)
snap_id=$(jq -r '.[0].short_id' <<<"$snap_json")
snap_time=$(jq -r '.[0].time' <<<"$snap_json")
restic restore "$snap_id" --target "$WORK" >/dev/null
dump=$(find "$WORK" -name workshop.dump -print -quit)

# Throwaway DB: no network, random password, removed on exit.
docker run -d --name "$NAME" --network none -e POSTGRES_PASSWORD="$(openssl rand -hex 16)" "$IMAGE" >/dev/null
for _ in $(seq 1 30); do docker exec "$NAME" pg_isready -U postgres >/dev/null 2>&1 && break; sleep 1; done
docker exec "$NAME" createdb -U postgres workshop
docker cp "$dump" "$NAME:/tmp/workshop.dump"
docker exec "$NAME" pg_restore -U postgres -d workshop --no-owner /tmp/workshop.dump

restored=$(docker exec "$NAME" psql -U postgres -d workshop -tAc "SELECT count(*) FROM wishes")
current=$(docker exec workshop-db psql -U elf -d workshop -tAc "SELECT count(*) FROM wishes")
t1=$(date +%s)
rpo_min=$(( ( t0 - $(date -d "$snap_time" +%s) ) / 60 ))
result=$([ "$restored" -le "$current" ] && [ "$restored" -gt 0 ] && echo PASS || echo FAIL)

cat <<EOF
# 복구 시험 $(date +%F)

| 항목 | 값 |
|---|---|
| 결과 | **$result** |
| 사용한 스냅샷 | \`$snap_id\` ($snap_time) |
| RPO (스냅샷 나이) | ${rpo_min}분 |
| RTO (복구 시작 → 검증 완료) | $(( t1 - t0 ))초 |
| 복구된 wishes 행 수 | $restored |
| 현재 운영 DB 행 수 | $current |
| 복구 대상 | 네트워크 없는 임시 컨테이너 ($IMAGE) |

## 관찰한 점
- (직접 작성: 막힌 곳, 문서와 다르게 해야 했던 것, 다음에 바꿀 것)
EOF
[ "$result" = PASS ]
