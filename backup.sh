#!/bin/bash
# Dumps the database once a day into /backups and keeps the newest BACKUP_KEEP dumps. "backup.sh once" makes one now.
set -uo pipefail
shopt -s nullglob

dir=${BACKUP_DIR:-/backups}
keep=${BACKUP_KEEP:-14}

# The dumps hold password hashes and addresses.
umask 077

dump() {
	local file="$dir/$DB_NAME-$(date -u +%Y%m%d-%H%M%S).sql.gz"

	# Written under another name first, so a half-finished dump never looks like a backup.
	# Without set-gtid-purged=OFF the dump needs the RELOAD right, which the database user does not have.
	if ! MYSQL_PWD=$DB_PASS mysqldump -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" \
			--single-transaction --quick --no-tablespaces --set-gtid-purged=OFF "$DB_NAME" | gzip > "$file.part"; then
		rm -f "$file.part"
		echo "Backup failed; the older ones are kept" >&2
		return 1
	fi

	mv "$file.part" "$file"
	echo "Saved $file"

	local all=("$dir/$DB_NAME"-*.sql.gz)
	local i
	for ((i = 0; i < ${#all[@]} - keep; i++)); do
		rm -f "${all[i]}"
	done
}

if [ "${1:-}" = once ]; then
	dump
	exit
fi

while true; do
	# after a failure, try again in an hour
	if dump; then sleep 86400; else sleep 3600; fi
done
