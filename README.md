# Server Mine

A web interface to coordinate three Minecraft servers, each in its own
container:

- **Paper**: plugins. Each dimension is its own world with its own difficulty.
- **Fabric**: mods. Vanilla rules: one difficulty for the whole server.
- **Forge**: mods, for Forge modpacks (Minecraft 1.17 and later). Vanilla
  rules, like Fabric.

The **backend** drives the servers through Docker and edits their files. The
**frontend** only talks to the backend. Neither keeps state: it lives in
Docker volumes and in the containers.

## Quick Start

```bash
git clone --recurse-submodules git@github.com:arstry/servers-mine.git
cd servers-mine
docker compose up -d --build          # interface on http://localhost:4200
```

In a clone made without `--recurse-submodules`, run
`git submodule update --init` first: `backend/` and `frontend/` come from
there.

The interface only listens on the host's loopback (`127.0.0.1:4200`). From
another computer, reach it through an SSH tunnel to the host and open
http://localhost:4200 there:

```bash
ssh -N -L 4200:localhost:4200 <user>@<host>
```

Any free local port works in place of the first `4200` (e.g.
`-L 8080:localhost:4200`, then http://localhost:8080).

The first visit defines the panel's user and password; every visit after that
logs in (see [Access](#access)).

The Minecraft servers are not part of this compose: start them from the
interface or the API through the frontend, with a login's token:

```bash
TOKEN=$(curl -s -H 'Content-Type: application/json' \
  -d '{"username":"<user>","password":"<password>"}' \
  localhost:4200/api/auth/login | sed 's/.*"token":"\([^"]*\)".*/\1/')
curl -X POST -H "Authorization: Bearer $TOKEN" localhost:4200/api/servers/paper/start
```

The backend has no host port: only the frontend's nginx reaches it. Both
share the `minecraft-panel` network, and the backend listens only on its
address there (`SERVER_ADDRESS`); it also joins `minecraft` to reach the
servers over RCON, but the servers' containers cannot reach the backend.
The first start builds the server's image.

## Layout

`backend/` and `frontend/` are git submodules: their own repositories
(`serversmine_backend`, `serversmine_frontend`), pinned here to a commit. After
committing in one of them, commit its new pointer here too
(`git add backend`).

```
├── docker-compose.yml        # backend + frontend, Docker socket and volumes
├── backend/                  # Spring Boot (Java 25), pipes and filters
│   ├── src/main/java/com/minecraft/backend/
│   │   ├── pipeline/         # Filter and Pipeline
│   │   ├── shared/           # Used by several flows: resolve, config, compose,
│   │   │                     # status, settings, Docker console and API, RCON,
│   │   │                     # errors
│   │   ├── status/           # One folder per flow: its *Flow at the root
│   │   ├── lifecycle/        # (endpoint and pipeline), filters/ and messages/
│   │   ├── logs/
│   │   ├── config/
│   │   ├── properties/
│   │   ├── difficulty/
│   │   ├── addons/
│   │   ├── metrics/
│   │   ├── players/
│   │   ├── backups/
│   │   ├── host/             # The whole machine's usage, not one server's
│   │   ├── auth/             # The panel's login and the guard over the API
│   │   └── seed/             # Runs on startup: fills empty volumes
│   └── minecraft/            # The servers, copied into the backend image
│       ├── shared/           # Lua scripts used by every server
│       ├── paper/
│       │   ├── config.json   # { "build": {...}, "env": {...} }
│       │   ├── docker-compose.yml
│       │   ├── Dockerfile
│       │   ├── scripts/      # entrypoint.lua, download-paper.lua
│       │   ├── plugins/      # Plugin jars baked into the image (ignored by git)
│       │   └── args/         # Seeds for the data volume
│       ├── fabric/           # Same layout; mods/ instead of plugins/
│       └── forge/            # Same layout; no baked jars, starts from the
│                             # installer's unix_args.txt
└── frontend/                 # Angular 22, served by nginx (proxies /api)
    └── src/
        ├── styles/           # Nocturne design system (from Claude Design)
        └── app/
            ├── api/          # One method per endpoint, and the answers' types
            ├── state/        # Shared UI state: login, servers, metrics,
            │                 # unsaved edits, confirm dialog, toasts
            ├── shared/       # Formatting, status labels, polling
            └── components/   # One folder per component
```

## Interface

On http://localhost:4200, the login comes first (or, before any access
exists, the form that defines it). Then a sidebar lists the servers with their state (and
CPU and memory while running) and ends with **Sair**. The pages:

- **Recursos** (home): the whole machine's CPU, memory, threads, network and
  disk, every 5 s, with the last minutes of CPU and memory.
- **A server:** its state, lifecycle actions (Stop and Rebuild ask first) and
  difficulty, then one tab each for:
  - **Players:** who is online, out of the server's `max-players`; the world
    backups (make, download, restore); everyone who joined, operators,
    whitelist and bans, with each player's statistics.
  - **Logs:** the console's last lines.
  - **Configuração** and **Propriedades:** `config.json` and the
    `.properties` files; unsaved edits survive moving between tabs.
  - **Plugins** (Paper) or **Mods** (Fabric, Forge): upload `.jar` files
    (checked in the interface), replace or delete them, one by one or ticked
    together ("Selecionar tudo"). Under them, **Pastas do servidor** sends
    whole folders (`config/`, `defaultconfigs/`, `kubejs/`…) from this
    computer, or a server pack's root at once; the server must be stopped.

## How It Works

- **Containers:** each server runs in its own container, from its own
  `docker-compose.yml`. The backend runs `docker compose` through the Docker
  socket, with the server's `config.json` in the environment: every value of
  the compose file and every build arg of the Dockerfile comes from there.
- **Volumes:** `minecraft-config` holds one `<server>.json` per server.
  `minecraft-paper-data`, `minecraft-fabric-data` and `minecraft-forge-data`
  hold each server's data,
  mounted by the backend and by that server. On startup the backend fills
  empty volumes from the seeds in its image (`config.json`, `args/`); what a
  volume already has is never replaced, so later changes to the seeds only
  reach new volumes. `minecraft-<server>-backup` keeps each server's world
  backups (`world-<UTC date>_<time>.zip`), mounted by
  the backend only. `minecraft-auth` holds the panel's access
  (`auth.properties`), also the backend's only.
- **Pipes and filters:** each flow is a `*Flow` class: the endpoint and the
  pipeline it builds once from stateless filters. The endpoint only turns HTTP
  into a pipeline run.
- **Servers:** on start, `shared/link-data.lua` links the persistent files into
  the data volume and `shared/build-properties.lua` merges
  `server.properties` < `world.properties` into the file the server reads.
  The entrypoint then starts Java in place of itself, so `docker stop` saves
  the world.

## API

Everything but the login needs `Authorization: Bearer <token>`, from
`POST /api/auth/login`; without it the answer is 401.

| Method | Path               | Does                                                    |
|--------|--------------------|---------------------------------------------------------|
| GET    | `/api/auth`        | `{"defined": true\|false}`: whether the access exists   |
| POST   | `/api/auth/setup`  | `{"username", "password"}`: defines the access; 409 once defined |
| POST   | `/api/auth/login`  | The same body → `{"token"}`; 401 with `attemptsLeft`, 429 with `retryAfter` (seconds) while locked |
| POST   | `/api/auth/logout` | Ends the token's login                                  |
| POST   | `/api/auth/ticket` | `{"ticket"}`: lets one plain GET in as `?ticket=` within 30 s (the backup download link) |

Under `/api/servers`, with `{name}` being `paper`, `fabric` or `forge`:

| Method      | Path                                      | Does                                               |
|-------------|-------------------------------------------|----------------------------------------------------|
| GET         | `/`, `/{name}`                            | Container state                                    |
| POST        | `/{name}/start\|stop\|restart\|rebuild`   | Lifecycle; `rebuild` builds the image from `build` |
| GET         | `/{name}/logs?tail=200`                   | Last log lines                                     |
| GET, PATCH  | `/{name}/config`                          | `build` and `env`; only existing keys change       |
| GET, PATCH  | `/{name}/properties/server\|world`        | Properties; applied on the next start              |
| PUT         | `/{name}/difficulty`                      | `{"difficulty": "hard"}`: saved and, if running, typed in the console |
| GET         | `/{name}/addons`                          | Plugins (Paper) or mods (Fabric, Forge) in the data volume |
| POST        | `/{name}/addons`                          | Multipart `file`: a new jar; 409 if the name exists |
| PUT         | `/{name}/addons/{file}`                   | Multipart `file`: replaces `{file}`, under the new file's name |
| DELETE      | `/{name}/addons/{file}`                   | Removes the file. Addon changes apply on the next start |
| GET         | `/{name}/folders`                         | Folders the panel may send whole, with their file count and size |
| POST        | `/{name}/folders/{folder}`                | Multipart `file` + `path` pairs, merged into the folder; 409 while the server runs |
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

## Access

A single user, kept in the `minecraft-auth` volume as
`/volumes/auth/auth.properties` (owner-only), created on the backend's first
start:

```properties
username=
password=
max-attempts=5
lock-time=15m
```

- While `password` is empty, the panel asks to define the user and the
  password (8 characters or more). Only the password's value is written, and
  only as its bcrypt hash: it cannot be read back.
- The interface never changes them. To change them, empty `password` in the
  file and define them again from the panel, through the same step:

  ```bash
  docker exec backend sed -i 's/^password=.*/password=/' /volumes/auth/auth.properties
  ```

- `max-attempts` wrong logins in a row, from anywhere, lock the login for
  `lock-time` (`30s`, `15m`, `1h`). Both are read on every login: no restart.
- A login never expires: it lasts while the page that made it stays open,
  until **Sair** or a restart of the backend (logins live in its memory). The
  panel keeps its token in memory only: a reload or a new tab is a new
  connection and logs in again.

## Configuration

Each `config.json` has two sections:

- `build`: the Dockerfile's build args (images, Java, Paper or Minecraft
  version, Fabric loader, Forge version, paths, user).
- `env`: the container's settings: `PUID`/`PGID` (owner of the data files),
  `HOST_PORT` (Paper 25565, Fabric 25567, Forge 25568), `PERSIST` (files
  kept in the volume), `JVM_OPTS`, `START_CMD`, `SERVER_JAR` (Paper, Fabric)
  or `SERVER_ARGS_FILE` (Forge), `STOP_GRACE_PERIOD`.

The backend's own settings (paths, Docker socket, command timeout, the
difficulty commands and addons folder of each server, the backup folder, the
host's `/proc` and the access file) are in
`backend/src/main/resources/application.properties`.

To add plugins or mods, upload them in the server's Plugins or Mods tab; they
load on the next start. To bake them into the image instead, put the jars in
`backend/minecraft/paper/plugins/` or `backend/minecraft/fabric/mods/`, rebuild
the backend (`docker compose up -d --build backend`) and then rebuild the
server.

To run a Forge modpack (e.g. a CurseForge server pack), set `MC_VERSION`,
`FORGE_VERSION` and `JAVA_VERSION` under `build` to the pack's (its
`variables.txt` or `manifest.json` names them), rebuild, stop the server and
use **Enviar server pack…** in the Mods tab on the pack's root folder: it sends
`mods/`, `config/`, `defaultconfigs/` and `kubejs/`. The folders each server
accepts are `minecraft.servers.<name>.folders` in `application.properties`.
From a shell, the same copy is:

```bash
docker run --rm -v minecraft-forge-data:/data -v "$PWD/<server pack>":/pack:ro alpine \
  sh -c 'cp -r /pack/mods /pack/config /pack/defaultconfigs /pack/kubejs /data/ && chown -R 1000:1000 /data'
```

Use the `PUID`/`PGID` from `env` in `chown`. Copy only the folders the pack
has. Memory is in the volume's `user_jvm_args.txt` (6 GB for Forge).

## Development

```bash
cd backend && ./mvnw test             # filters, pipelines and API, Docker faked
cd frontend && npx ng test --watch=false   # formatting, state and components
```
