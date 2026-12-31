#!/bin/bash
# Proves that the backups can be restored: puts the newest one into a database and a folder of its own, looks at both and removes them.
# Nothing here touches the running server. ./restore-test.sh
set -euo pipefail
cd "$(dirname "$0")"

setting() { sed -n "s/^$1=//p" .env | tail -1; }
prefix=$(setting CONTAINER_PREFIX)
name=$prefix-restore-test
work=$(mktemp -d)
trap 'docker rm -f "$name" >/dev/null 2>&1; rm -rf "$work"' EXIT

echo "Fetching the newest files from the backup ..."
docker compose run --rm --no-deps -T -v "$work:/restored" --entrypoint sh backup-files -c '
	[ -n "$RESTIC_PASSWORD" ] || export RESTIC_INSECURE_NO_PASSWORD=true
	r() { restic ${RESTIC_INSECURE_NO_PASSWORD:+--insecure-no-password} --quiet "$@"; }
	r check && r restore latest --target /restored'
dump=$(ls -t "$work"/backups/*.sql.gz | head -1)
echo "Files: $(find "$work/files" -type f | wc -l), $(du -sh "$work/files" | cut -f1). Dump: $(basename "$dump")"
[ -s "$work/files/env" ] || { echo "The settings (.env) are missing in the backup" >&2; exit 1; }

echo "Restoring the database ..."
docker run -d --name "$name" --network none --memory 2g -e MYSQL_ALLOW_EMPTY_PASSWORD=yes -e MYSQL_DATABASE=restored \
	--tmpfs /var/lib/mysql mysql:9.6 >/dev/null
# The first start answers on the socket only, so the port tells that it is over.
for _ in $(seq 60); do docker exec "$name" mysqladmin ping -h 127.0.0.1 --silent >/dev/null 2>&1 && break; sleep 1; done
gunzip < "$dump" | docker exec -i "$name" mysql restored

ask() { docker exec "$name" mysql -N restored -e "$1"; }
tables=$(ask "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'restored'")
players=$(ask "SELECT COUNT(*) FROM users"); scores=$(ask "SELECT COUNT(*) FROM scores")
echo "Database: $tables tables, $players players, $scores scores, the last one from $(ask 'SELECT COALESCE(MAX(play_time), "never") FROM scores')"
[ "$players" -gt 0 ] || { echo "The restored database has no players" >&2; exit 1; }

# Every score that can be watched should have its file.
ask "SELECT id FROM scores WHERE status = 2 AND userid > 2" | while read -r id; do
	ls "$work/files/server/data/replays/$id".* >/dev/null 2>&1 || echo "$id"
done > "$work/missing"
echo "Best scores without a replay in the backup: $(wc -l < "$work/missing")"
echo "The backup works."
