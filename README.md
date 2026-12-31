# bjar-docker

Docker Compose deployment and nginx reverse proxy for the OpenBancho stack:

- `bancho.jar` — osu!(stable) server, IRC, REST API (`/api/v1/*`)
- `lazer.jar` — osu!(lazer) API v2 & SignalR hubs (shares MySQL, Redis, and `./.data/server/data/replays`)
- `koneko-web` — web frontend

## Quick Start

1. Copy `.env.example` to `.env` and fill in secrets (`LAZER_*`, database, API keys).
2. Validate compose config: `docker compose config --quiet`
3. Start the stack: `docker compose up -d --build`

## Plugins

All three servers share `./.data/frontend/plugins`. Install plugins and themes from the staff panel (Marketplace), then restart the servers: `docker compose restart server lazer frontend`.

The anticheat is an optional plugin. With `LAZER_CLIENT_MODE=strict`, `lazer.jar` refuses every login until it is installed.

## Backups

The `backup` service dumps the database once a day to `./.data/backups` and keeps the newest `BACKUP_KEEP` (14).

- Make one now: `docker compose exec backup bash /backup.sh once`
- Restore one: `gunzip < .data/backups/<file>.sql.gz | docker compose exec -T mysql sh -c 'mysql -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"'`

Dumps on the same disk do not survive a broken disk. Copy `./.data/backups` and `./.data/server/data` (replays, avatars, uploaded beatmaps) to another machine as well, for example nightly with `rsync`. The dumps hold password hashes and email addresses: keep them private.

## Limits

Each container has a memory limit, `*_MEMORY` in `.env`. If you raise `SERVER_JAVA_XMX` or `LAZER_JAVA_XMX`, raise the limit with it. Docker keeps up to 50 MB of logs per container.

The three servers run as the user `app` (10001). They take over `./.data/server`, `./.data/lazer` and `./.data/frontend` when they start, so files you copy there need no preparation.

## Submodules

Initialize submodules with `git submodule update --init --recursive`. When pushing changes across repos, always push `bancho.jar`, `lazer.jar`, and `koneko-web` before pushing updated submodule SHAs in `bjar-docker`.
