#!/usr/bin/env bash
#
# Smoke test a published image.
#
# Assert the image default stays the interactive Claude Code TUI, check that
# the native binary starts and reports the resolved version, that the
# TypeScript toolchain answers, that the baked methodology (system CLAUDE.md,
# agent guides, skills) is in place, that the entrypoint installs the skills
# into the config directory, and that a project's OpenCode skills are linked. Logging in needs
# an account, so it is not part of the test.
#
# Usage: smoke-test.sh <amd64|arm64> <image>
#
# The arm64 run is emulated with QEMU on the amd64 CI runner. Run by the
# Build workflow.

set -euo pipefail

usage() {
  echo "usage: smoke-test.sh <amd64|arm64> <image>" >&2
  exit 2
}
[[ $# -eq 2 ]] || usage
arch="$1"
image="$2"
case "$arch" in
amd64 | arm64) ;;
*) usage ;;
esac
: "${CLAUDE_CODE_VERSION:?CLAUDE_CODE_VERSION is required}"
: "${NODE_VERSION:?NODE_VERSION is required}"

run() {
  docker run --rm --platform "linux/${arch}" "$image" "$@"
}

# Pull once (the runner's own architecture) for the CMD check; the arm64
# variant is pulled implicitly by `docker run --platform` below.
docker pull "$image"
image_cmd="$(docker inspect --format '{{join .Config.Cmd " "}}' "$image")"
if [[ "$image_cmd" != "claude" ]]; then
  echo "Unexpected image default CMD: $image_cmd" >&2
  exit 1
fi

version="$(run claude --version)"
echo "claude --version: $version"
if [[ "$version" != *"$CLAUDE_CODE_VERSION"* ]]; then
  echo "Claude Code version mismatch: expected $CLAUDE_CODE_VERSION." >&2
  exit 1
fi

node="$(run node --version)"
if [[ "$node" != "v${NODE_VERSION}" ]]; then
  echo "Node version mismatch: expected v$NODE_VERSION, got $node." >&2
  exit 1
fi

run bash -euo pipefail -c '
  tsc --version
  typescript-language-server --version
  prettier --version
  pnpm --version
  rg --version | head -n1
  test -f /etc/claude-code/CLAUDE.md
  test ! -e "$CLAUDE_CONFIG_DIR/CLAUDE.md"
  for guide in workspace typescript troubleshooting; do
    test -f "/opt/claude-typescript/docs/${guide}.md"
  done
  test -f "$CLAUDE_CONFIG_DIR/skills/env-setup/SKILL.md"
'
# Project skills in OpenCode locations are linked into the user skills.
project="$(mktemp -d)"
mkdir -p "${project}/.opencode/skills/demo-skill"
printf -- '---\nname: demo-skill\ndescription: smoke test\n---\n' \
  >"${project}/.opencode/skills/demo-skill/SKILL.md"
chmod -R a+rX "$project"
docker run --rm --platform "linux/${arch}" \
  -v "${project}:/home/claude/projects/demo:ro" "$image" \
  bash -euo pipefail -c '
    test "$PWD" = /home/claude/projects/demo
    test -f "$CLAUDE_CONFIG_DIR/skills/demo-demo-skill/SKILL.md"
  '
rm -rf "$project"
echo "toolchain and baked configuration OK (linux/${arch})"
