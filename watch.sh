#!/bin/sh
# Looks after the servers and the backups once a minute. Tells ALERT_WEBHOOK what fails three times in a row, and when it works again.
set -u
mkdir -p /tmp/failed

tell() {
	echo "$1"
	[ -z "$ALERT_WEBHOOK" ] || curl -s -m 10 -o /dev/null -H 'Content-Type: application/json' -d "{\"content\": \"$NAME: $1\"}" "$ALERT_WEBHOOK" \
		|| echo "The webhook did not answer" >&2
}

# check <name> <what is wrong> <command ...>
check() {
	name=$1; problem=$2; shift 2
	times=$(cat "/tmp/failed/$name" 2>/dev/null || echo 0)
	if "$@" >/dev/null 2>&1; then
		[ "$times" -lt 3 ] || tell "$name works again"
		rm -f "/tmp/failed/$name"
	else
		times=$((times + 1))
		echo "$times" > "/tmp/failed/$name"
		[ "$times" -ne 3 ] || tell "$name: $problem"
	fi
}

works() { curl -sf -m 5 "http://$1/health"; }
fresh() { find /backups -maxdepth 1 -name "$1" -mmin -1600 | grep -q .; }
space() { [ "$(df -P /backups | awk 'NR == 2 { print $5 + 0 }')" -lt 90 ]; }

while true; do
	for one in $CHECKS; do check "${one%%:*}" "does not answer, or its database or Redis is gone" works "$one"; done
	check backup "there is no database backup from the last day" fresh '*.sql.gz'
	check backup-files "the files were not backed up in the last day" fresh files.done
	check disk "more than 90 % of the disk is used" space
	sleep "${EVERY:-60}"
done
