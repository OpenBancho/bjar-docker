#!/bin/sh
# Saves the files and the newest dump with restic: into .data/backups/files, and to another place once the staff panel has one (System > Backups).
#   (nothing)                 the service: saves after each new dump and does what the panel asks for
#   once                      saves now
#   restore <folder> [here]   fetches the newest backup, from the other place if there is one; "here" takes the one on this disk
#
# The panel leaves one request in /control and reads /control/status.json. Passwords stay in /backups/offsite, where the website
# cannot read them, and nothing it sends is run as code.
set -u
set -o pipefail
umask 077

own=/backups/offsite; control=/control
conf=$own/settings.json; known=$own/known_hosts; err=/tmp/err
state=idle; since=$(date +%s); answer=null; retry=0
# restic alone would try for a quarter of an hour to reach a place that does not answer.
limited=

# ------------------------------------------------------------------ settings

defaults() {
	jq -n --argjson dumps "${BACKUP_KEEP:-14}" '{
		enabled: false, here: true, kind: "s3", path: "openbancho", secret: "", password: "",
		endpoint: "", bucket: "", region: "", key: "",
		host: "", port: 22, user: "",
		url: "", login: "",
		every: 24, at: 4, dumps: $dumps, daily: 14, weekly: 0, monthly: 3, limit: 0,
		replays: true, maps: true, pictures: true, website: true, env: true, extra: true }'
}

value() { jq -r --arg name "$1" '.[$name]' "$conf"; }
on() { [ "$(value "$1")" = true ]; }

prepare() {
	mkdir -p "$own"
	[ -s "$own/ssh_key" ] || ssh-keygen -q -t ed25519 -N '' -C backup -f "$own/ssh_key"
	# Settings that a newer version adds get their default.
	defaults > /tmp/defaults
	if [ -s "$conf" ]; then jq -s '.[0] * .[1]' /tmp/defaults "$conf"; else cat /tmp/defaults; fi > "$conf.tmp" && mv "$conf.tmp" "$conf"
	schedule
}

# For backup.sh, which makes the dumps.
schedule() {
	jq -r '"every=\(.every)\nat=\(.at)\nkeep=\(.dumps)"' "$conf" > /backups/schedule
}

places() {
	if ! on enabled || on here; then echo here; fi
	if on enabled; then echo there; fi
}

# ------------------------------------------------------------------ restic

# at here|there <arguments of restic>. With limited=yes it gives up after half a minute.
at() {
	where=$1; shift
	if [ "$where" = here ]; then
		restic -r /backups/files --insecure-no-password --quiet "$@"
		return
	fi
	(
		path=$(value path); secret=$(value secret); limit=$(value limit)
		RESTIC_PASSWORD=$(value password); export RESTIC_PASSWORD
		case $(value kind) in
			s3)
				AWS_ACCESS_KEY_ID=$(value key); AWS_SECRET_ACCESS_KEY=$secret; export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
				region=$(value region); [ -z "$region" ] || set -- -o "s3.region=$region" "$@"
				address=$(value endpoint); address="s3:${address%/}/$(value bucket)${path:+/$path}"
				;;
			sftp)
				set -- -o "sftp.args=-i $own/ssh_key -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$known -o ConnectTimeout=15 -o ServerAliveInterval=30" "$@"
				address="sftp://$(value user)@$(value host):$(value port)/$path"
				;;
			rest)
				RESTIC_REST_USERNAME=$(value login); RESTIC_REST_PASSWORD=$secret; export RESTIC_REST_USERNAME RESTIC_REST_PASSWORD
				address=$(value url); address="rest:${address%/}${path:+/$path}"
				;;
			*) echo "Fatal: there is no such kind of storage" >&2; exit 1 ;;
		esac
		[ "$limit" = 0 ] || set -- --limit-upload "$limit" "$@"
		${limited:+timeout "${PATIENCE:-30}"} restic -r "$address" --quiet "$@"
	)
}

# What went wrong, in one line.
reason() {
	# The first retry names the cause, the last words of restic only say that it gave up.
	line=$(sed -n 's/.*returned error, retrying after [^:]*: \(Stat: \)*//p' "$err" | head -1)
	[ -n "$line" ] || line=$(grep -m1 '^Fatal: ' "$err" || grep -v '^ *$' "$err" | tail -1)
	line=$(printf '%s' "${line#Fatal: }" | tr -d '\r' | tr -s '[:cntrl:] ' ' ' | cut -c1-300)
	echo "${line:-there was no answer in time}"
}

# Opens the backup of a place, and starts one where there is none yet.
ready() {
	limited=yes; at "$1" cat config >/dev/null 2>"$err"; code=$?
	if [ $code = 10 ]; then at "$1" init >/dev/null 2>"$err"; code=$?; fi
	limited=
	case $code in
		0) return 0 ;;
		12) echo "there is already a backup in this folder, made with another password. Enter that password or choose another folder" > "$err" ;;
	esac
	return 1
}

save() {
	place=$1
	ready "$place" || return 1
	at "$place" unlock 2>/dev/null
	# Everything that is left out here can be downloaded or drawn again. Sessions only matter to whoever steals them.
	set -- --exclude '/files/frontend/data/*-cache' --exclude /files/frontend/data/backup --exclude /files/frontend/data/sessions.json \
		--exclude /files/server/data/render --exclude /files/server/data/geolocation.mmdb --exclude '*/logs'
	on replays || set -- "$@" --exclude /files/server/data/replays
	on maps || set -- "$@" --exclude /files/server/data/maps --exclude /files/server/data/osz --exclude /files/server/data/osz2
	on pictures || set -- "$@" --exclude /files/server/data/assets --exclude /files/server/data/ss --exclude /files/frontend/data/site-pictures
	on website || set -- "$@" --exclude /files/frontend/data --exclude /files/frontend/plugins
	on env || set -- "$@" --exclude /files/env --exclude /files/server/.config --exclude /files/frontend/.config
	on extra || set -- "$@" --exclude /files/extra
	at "$place" backup /files ${dump:+"$dump"} "$@" 2>"$err" || return 1
	at "$place" forget --group-by host --keep-within 2d --keep-daily "$(value daily)" --keep-weekly "$(value weekly)" \
		--keep-monthly "$(value monthly)" --prune >/dev/null 2>"$err" || return 1
	list "$place"
}

# What a place holds, for the panel.
list() {
	at "$1" snapshots --json 2>/dev/null | jq '[.[] | { time, id: .short_id, files: .summary.total_files_processed,
		size: .summary.total_bytes_processed }] | reverse | .[:100]' > /tmp/list &&
		jq -n --slurpfile list /tmp/list --argjson size "$(at "$1" stats --mode raw-data --json 2>/dev/null | jq '.total_size // null' || echo null)" \
			'{ size: $size, snapshots: $list[0] }' > "$own/$1.json"
	return 0
}

newest() { ls -t /backups/*.sql.gz 2>/dev/null | head -1; }

save_all() {
	dump=$(newest); problem=
	for one in $(places); do
		turn "$one"
		if save "$one"; then
			note "last_$one" "$(date +%s)"
		else
			if [ "$one" = here ]; then name="on this disk"; else name="in the other place"; fi
			problem="${problem:+$problem. }The backup $name failed: $(reason)"
		fi
	done
	if [ -n "$problem" ]; then
		echo "$problem. The older ones are kept" >&2
		note error "$problem"
		return 1
	fi
	note error ""
	# The time of this file tells watch.sh that everything is saved, the name which dump is part of it.
	basename "${dump:-none}" > /backups/files.done
	echo "Saved the files${dump:+ and $(basename "$dump")} ($(places | tr '\n' ' ' | sed 's/ $//'))"
}

# Reads a part of the newest backup back and unpacks its database.
check() {
	place=$(places | tail -1)
	if ready "$place" && at "$place" check --read-data-subset=10% >/dev/null 2>"$err"; then
		saved=$(at "$place" ls latest /backups --json 2>"$err" | jq -r 'select(.type == "file") | .path' | grep '\.sql\.gz$' | tail -1)
		if [ -z "$saved" ]; then
			echo "the newest backup has no database" > "$err"
		elif at "$place" dump latest "$saved" 2>"$err" | gunzip 2>>"$err" | tail -1 | grep -q 'Dump completed'; then
			note checked "$(basename "$saved")"; note check_error ""
			return
		else
			[ -s "$err" ] || echo "the database in the newest backup is not complete" > "$err"
		fi
	fi
	note checked ""; note check_error "$(reason)"
}

# ------------------------------------------------------------------ the panel

# Keeps a result over a restart.
note() {
	[ -s "$own/notes.json" ] || echo '{}' > "$own/notes.json"
	jq --arg name "$1" --arg value "$2" --argjson now "$(date +%s)" '.[$name] = $value | .[$name + "_at"] = $now' "$own/notes.json" > "$own/notes.tmp" &&
		mv "$own/notes.tmp" "$own/notes.json"
}

turn() { state=$1; since=$(date +%s); publish; }

publish() {
	[ -d "$control" ] || return 0
	published=$(date +%s)
	every=$(value every); first=$(($(value at) * 3600)); step=$((every * 3600))
	for part in here there notes; do [ -s "$own/$part.json" ] || echo null > "$own/$part.json"; done
	# A new file under a name nobody can guess, then a rename: the website owns this folder and could have put a link here.
	out=$(mktemp "$control/.status.XXXXXX") || return 0
	jq -n --arg state "$state" --argjson since "$since" --argjson answer "$answer" --argjson retry "$retry" \
		--argjson next $(((published - first) / step * step + first + step)) \
		--arg ssh_key "$(cat "$own/ssh_key.pub")" --arg host_key "$(ssh-keygen -lf "$known" 2>/dev/null | head -1 | awk '{ print $2, $NF }')" \
		--slurpfile conf "$own/settings.json" --slurpfile notes "$own/notes.json" --slurpfile here "$own/here.json" --slurpfile there "$own/there.json" '
		{ state: $state, since: $since, answer: $answer, next: $next, retry: $retry, ssh_key: $ssh_key, host_key: $host_key,
		  settings: ($conf[0] | del(.secret, .password)), has_secret: ($conf[0].secret != ""), has_password: ($conf[0].password != ""),
		  notes: ($notes[0] // {}), here: $here[0], there: $there[0] }' > "$out" && chmod 644 "$out" && mv -f "$out" "$control/status.json" || rm -f "$out"
}

# Takes over new settings. An other place has to answer first, otherwise nothing changes.
change() {
	jq -s --slurpfile defaults /tmp/defaults '.[0] as $old | (.[1].settings // {}) as $sent
		# Only settings that exist, each of its own type.
		| ($sent | with_entries(select(.key as $name | ($defaults[0] | has($name)) and (.value | type) == ($defaults[0][$name] | type)))) as $new
		| $old * $new
		| if ($new.secret // "") == "" then .secret = $old.secret else . end
		| if ($new.password // "") == "" then .password = $old.password else . end
		| .moved = ([.kind, .endpoint, .host, .url] != [$old.kind, $old.endpoint, $old.host, $old.url])
		| .retyped = (($new.secret // "") != "")' "$conf" "$own/request.json" > "$own/new.json" 2>"$err" || return 1

	conf=$own/new.json
	# Otherwise somebody could send the saved key to a server of their own by changing the address.
	if on moved && ! on retyped; then
		jq '.secret = ""' "$conf" > "$conf.tmp" && mv "$conf.tmp" "$conf"
	fi
	if on enabled; then
		if [ "$(value kind)" = s3 ] && [ -z "$(value secret)" ]; then echo "enter the secret key, it is not kept when the address changes" > "$err"; return 1; fi
		case "$(value host)$(value user)" in *[!A-Za-z0-9._:-]* | -*) echo "the server or the user has characters that are not allowed" > "$err"; return 1 ;; esac
		case "$(value user)" in -*) echo "the user cannot start with -" > "$err"; return 1 ;; esac
		[ -n "$(value password)" ] || { echo "a password is needed" > "$err"; return 1; }

		known=$own/new_hosts; : > "$known"
		# A server that is in use already has to be the same one as before.
		if ! on moved && jq -e .enabled "$own/settings.json" >/dev/null; then cat "$own/known_hosts" > "$known" 2>/dev/null; fi
		turn connect
		ready there || return 1
		mv "$known" "$own/known_hosts"
	fi
	jq 'del(.moved, .retyped)' "$conf" > "$conf.tmp" && mv "$conf.tmp" "$own/settings.json"
	conf=$own/settings.json; known=$own/known_hosts
	if on enabled; then list there; else echo null > "$own/there.json"; fi
	schedule
}

respond() {
	# Taken away first, so that a request that fails is not tried for ever.
	if [ -L "$control/request.json" ] || ! head -c 20000 "$control/request.json" | jq -e 'select(type == "object")' > "$own/request.json" 2>/dev/null; then
		rm -rf "$control/request.json"
		return
	fi
	rm -f "$control/request.json"
	action=$(jq -r '.action // ""' "$own/request.json"); problem=
	case $action in
		save) change || problem=$(reason) ;;
		run) : > /backups/dump.wanted; rm -f /backups/dump.failed ;;
		check) ;;
		*) problem="there is no such action" ;;
	esac
	answer=$(jq --arg error "$problem" '{ id, action, error: $error }' "$own/request.json")
	conf=$own/settings.json; known=$own/known_hosts
	rm -f "$own/request.json" "$own/new.json" "$own/new_hosts" "$own/new.json.tmp"
	if [ "$action" = check ]; then turn check; check; fi
	turn idle
}

serve() {
	trap 'exit 0' TERM INT
	# The website runs as a user of its own and has to be able to leave requests here.
	if [ -d "$control" ]; then chown "$(stat -c %u:%g /files/frontend/data)" "$control"; rm -f "$control"/.status.*; fi
	for one in $(places); do [ -s "$own/$one.json" ] || { ready "$one" && list "$one"; }; done
	publish
	# Says that somebody is here, also while a long upload runs.
	(while sleep 50; do touch -c -h "$control/status.json"; done) &

	while true; do
		[ ! -e "$control/request.json" ] || respond
		now=$(date +%s)
		if [ -e /backups/dump.wanted ] || [ -e /backups/dump.running ]; then
			[ "$state" = dump ] || turn dump
			retry=0
			# Nobody took it: the container that makes the dumps is not running.
			[ -z "$(find /backups -maxdepth 1 -name dump.wanted -mmin +2)" ] || { rm -f /backups/dump.wanted; : > /backups/dump.failed; }
		else
			if [ -e /backups/dump.failed ]; then
				rm -f /backups/dump.failed; note error "The database could not be saved. The log of the container backup says why"; turn idle
			fi
			dump=$(newest)
			if [ -n "$dump" ] && [ "$now" -ge "$retry" ] && [ "$(cat /backups/files.done 2>/dev/null)" != "$(basename "$dump")" ]; then
				if save_all; then retry=0; else retry=$(($(date +%s) + 3600)); fi
				turn idle
			fi
			[ "$state" = idle ] || turn idle
		fi
		[ $((now - published)) -lt 300 ] || publish
		sleep 2
	done
}

prepare
case ${1:-} in
	'') serve ;;
	once) save_all ;;
	restore)
		place=$(places | tail -1); [ "${3:-}" != here ] || place=here
		[ -n "${2:-}" ] || { echo "restore needs a folder" >&2; exit 1; }
		at "$place" restore latest --target "$2" && echo "Restored the newest backup from $([ "$place" = here ] && echo "this disk" || echo "the other place")"
		;;
	*) echo "once, restore <folder> [here], or nothing" >&2; exit 1 ;;
esac
