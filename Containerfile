# Claude Code image for TypeScript development.
#
# The Alpine, Claude Code and Node LTS versions are resolved by the GitHub
# Actions workflow on every run and passed as build args. Do not hardcode
# versions here: versions.json in the repository is the pinned record, and
# the workflow is the source of truth for what gets built.
#
# Secrets are never baked in. The runtime env template is copied to
# /home/claude/.env.example for the env-setup agent skill.
ARG ALPINE_VERSION

FROM docker.io/library/alpine:${ALPINE_VERSION}

ARG UID=1000
ARG GID=1000
ARG ALPINE_VERSION
ARG CLAUDE_CODE_VERSION
ARG NODE_VERSION

# Recorded in the image for `docker image inspect` and troubleshooting.
LABEL org.claude-code-typescript.claude-code="${CLAUDE_CODE_VERSION}" \
      org.claude-code-typescript.node="${NODE_VERSION}" \
      org.claude-code-typescript.alpine="${ALPINE_VERSION}"

# Toolchain for a TypeScript developer: GNU userland, git and the GitHub
# CLI, search tools, JSON/YAML, a minimal Python, and the native build tools
# needed by node-gyp. libgcc and libstdc++ are runtime dependencies of the
# native Claude Code binary on musl; it uses the system ripgrep
# (USE_BUILTIN_RIPGREP=0 below). bash must come before mise: its npm wrapper
# needs it.
RUN echo "Installing Alpine packages..." \
 && apk add --no-cache \
      bash \
      ca-certificates \
      coreutils \
      findutils \
      grep \
      sed \
      gawk \
      diffutils \
      procps-ng \
      tzdata \
      less \
      file \
      tree \
      xz \
      unzip \
      zip \
      git \
      openssh-client \
      curl \
      jq \
      yq-go \
      ripgrep \
      fd \
      ast-grep \
      python3 \
      uv \
      build-base \
      linux-headers \
      pkgconf \
      openssl \
      openssl-dev \
      libgcc \
      libstdc++ \
      mise \
      github-cli \
      glab \
      shellcheck \
      shfmt \
      sudo \
 && ln -sf /usr/bin/ast-grep /usr/local/bin/sg \
 && addgroup -g "${GID}" claude \
 && adduser -u "${UID}" -G claude -h /home/claude -D -s /bin/bash claude \
 && mkdir -p /home/claude/projects \
             /home/claude/.claude \
             /home/claude/.cache \
             /home/claude/.config \
             /home/claude/.local/bin \
             /opt/mise \
 && chown -R "${UID}:${GID}" /home/claude /opt/mise \
 && git config --system --add safe.directory '*'

# Claude Code: the native single-file binary for musl, at the version
# resolved by the workflow. It is published on npm as the platform package
# @anthropic-ai/claude-code-linux-<arch>-musl; the tarball is fetched from
# the registry, verified against the registry's sha512 integrity, and the
# binary goes to /usr/local/bin — outside the state volume and independent
# of the project's Node version.
RUN case "$(apk --print-arch)" in \
      x86_64) CC_ARCH=x64 ;; \
      aarch64) CC_ARCH=arm64 ;; \
      *) echo "Unsupported architecture: $(apk --print-arch)" >&2; exit 1 ;; \
    esac \
 && PKG="@anthropic-ai/claude-code-linux-${CC_ARCH}-musl" \
 && echo "Installing ${PKG}@${CLAUDE_CODE_VERSION}..." \
 && META="$(curl -fsSL "https://registry.npmjs.org/${PKG}/${CLAUDE_CODE_VERSION}")" \
 && TARBALL="$(printf '%s' "$META" | jq -r .dist.tarball)" \
 && INTEGRITY="$(printf '%s' "$META" | jq -r .dist.integrity)" \
 && curl -fsSL "$TARBALL" -o /tmp/claude-code.tgz \
 && ACTUAL="sha512-$(openssl dgst -sha512 -binary /tmp/claude-code.tgz | base64 -w0)" \
 && if [ "$ACTUAL" != "$INTEGRITY" ]; then echo "Integrity mismatch for ${TARBALL}" >&2; exit 1; fi \
 && tar -xzf /tmp/claude-code.tgz -C /tmp package/claude \
 && install -m 0755 /tmp/package/claude /usr/local/bin/claude \
 && rm -rf /tmp/claude-code.tgz /tmp/package \
 && USE_BUILTIN_RIPGREP=0 DISABLE_AUTOUPDATER=1 /usr/local/bin/claude --version

# Passwordless sudo lets the agent install Alpine packages for the current
# session, whatever UID the container runs as (run commands pass
# --user or --userns=keep-id:uid=1000,gid=1000). The usage policy lives in
# config/claude/CLAUDE.md.
COPY config/sudoers.d/claude /etc/sudoers.d/claude
RUN chmod 0440 /etc/sudoers.d/claude && visudo -cf /etc/sudoers

# Only the mise config is needed for the Node install. The rest of the baked
# configuration is copied afterwards so editing it does not invalidate the
# Node layer.
COPY --chown=${UID}:${GID} config/mise/ /home/claude/.config/mise/

USER ${UID}:${GID}
ENV HOME=/home/claude \
    SHELL=/bin/bash \
    PATH=/home/claude/.local/bin:/opt/mise/shims:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    CLAUDE_CONFIG_DIR=/home/claude/.claude \
    DISABLE_AUTOUPDATER=1 \
    USE_BUILTIN_RIPGREP=0 \
    MISE_DATA_DIR=/opt/mise \
    MISE_CONFIG_DIR=/home/claude/.config/mise \
    MISE_ALL_COMPILE=false \
    MISE_NODE_COMPILE=false \
    MISE_NODE_FLAVOR=musl \
    MISE_NODE_MIRROR_URL=https://unofficial-builds.nodejs.org/download/release/ \
    COREPACK_ENABLE_DOWNLOAD_PROMPT=0 \
    UV_LINK_MODE=copy \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false

# nodejs.org publishes musl builds for x86_64, so install the Node LTS from
# there when possible. Other architectures fall back to the unofficial-builds
# mirror, which is also the runtime mirror for on-demand versions.
RUN if [ "$(apk --print-arch)" = "x86_64" ]; then \
      MIRROR=https://nodejs.org/dist/; \
    else \
      MIRROR=https://unofficial-builds.nodejs.org/download/release/; \
    fi \
 && echo "Downloading Node ${NODE_VERSION} (musl)..." \
 && MISE_CACHE_DIR=/tmp/mise-cache MISE_NODE_MIRROR_URL="$MIRROR" mise install node@${NODE_VERSION} \
 && mise use --global node@${NODE_VERSION} \
 && rm -rf /tmp/mise-cache

# TypeScript tooling at the versions published on build day. Node 25 and
# newer no longer ship corepack, so install it from npm; it provides the
# pnpm and yarn shims that honor "packageManager" in package.json.
RUN echo "Installing TypeScript tooling..." \
 && mise exec node -- npm install -g corepack typescript typescript-language-server prettier \
 && mise exec node -- corepack enable \
 && mise reshim \
 && rm -rf /home/claude/.npm

# Bake the methodology, not the settings. Claude Code settings are not baked:
# every setting is Claude Code's default and lives on the state volume once
# the user changes it. The agent instructions are the system-level CLAUDE.md
# (/etc/claude-code), loaded in every session and replaced by every image;
# user and project CLAUDE.md files and skills add to them. The image's skills
# are refreshed into the state volume by the entrypoint. Secrets are not
# stored here: they are passed at runtime through environment variables or
# stored on the state volume by `claude` itself.
USER 0
COPY --chown=root:root config/claude/CLAUDE.md /etc/claude-code/CLAUDE.md
COPY --chown=root:root config/claude/docs/ /opt/claude-typescript/docs/
COPY --chown=root:root config/claude/skills/ /opt/claude-typescript/skills/
COPY --chown=${UID}:${GID} config/gitconfig /home/claude/.gitconfig
COPY --chown=${UID}:${GID} .env.example /home/claude/.env.example
COPY --chown=root:root config/bin/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh \
 && chmod -R a+rX /etc/claude-code /opt/claude-typescript

# Run commands make the image's user the host user (Podman:
# --userns=keep-id:uid=1000,gid=1000, Docker: --user $(id -u):$(id -g)), so
# files created by the agent keep host ownership. Whatever UID the container
# runs as must therefore be able to write everywhere the agent writes: the
# home directory (the state volume initialization source, caches) and the
# mise data directory are world-writable. The container is a single-user
# trust boundary, so this does not widen the real exposure.
RUN chmod -R a+rwX /home/claude /opt/mise

USER ${UID}:${GID}
WORKDIR /home/claude/projects

# The default command is the interactive Claude Code TUI, so a plain
# `docker run -it ... image` opens a session with nothing installed on the
# host. Any other command works too, for example the headless mode:
# `docker run ... image claude -p "Explain this repository"`.
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["claude"]
