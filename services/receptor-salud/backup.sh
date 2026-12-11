#!/bin/sh
set -eu
DIR=/opt/docker/receptor-salud/data/backups
F="$DIR/health-$(date +%F).db"
RUN="setpriv --reuid=1000 --regid=1000 --clear-groups"
$RUN mkdir -p "$DIR"
$RUN sqlite3 /opt/docker/receptor-salud/data/health.db ".backup '$F'"
[ "$($RUN sqlite3 "$F" 'PRAGMA integrity_check;')" = ok ] || { echo "backup corrupto"; exit 1; }
$RUN gzip -f "$F"
find "$DIR" -name 'health-*.db.gz' -mtime +30 -delete
echo "$(date -Is) ok $F.gz"
