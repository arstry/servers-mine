# Server Mine

A web interface to coordinate two Minecraft servers, each in its own
container:

- **Paper**: plugins. Each dimension is its own world with its own difficulty.
- **Fabric**: mods. Vanilla rules: one difficulty for the whole server.

The **backend** drives the servers through Docker and edits their files. The
**frontend** only talks to the backend. Neither keeps state: it lives in
Docker volumes and in the containers.

## Quick Start

```bash
docker compose up -d --build          # interface on http://localhost:4200
```

The Minecraft servers are not part of this compose: start them from the
interface or the API through the frontend, e.g.
`curl -X POST localhost:4200/api/servers/paper/start`. The backend has no host
port: only the frontend's nginx reaches it.
The first start builds the server's image.

## Layout

`backend/` and `frontend/` are independent git repositories, ignored by this
one.

```
├── docker-compose.yml        # backend + frontend, Docker socket and volumes
├── backend/                  # Spring Boot (Java 25), pipes and filters
│   ├── src/main/java/com/minecraft/backend/
│   │   ├── pipeline/         # Filter and Pipeline
│   │   ├── shared/           # Used by several flows: resolve, config, compose,
│   │   │                     # status, settings, Docker console, errors
│   │   ├── status/           # One folder per flow: its *Flow at the root
│   │   ├── lifecycle/        # (endpoint and pipeline), filters/ and messages/
│   │   ├── logs/
│   │   ├── config/
│   │   ├── properties/
│   │   ├── difficulty/
│   │   ├── addons/
│   │   ├── metrics/
│   │   ├── players/
│   │   └── seed/             # Runs on startup: fills empty volumes
│   └── minecraft/            # The servers, copied into the backend image
│       ├── shared/           # Lua scripts used by both servers
│       ├── paper/
│       │   ├── config.json   # { "build": {...}, "env": {...} }
│       │   ├── docker-compose.yml
│       │   ├── Dockerfile
│       │   ├── scripts/      # entrypoint.lua, download-paper.lua
│       │   ├── plugins/      # Plugin jars baked into the image (ignored by git)
│       │   └── args/         # Seeds for the data volume
│       └── fabric/           # Same layout; mods/ instead of plugins/
└── frontend/                 # Angular, served by nginx
```

## How It Works

- **Containers:** each server runs in its own container, from its own
  `docker-compose.yml`. The backend runs `docker compose` through the Docker
  socket, with the server's `config.json` in the environment: every value of
  the compose file and every build arg of the Dockerfile comes from there.
- **Volumes:** `minecraft-config` holds one `<server>.json` per server.
  `minecraft-paper-data` and `minecraft-fabric-data` hold each server's data,
  mounted by the backend and by that server. On startup the backend fills
  empty volumes from the seeds in its image (`config.json`, `args/`); what a
  volume already has is never replaced, so later changes to the seeds only
  reach new volumes. `minecraft-paper-backup` and `minecraft-fabric-backup`
  keep each server's world backups (`world-<UTC date>_<time>.zip`), mounted by
  the backend only.
- **Pipes and filters:** each flow is a `*Flow` class: the endpoint and the
  pipeline it builds once from stateless filters. The endpoint only turns HTTP
  into a pipeline run.
- **Servers:** on start, `shared/link-data.lua` links the persistent files into
  the data volume and `shared/build-properties.lua` merges
  `server.properties` < `world.properties` into the file the server reads.
  The entrypoint then starts Java in place of itself, so `docker stop` saves
  the world.

## API

Under `/api/servers`, with `{name}` being `paper` or `fabric`:

| Method      | Path                                      | Does                                               |
|-------------|-------------------------------------------|----------------------------------------------------|
| GET         | `/`, `/{name}`                            | Container state                                    |
| POST        | `/{name}/start\|stop\|restart\|rebuild`   | Lifecycle; `rebuild` builds the image from `build` |
| GET         | `/{name}/logs?tail=200`                   | Last log lines                                     |
| GET, PATCH  | `/{name}/config`                          | `build` and `env`; only existing keys change       |
| GET, PATCH  | `/{name}/properties/server\|world`        | Properties; applied on the next start              |
| PUT         | `/{name}/difficulty`                      | `{"difficulty": "hard"}`: saved and, if running, typed in the console |
| GET         | `/{name}/addons`                          | Plugins (Paper) or mods (Fabric) in the data volume |
| POST        | `/{name}/addons`                          | Multipart `file`: a new jar; 409 if the name exists |
| PUT         | `/{name}/addons/{file}`                   | Multipart `file`: replaces `{file}`, under the new file's name |
| DELETE      | `/{name}/addons/{file}`                   | Removes the file. Addon changes apply on the next start |
| GET         | `/{name}/metrics`                         | CPU, memory, threads, network and disk, from Docker's container stats |
| GET         | `/{name}/players`                         | Everyone the server's files know: joined, ops, whitelist, bans |
| GET         | `/{name}/players/online`                  | Who is in now, asked over RCON inside the `minecraft` network |
| GET         | `/{name}/players/{uuid}/stats`            | All of one player's statistics |
| GET, POST   | `/{name}/backups`                         | World backups, newest first; POST zips the world (flushed over RCON if running) |
| GET         | `/{name}/backups/{file}`                  | Downloads one backup |
| POST        | `/{name}/backups/{file}/restore`          | Replaces the world with it; 409 while the server runs |

And `GET /api/host/metrics`: the whole machine's CPU, memory, threads, network
and disk, read from the host's `/proc` (mounted read-only at `/host/proc`).

Changes to `build` apply on the next `rebuild`, changes to `env` on the next
`start`. Errors come back as problem details (`detail` holds the reason).

## Configuration

Each `config.json` has two sections:

- `build`: the Dockerfile's build args (images, Java, Paper or Minecraft
  version, Fabric loader, paths, user).
- `env`: the container's settings: `PUID`/`PGID` (owner of the data files),
  `HOST_PORT` (Paper 25565, Fabric 25567), `PERSIST` (files kept in the
  volume), `JVM_OPTS`, `START_CMD`, `SERVER_JAR`, `STOP_GRACE_PERIOD`.

The backend's own settings (paths, Docker socket, command timeout, the
difficulty commands of each server) are in
`backend/src/main/resources/application.properties`.

To add plugins or mods, put the jars in `backend/minecraft/paper/plugins/` or
`backend/minecraft/fabric/mods/`, rebuild the backend
(`docker compose up -d --build backend`) and then rebuild the server.

## Development

```bash
cd backend && ./mvnw test             # filters, pipelines and API, Docker faked
```
