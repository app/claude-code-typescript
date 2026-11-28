#!/usr/bin/env bash
#
# Resolve the current upstream versions used by the image build.
#
# Prints KEY=VALUE lines to stdout:
#   alpine=<semver>       newest stable Alpine tag of the official
#                         docker.io/library/alpine image (the base image)
#   claude-code=<semver>  latest Claude Code release on npm (the native
#                         installer serves the same versions)
#   node=<semver>         current Node LTS from nodejs.org
#
# Used by the GitHub Actions workflow. The update-pins job compares the
# result against versions.json in the repository and opens a pull request
# when they differ.

set -euo pipefail

# Docker Hub lists the most recently pushed tags first; full x.y.z tags only,
# so moving tags (latest, 3, 3.24, edge) and dated snapshots are skipped.
ALPINE="$(curl -fsSL 'https://hub.docker.com/v2/repositories/library/alpine/tags?page_size=100&ordering=last_updated' |
  jq -r '.results[].name' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)"
CLAUDE_CODE="$(curl -fsSL https://registry.npmjs.org/@anthropic-ai/claude-code/latest |
  jq -r .version)"
# index.json carries the "v" prefix (v26.13.1); strip it for mise and tags.
NODE="$(curl -fsSL https://nodejs.org/dist/index.json |
  jq -r '[.[] | select(.lts != null and .lts != false)] | .[0].version | sub("^v"; "")')"

semver='^[0-9]+\.[0-9]+\.[0-9]+$'
if [[ ! "$ALPINE" =~ $semver ]]; then
  echo "Could not resolve the latest Alpine version." >&2
  exit 1
fi
if [[ ! "$CLAUDE_CODE" =~ $semver ]]; then
  echo "Could not resolve the latest Claude Code version." >&2
  exit 1
fi
if [[ ! "$NODE" =~ $semver ]]; then
  echo "Could not resolve the current Node LTS version." >&2
  exit 1
fi

echo "alpine=${ALPINE}"
echo "claude-code=${CLAUDE_CODE}"
echo "node=${NODE}"
