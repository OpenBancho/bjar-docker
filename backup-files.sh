#!/bin/sh
# Saves the files and the newest dump once a day with restic. "backup-files.sh once" does it now.
set -u
[ -n "$RESTIC_PASSWORD" ] || export RESTIC_INSECURE_NO_PASSWORD=true

case "$RESTIC_REPOSITORY" in
	/*) ;;
	*) [ -n "$RESTIC_PASSWORD" ] || { echo "BACKUP_PASSWORD is needed to store backups on another machine" >&2; exit 1; } ;;
esac

r() { restic ${RESTIC_INSECURE_NO_PASSWORD:+--insecure-no-password} --quiet "$@"; }

save() {
	r cat config >/dev/null 2>&1 || r init || return 1
	r unlock
	dump=$(ls -t /backups/*.sql.gz 2>/dev/null | head -1)
	# Everything that is left out can be downloaded or drawn again.
	r backup /files $dump --exclude /files/frontend/data/*-cache --exclude /files/server/data/render \
		--exclude /files/server/data/geolocation.mmdb --exclude '*/logs' || return 1
	r forget --group-by host --keep-daily "$BACKUP_KEEP" --keep-monthly 3 --prune || return 1
	date -u +%FT%TZ > /backups/files.done
	echo "Saved the files${dump:+ and $(basename "$dump")}"
}

if [ "${1:-}" = once ]; then
	save
	exit
fi

while true; do
	# Right after each new dump, so that both belong together. After a failure, try again in an hour.
	dump=$(ls -t /backups/*.sql.gz 2>/dev/null | head -1)
	if [ -n "$dump" ] && { [ ! -e /backups/files.done ] || [ "$dump" -nt /backups/files.done ]; }; then
		save || { echo "Saving the files failed; the older ones are kept" >&2; sleep 3600; }
	fi
	sleep 60
done
