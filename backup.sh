#!/bin/bash
# Dumps the database into /backups and keeps the newest ones. When and how many comes from /backups/schedule, which backup-files.sh
# writes from the staff panel (System > Backups); without it once a day, and BACKUP_KEEP of them. "backup.sh once" makes one now.
set -uo pipefail
shopt -s nullglob

dir=${BACKUP_DIR:-/backups}

# The dumps hold password hashes and addresses.
umask 077

# setting <name> <what to take when there is none>
setting() {
	local value
	value=$(sed -n "s/^$1=\([0-9]\{1,4\}\)$/\1/p" "$dir/schedule" 2>/dev/null | head -1)
	echo "${value:-$2}"
}

dump() {
	local file="$dir/$DB_NAME-$(date -u +%Y%m%d-%H%M%S).sql.gz" keep
	keep=$(setting keep "${BACKUP_KEEP:-14}")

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
	for ((i = 0; keep > 0 && i < ${#all[@]} - keep; i++)); do
		rm -f "${all[i]}"
	done
}

# Whether the newest dump is older than the last time one was planned.
due() {
	local all=("$dir/$DB_NAME"-*.sql.gz)
	((${#all[@]})) || return 0
	local step=$(($(setting every 24) * 3600)) first=$(($(setting at 4) * 3600)) now
	now=$(date +%s)
	(($(stat -c %Y "${all[-1]}") < (now - first) / step * step + first))
}

if [ "${1:-}" = once ]; then
	dump
	exit
fi

trap 'exit 0' TERM INT
retry=0
rm -f "$dir/dump.running"
while true; do
	# Asked for in the panel, or planned. After a failure, try again in an hour.
	if [ -e "$dir/dump.wanted" ] || { (($(date +%s) >= retry)) && due; }; then
		: > "$dir/dump.running"
		rm -f "$dir/dump.wanted"
		if dump; then rm -f "$dir/dump.failed"; else : > "$dir/dump.failed"; retry=$(($(date +%s) + 3600)); fi
		rm -f "$dir/dump.running"
	fi
	sleep 2
done
