#!/usr/bin/env bash
# Availability probe, run every minute by workshop-health.timer.
# Writes one line per check to /var/log/workshop-availability.log:
#   2026-12-24T21:00:00+09:00 UP 200 0.012
# ops/scripts/collect-evidence.sh turns this log into a monthly availability percentage.
set -uo pipefail
URL="${HEALTH_URL:-http://127.0.0.1:8080/wishes}"
LOG=/var/log/workshop-availability.log
out=$(curl -s -o /dev/null -w '%{http_code} %{time_total}' --max-time 5 "$URL") || out="000 5"
code=${out%% *}
state=$([ "$code" = 200 ] && echo UP || echo DOWN)
echo "$(date --iso-8601=seconds) $state $out" >> "$LOG"
if [ "$state" = DOWN ]; then
  logger -t workshop-health -p user.err "workshop DOWN http_code=$code url=$URL"
fi
