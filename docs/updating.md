# Updating

How versions are chosen and how image releases work.

## Rolling latest

The image always builds with the current upstream versions — there is nothing
to update on the host:

- **Claude Code**: the `latest` dist-tag of `@anthropic-ai/claude-code` on
  npm; the image installs the matching native musl binary.
- **Node LTS**: the newest entry with a truthy `lts` in
  `https://nodejs.org/dist/index.json` that the
  `unofficial-builds.nodejs.org` mirror already has a `linux-arm64-musl`
  build for. That mirror publishes a new Node release a few days after
  nodejs.org does, and the arm64 half of the image installs Node from it,
  so the script walks back to older LTS releases until one is available
  and logs a warning when it skips a newer one. If the mirror cannot be
  reached, resolution fails instead of guessing.
- **Alpine**: the newest `x.y.z` tag of the official `alpine` image on
  Docker Hub.
- **npm globals** (`typescript`, `typescript-language-server`, `prettier`):
  whatever is published on build day.

The workflow resolves them on every run (push to `main`, the daily schedule,
or `workflow_dispatch`) and rebuilds the image. Claude Code's own
auto-updater is disabled inside the container; pull a newer image instead:

```bash
podman pull ghcr.io/app/claude-code-typescript:latest
```

## Image tags

| Tag                                           | Meaning                                      |
| --------------------------------------------- | -------------------------------------------- |
| `latest`                                      | the newest published build                   |
| `cc-<claude-code-version>-node<node-version>` | the exact toolchain combination, for pinning |
| `<YYYYMMDD>`                                  | the build date                               |

Pin a combination when you need a fixed version:

```bash
docker pull ghcr.io/app/claude-code-typescript:cc-2.1.332-node26.13.1
```

`docker image inspect` prints the pinned versions from the image labels.

## Pin updates in the repository

`versions.json` records the last resolved toolchain combination. The
`update-pins` job opens a pull request (branch
`chore/update-pinned-versions`) whenever the resolved versions differ from
the file. Merging the PR rebuilds and republishes the image; the schedule
keeps looking for newer versions on its own.

## Building locally

For a one-off build with specific versions:

```bash
docker build \
  --build-arg ALPINE_VERSION=3.24.4 \
  --build-arg CLAUDE_CODE_VERSION=2.1.332 \
  --build-arg NODE_VERSION=26.13.1 \
  -t claude-code-typescript:local .
```

The `Containerfile` never hardcodes versions, so the workflow remains the
source of truth.
