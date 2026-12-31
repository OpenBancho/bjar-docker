# bjar-docker — Agent Guide

Docker Compose deployment and nginx reverse-proxy config for the full 3-server OpenBancho stack (`bancho.jar`, `lazer.jar`, `koneko-web`) plus MySQL, Redis, and phpMyAdmin.

## Validation
```powershell
docker compose config --quiet
```

## Submodules
- `bancho.jar` — `https://github.com/OpenBancho/bancho.jar`
- `lazer.jar` — `https://github.com/OpenBancho/lazer.jar`
- `koneko-web` — `https://github.com/OpenBancho/koneko-web`

**Push order invariant:** always push changes in `bancho.jar`, `lazer.jar`, and `koneko-web` *before* pushing updated submodule SHAs in `bjar-docker`.

## Shared code
`shared/` is a small library (pp systems, plugin folder, numbered database changes) that all three servers carry as `libs/openbancho-shared-*.jar`. After changing it run `shared/build.sh`, which tests it and copies the jar into all three; `shared/build.sh check` says whether they still match.

A change to the database gets the next number in `DatabaseManager` of the server that owns the table, and is added to `bancho.jar/sql/base.sql`. Never edit a number that was already live.

## Key Configuration Files
- `docker-compose.yml` — full stack (`mysql` healthcheck uses `127.0.0.1:3306`, `lazer` shares `./.data/server/data/replays` with `bancho.jar`).
- `.env.example` — template including `LAZER_*` variables.
- `backup.sh` — daily `mysqldump` to `./.data/backups`, run by the `backup` service; `once` makes one now.
- `nginx/bancho.conf` — vhosts including `lazer.*` WebSocket/SignalR upgrade headers. Every `location` with a `proxy_pass` must set `X-Real-IP`: the servers trust it for their login limits, and nginx passes on a forged one otherwise.
