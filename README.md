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

All three servers share `./.data/frontend/plugins`. Set `MARKETPLACE_URL` in `.env` to install plugins and themes from the staff panel (Marketplace), then restart the servers: `docker compose restart server lazer frontend`.

The anticheat is an optional plugin. With `LAZER_CLIENT_MODE=strict`, `lazer.jar` refuses every login until it is installed.

## Submodules

Initialize submodules with `git submodule update --init --recursive`. When pushing changes across repos, always push `bancho.jar`, `lazer.jar`, and `koneko-web` before pushing updated submodule SHAs in `bjar-docker`.
