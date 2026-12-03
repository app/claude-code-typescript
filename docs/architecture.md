# Architecture

Repository layout, the image, and the GitHub Actions pipeline.

## Layout

```text
.
├── AGENTS.md                         # instructions for agents working on this repository
├── CLAUDE.md                         # imports AGENTS.md for Claude Code
├── bin/claude-ts                     # launcher: thin wrapper over podman/docker
├── Containerfile                     # Alpine + Claude Code + toolchain, built-in non-root user (uid 1000)
├── .env.example                      # runtime env template (copied into the image)
├── versions.json                     # pinned toolchain versions (updated by the bot PR)
├── .github/workflows/build.yml       # build, publish, smoke test, pin updates
├── scripts/
│   ├── check-docs.sh                 # checks the consumer doc examples and the canonical headless block
│   ├── resolve-versions.sh           # resolves the current Alpine, Claude Code and Node LTS
│   └── smoke-test.sh                 # checks a published image on amd64 and arm64
├── config/
│   ├── bin/entrypoint.sh             # git identity, forge credentials, skills, cd into the project, OpenCode skill links, exec "$@"
│   ├── gitconfig                     # generic gitconfig for the non-root user
│   ├── mise/config.toml              # mise settings (musl, slow-mirror timeouts)
│   ├── sudoers.d/claude              # passwordless sudo policy (any user in the container)
│   └── claude/
│       ├── CLAUDE.md                 # → /etc/claude-code/ (the image's methodology, public, no personal data)
│       ├── docs/                     # → /opt/claude-typescript/docs (agent guides)
│       │   ├── workspace.md
│       │   ├── typescript.md
│       │   └── troubleshooting.md
│       └── skills/env-setup/SKILL.md # → /opt/claude-typescript/skills, refreshed into the volume on start
├── docs/                             # detailed documentation
└── README.md
```

## Image

`Containerfile` starts from `docker.io/library/alpine:<version>`, installs
the [toolchain](toolchain.md), the native Claude Code binary for musl (from
the npm platform package, integrity-checked) and a non-root `claude` user
(uid/gid 1000 by default, overridable with `--build-arg UID=...
--build-arg GID=...`). The documented run commands make the image's user the
caller's: Podman maps it onto the host user with
`--userns=keep-id:uid=1000,gid=1000`, Docker overrides it with
`--user "$(id -u):$(id -g)"`, so files created by the agent keep host
ownership either way. The home and mise directories are world-writable inside
the image so that any user the container runs as can write to them (the
container is a single-user trust boundary). The Alpine, Claude Code and Node
versions are build args supplied by the workflow; they are never hardcoded
and are recorded as image labels (`org.claude-code-typescript.*`).

`CLAUDE_CONFIG_DIR` is `/home/claude/.claude`, the mount point of the state
volume, so the login, history, user settings and `.claude.json` all live on
the volume. No Claude Code settings are baked; the image sets only
`CLAUDE_CONFIG_DIR`, `DISABLE_AUTOUPDATER=1` and `USE_BUILTIN_RIPGREP=0` as
environment variables (see [Configuration](configuration.md)). The image
bakes:

- `config/claude/CLAUDE.md` → `/etc/claude-code/CLAUDE.md` (the system-level
  instructions: language, plan-driven workflow, tooling, sudo policy; user
  and project rules add to it);
- `config/claude/docs/` and `config/claude/skills/` →
  `/opt/claude-typescript/` (agent guides; skills the entrypoint copies into
  the volume on every start);
- `config/gitconfig` → `/home/claude/.gitconfig` (generic identity);
- `.env.example` → `/home/claude/.env.example` (the runtime env template);
- `config/bin/entrypoint.sh` → `/usr/local/bin/entrypoint.sh`.

The default command is the interactive TUI (`claude`); headless runs pass
`claude -p ...` as the command. See [Usage](usage.md) and
[Headless mode](headless.md).

## CI pipeline

`.github/workflows/build.yml` runs on push to `main`, on a daily schedule, and
on demand (`workflow_dispatch`):

1. The job runs `scripts/check-docs.sh`, which checks the consumer doc
   examples and keeps the canonical headless block in `AGENTS.md` and
   `docs/headless.md` identical, then `scripts/resolve-versions.sh` resolves
   the newest stable Alpine tag on Docker Hub, the `latest` Claude Code
   release on npm and the newest Node LTS that
   `unofficial-builds.nodejs.org` has a `linux-arm64-musl` build for (see
   [Updating](updating.md)).
2. Buildx builds `linux/amd64` and `linux/arm64` — the arm64 half emulated
   with QEMU on the amd64 runner — and pushes a single multi-arch image to
   GHCR with the tags `latest`, `cc-<claude-code>-node<node>` and
   `<YYYYMMDD>`. The layer cache lives in a separate
   `claude-code-typescript-buildcache` GHCR repository.
3. `scripts/smoke-test.sh` asserts that the image default stays the TUI,
   checks `claude --version` and `node --version` against the resolved
   versions, runs the TypeScript tooling and verifies the baked
   methodology, the skill installation and the linking of a project's
   OpenCode skills — on both architectures, the arm64 run under QEMU. Signing
   in needs an account and is not tested.
4. The `update-pins` job re-resolves the versions and, when they differ from
   `versions.json`, opens a pull request updating the pins
   (`peter-evans/create-pull-request`). Merging it rebuilds and republishes
   the image. See [Updating](updating.md).
