#!/usr/bin/env bash
# Daily backup of the workshop: PostgreSQL logical dump + config, stored with restic (encrypted, deduplicated).
# Installed to /opt/workshop-ops by Ansible and run by workshop-backup.timer.
# Result line goes to the journal:  journalctl -u workshop-backup -n 20
set -euo pipefail

# shellcheck source=/dev/null
source /etc/workshop-backup.env
export RESTIC_REPOSITORY RESTIC_PASSWORD_FILE

LAB_DIR="${LAB_DIR:-/srv/xmas-devsecops-lab}"
STAGE="$(mktemp -d /var/tmp/workshop-backup.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT
start=$(date +%s)

# 1) Consistent logical dump from inside the DB container (local socket, no password on the command line).
docker exec workshop-db pg_dump -U elf -d workshop --format=custom > "$STAGE/workshop.dump"

# 2) Config needed to rebuild the service (secrets are encrypted inside the restic repository).
cp -a "$LAB_DIR/nginx/nginx.conf" "$STAGE/"
cp -a "$LAB_DIR/terraform/secure/.secrets" "$STAGE/secrets"

# 3) Initialise the repository on first use, then back up and apply retention.
restic cat config >/dev/null 2>&1 || restic init
restic backup --tag workshop --host "$(hostname)" "$STAGE"
restic forget --tag workshop --prune \
  --keep-daily "${BACKUP_KEEP_DAILY:-7}" --keep-weekly "${BACKUP_KEEP_WEEKLY:-4}" --keep-monthly "${BACKUP_KEEP_MONTHLY:-3}"
restic check --read-data-subset=5%

echo "BACKUP_OK duration_s=$(( $(date +%s) - start )) dump_bytes=$(stat -c %s "$STAGE/workshop.dump")"
