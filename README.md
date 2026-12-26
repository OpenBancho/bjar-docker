# bjar-docker

Docker Compose deployment and nginx reverse proxy for the OpenBancho stack:

- `bancho.jar` — osu!(stable) server, IRC, REST API (`/api/v1/*`)
- `lazer.jar` — osu!(lazer) API v2 & SignalR hubs (shares MySQL, Redis, and `./.data/server/data/replays`)
- `koneko-web` — web frontend

## Quick Start

1. Copy `.env.example` to `.env` and fill in secrets (`LAZER_*`, database, API keys).
2. Validate compose config: `docker compose config --quiet`
3. Start the stack: `docker compose up -d --build`

## Submodules

Initialize submodules with `git submodule update --init --recursive`. When pushing changes across repos, always push `bancho.jar`, `lazer.jar`, and `koneko-web` before pushing updated submodule SHAs in `bjar-docker`.
