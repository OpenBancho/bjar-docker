# bjar-docker

Docker Compose deployment and nginx reverse proxy for the OpenBancho stack:

- `bancho.jar` — osu!(stable) server, IRC, REST API (`/api/v1/*`)
- `lazer.jar` — osu!(lazer) API v2 & SignalR hubs (shares MySQL, Redis, and `./.data/server/data/replays`)
- `koneko-web` — web frontend

## Quick Start

1. Copy `.env.example` to `.env` and fill in secrets (`LAZER_*`, database, API keys).
2. Validate compose config: `docker compose config --quiet`
3. Start the stack: `docker compose up -d --build`

## nginx

`nginx/bancho.conf` is an example for a host with nginx: the website, the API, the game servers and the pictures, on the ports of
`.env.example`. The comment at its top says how to put your domain in.

## Plugins

All three servers share `./.data/frontend/plugins`. Install plugins and themes from the staff panel (Marketplace), then restart the servers: `docker compose restart server lazer frontend`.

The anticheat is an optional plugin. With `LAZER_CLIENT_MODE=strict`, `lazer.jar` refuses every login until it is installed.

## Backups

Set up in the staff panel under **System > Backups** (developers only): when, how many, what is part of it, and another place for them.

- `backup` dumps the database to `./.data/backups`, once a day until that is changed.
- `backup-files` then saves that dump with the replays, pictures, submitted beatmaps, plugin data and `.env`, with [restic](https://restic.net), to `./.data/backups/files`.
- **Another place** is off at first, and everything is lost with the disk until it is on. S3 storage (Cloudflare R2, Backblaze B2, ...), a server with SFTP or a restic REST server can be used. The backups are encrypted before they leave, so keep the password somewhere else: without it nobody can open them. The website hands it over and cannot read it back.
- Whoever can use that page can send all data of the server somewhere. Keep two-factor authentication on for the staff (`STAFF_2FA_REQUIRED`).
- Prove that they work: `./restore-test.sh` restores the newest one from the other place, or from this disk without one or with `here`, into a throwaway database and folder. Do it once in a while.
- Make both now without the panel: `docker compose exec backup bash /backup.sh once`, then `docker compose exec backup-files sh /backup-files.sh once`

To restore:

- Files: `docker compose exec backup-files sh /backup-files.sh restore /backups/restored`, with `here` at the end for the one on this disk.
- A dump: `gunzip < .data/backups/<file>.sql.gz | docker compose exec -T mysql sh -c 'mysql -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" "$MYSQL_DATABASE"'`
- On a new machine, with the password of the backups and the key of the storage:

```bash
docker run --rm -it -v "$PWD/restored:/restored" -e RESTIC_PASSWORD='...' -e AWS_ACCESS_KEY_ID='...' -e AWS_SECRET_ACCESS_KEY='...' \
  restic/restic:0.18.0 -r s3:https://<address>/<bucket>/<folder> restore latest --target /restored
```

  `restored/files/env` is the `.env`, `server` and `frontend` go to `.data/`, and the dump is in `restored/backups`.

The dumps hold password hashes and email addresses: keep them private.

## When something fails

`watch` asks every server once a minute whether it, its database and Redis answer (`/health`), and whether the backups are recent and the disk has room. It writes to the Discord webhook in `ALERT_WEBHOOK` when something fails three times in a row, and when it works again. It cannot tell you that the whole machine is down: let a service outside look at `https://api.<your domain>/health`.

## Limits

Each container has a memory limit, `*_MEMORY` in `.env`. If you raise `SERVER_JAVA_XMX` or `LAZER_JAVA_XMX`, raise the limit with it. Docker keeps up to 50 MB of logs per container.

The three servers run as the user `app` (10001). They take over `./.data/server`, `./.data/lazer` and `./.data/frontend` when they start, so files you copy there need no preparation.

## Submodules

Initialize submodules with `git submodule update --init --recursive`. When pushing changes across repos, always push `bancho.jar`, `lazer.jar`, and `koneko-web` before pushing updated submodule SHAs in `bjar-docker`.
