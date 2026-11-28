# Workspace

You run inside the container; the user works on the host, in the same project
directory.

## The project

- The project is mounted read-write from the host at
  `/home/claude/projects/<name>` (the name is the host directory name) and is
  the working directory when it is the only project mount.
- Edits, new files and commits made there land directly on the host, so the
  user sees them in their editor. Do not copy the project somewhere else to
  work on it.
- Sibling projects may be mounted read-only under `/home/claude/projects/`;
  treat them as reference material.

## State

- `/home/claude/.claude` (`$CLAUDE_CONFIG_DIR`) is the `claude-state-<user>`
  volume. It keeps the login, conversation history, user settings, plugins
  and skills. It survives container restarts; the rest of the container
  filesystem does not, so `$HOME/.local/bin` and caches are lost on exit.
- No Claude Code settings are baked: everything starts at Claude Code's
  defaults, and what the user changes is saved in
  `$CLAUDE_CONFIG_DIR/settings.json` on the volume.
- `/etc/claude-code/CLAUDE.md` (the image's methodology) and
  `/opt/claude-typescript` (these guides and the image's skills) are
  read-only and replaced by the next image. The entrypoint copies the image's
  skills (`env-setup`) into `$CLAUDE_CONFIG_DIR/skills` on every start.
- `$CLAUDE_CONFIG_DIR/CLAUDE.md`, the other skills there, and the project's
  `CLAUDE.md`, `AGENTS.md`, `.claude/rules/` and `.claude/skills/` belong to
  the user and the project; they add to the image's methodology.
- Symlinks named `<project>-<skill>` in `$CLAUDE_CONFIG_DIR/skills` point to
  the working project's skills in `.opencode/skills`, `.opencode/skill` or
  `.agents/skills`. The entrypoint recreates them on every start; edit the
  skill in the project.
- The runtime environment template is `/home/claude/.env.example`. When a
  variable is missing, use the `env-setup` skill to copy the template into the
  project.

## Permissions

Permission prompts follow Claude Code's defaults. The user can switch modes
in the TUI (`shift+tab`) and add rules with `/permissions`; both are kept on
the state volume.

## The entrypoint

The entrypoint runs before the command: it defaults the git author and
committer identity to `claude-agent` (overridden by the `GIT_AUTHOR_*` and
`GIT_COMMITTER_*` variables), configures git credentials for the forge host
from `GH_TOKEN`, `GITLAB_TOKEN` or `FORGEJO_TOKEN` when set, installs the
image's skills, `cd`s into the project when it is the only mount, links the
project's skills from OpenCode locations, and execs the command.

## Commands and packages

- The image is Alpine-based and runs as a non-root user with passwordless
  sudo; `sudo apk add` is allowed only for packages missing for the current
  task (rules in `/etc/claude-code/CLAUDE.md`).
- Node.js and the TypeScript tooling are managed by `mise` under `/opt/mise`;
  see `/opt/claude-typescript/docs/typescript.md`.
