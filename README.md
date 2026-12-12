# Server Mine

Minecraft servers in Docker, sharing one image definition:

- **`minecraft`**: Forge modpack. The pack's server `.zip` is baked into the
  image. Data in `minecraft/args/`.
- **`paper`**: Paper server for plugins. The jar is downloaded from PaperMC at
  build time and the plugin jars in `minecraft/paper/plugins/` are baked in. Data in
  `minecraft/paper/args/`.

Only configs, worlds and plugin data live on the host, in each service's
`args/`.

## Quick Start

```bash
# Versions, ports and user ids: minecraft/paper/config.json and minecraft/fabric/config.json
```

Modpack (Forge):

```bash
cp ~/Downloads/pack.zip minecraft/    # exactly one server pack .zip
docker compose up -d --build minecraft
docker attach minecraft               # server console (detach: Ctrl-p Ctrl-q)
```

The `.zip` must be a ready-to-run server pack (with Forge's `run.sh` or a server
jar), not a Forge installer.

Paper (plugins):

```bash
cp SomePlugin.jar minecraft/paper/plugins/      # plugin jars (ignored by git)
docker compose up -d --build paper    # rebuild whenever minecraft/paper/plugins changes
docker attach paper
```

Both can run together: `paper` listens on `PAPER_PORT` (default 25566).

## Configuration

`minecraft/paper/config.json` and `minecraft/fabric/config.json` (`build` and `env`):

| Variable             | Default   | Description                                          |
|----------------------|-----------|------------------------------------------------------|
| `JAVA_VERSION`       | `17`      | Modpack image Java (`eclipse-temurin` tag)           |
| `MC_PORT`            | `25565`   | Modpack host port                                    |
| `PAPER_VERSION`      | `1.21.11` | Minecraft version of the Paper server                |
| `PAPER_BUILD`        | `latest`  | Paper build number, or `latest`                      |
| `PAPER_JAVA_VERSION` | `25`      | Paper image Java; must meet Paper's minimum (1.21.x: 21, 26.x: 25, checked at build) and the plugins' (EcoSTG needs 25) |
| `PAPER_PORT`         | `25566`   | Paper host port                                      |
| `PUID`/`PGID`        | `1000`    | Ids the servers run with; must own the `args/` dirs  |

Java, Paper version and build are build args: rebuild to apply them. A cached
`PAPER_BUILD=latest` does not pick up new builds; pin a build number or run
`docker compose build --no-cache paper`.

Optional entrypoint overrides, added under `environment` in
`minecraft/docker-compose.yml`:

| Variable     | Description                                                   |
|--------------|---------------------------------------------------------------|
| `START_CMD`  | Command that starts the server, e.g. `sh ./startserver.sh`    |
| `SERVER_JAR` | Jar to run when there is no `run.sh` and more than one jar    |
| `JVM_OPTS`   | Extra JVM flags for the jar (default `-Xms1G -Xmx4G` only when there is no `user_jvm_args.txt`) |
| `PERSIST`    | Files/dirs linked into `args/` (trailing `/` = dir); replaces the whole default list |

In each `args/`:

- `server.properties`: server settings (network, access, performance).
- `world.properties`: world generation and gameplay rules.
- `user_jvm_args.txt`: memory and JVM flags. `minecraft/paper/args/` ships Paper's
  recommended flags with 4G of heap.
- `minecraft/paper/args/` only: `plugins/` (each plugin's data and configs, e.g.
  `plugins/GriefPreventionData/`), `bukkit.yml`, `spigot.yml`, `config/`
  (`paper-global.yml`, `paper-world-defaults.yml`), created on the first start.

## How It Works

- **Build:** `minecraft/Dockerfile` picks the source stage with `SERVER_TYPE`:
  `modpack` unzips the pack (`scripts/extract-modpack.sh`), `paper` downloads
  the jar from the PaperMC API, checking the Java minimum and the sha256
  (`scripts/download-paper.lua`) and copies `minecraft/paper/plugins/*.jar` (the `plugins`
  build context) into `bundled-plugins/`. Either is copied into an
  `eclipse-temurin:<java>-jre` image.
- **User:** the server runs as the image's default `ubuntu` user. The container
  starts as root only so `minecraft/shared/run-as-user.lua` can change that user's ids to
  `PUID`/`PGID`.
- **Data:** `args/` is mounted at `/data`. `minecraft/shared/link-data.lua` symlinks the
  persistent files from the server dir to it. Both types link `world/`,
  `eula.txt`, `user_jvm_args.txt`, `ops.json`, `whitelist.json`,
  `banned-*.json` and `usercache.json`; Paper also links `world_nether/`,
  `world_the_end/` (Paper keeps each dimension in its own folder), `plugins/`,
  `config/` and the Bukkit `.yml` files. On first run, any of them shipped in the
  image is moved into `args/`; after that, the copy in `args/` always wins.
- **Properties:** `minecraft/shared/build-properties.lua` generates `server.properties` on
  every start from the image's copy, then `args/server.properties`, then
  `args/world.properties`, later files winning. Edit those two, not the
  generated file.
- **Start:** `START_CMD` if set, then `run.sh nogui` (Forge), then the only
  `*.jar` with `@user_jvm_args.txt` (Paper, vanilla). Paper also gets
  `--add-plugin-dir=bundled-plugins`, so the baked jars load while their data
  goes to `plugins/` in `args/`. `run.sh` is patched at
  build time to `exec java`, so `docker stop` reaches the JVM and the world is
  saved before it exits.

Config files in `args/` are tracked in git; worlds, plugin jars and data, and
caches stay local.

## Layout

```
├── docker-compose.yml            # Services minecraft and paper
├── minecraft/
│   ├── Dockerfile                # Source stages (modpack | paper) + runtime
│   ├── entrypoint.lua            # Prepares user, data and properties, then starts
│   ├── scripts/
│   │   ├── extract-modpack.sh    # Build: unzip and flatten the pack, patch run.sh
│   │   ├── download-paper.lua    # Build: fetch and verify the Paper jar
│   │   ├── run-as-user.lua       # Align ubuntu with PUID/PGID, drop root
│   │   ├── link-data.lua         # Symlink persistent files into /data
│   │   └── build-properties.lua  # Merge server.properties + world.properties
│   ├── args/                     # Modpack data: configs (tracked) + world (local)
│   └── *.zip                     # Server pack (ignored by git)
└── paper/
    ├── plugins/                  # Plugin jars baked into the image (ignored by git)
    └── args/                     # Paper data: configs (tracked) + worlds, plugin data (local)
```

## Management

```bash
docker compose ps                     # status
docker compose logs -f <service>      # follow server logs
docker compose restart <service>      # restart (e.g. after editing configs)
docker compose stop <service>         # stop (world is saved on SIGTERM)
docker compose up -d --build <service>  # rebuild after changing versions, the zip or plugins
docker attach <service>               # console; type `stop` for the safest shutdown
```
