#!/usr/bin/env bash
#
# Container entrypoint: prepares the runtime for Claude Code, refreshes the
# image's skills in the state volume, starts in the mounted project when
# there is exactly one, then execs the requested command (default: the
# interactive TUI).
#
# Secrets are passed in through the environment (--env-file) or stored on
# the state volume by `claude` itself. This script never reads or writes a
# .env file; the runtime env template is baked into the image at
# /home/claude/.env.example for the env-setup agent skill.

set -euo pipefail

# Git identity: environment variables take precedence over the gitconfig
# baked into the image, so each user can set their own committer.
export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-claude-agent}"
export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-agent@localhost}"
export GIT_COMMITTER_NAME="${GIT_COMMITTER_NAME:-claude-agent}"
export GIT_COMMITTER_EMAIL="${GIT_COMMITTER_EMAIL:-agent@localhost}"

# GitHub: when a token is provided, configure git to authenticate with it.
# gh itself reads GH_TOKEN from the environment.
if [[ -n "${GH_TOKEN:-}" ]]; then
  gh auth setup-git
fi

# GitLab and Forgejo: optional forge tokens. When provided, each token is
# stored as a git credential for its host (the scheme is taken from the
# instance URL), so git over HTTPS/HTTP works without a password prompt.
# GITLAB_TOKEN defaults to gitlab.com; FORGEJO_TOKEN is only used together
# with FORGEJO_URL.
if [[ -n "${GITLAB_TOKEN:-}" || -n "${FORGEJO_TOKEN:-}${FORGEJO_URL:-}" ]]; then
  {
    if [[ -n "${GITLAB_TOKEN:-}" ]]; then
      url="${GITLAB_URL:-https://gitlab.com}"
      rest="${url#*://}"
      printf '%s://oauth2:%s@%s\n' "${url%%://*}" "$GITLAB_TOKEN" "${rest%%/*}"
    fi
    if [[ -n "${FORGEJO_TOKEN:-}" && -n "${FORGEJO_URL:-}" ]]; then
      rest="${FORGEJO_URL#*://}"
      printf '%s://git:%s@%s\n' "${FORGEJO_URL%%://*}" "$FORGEJO_TOKEN" "${rest%%/*}"
    fi
  } >"${HOME}/.git-credentials"
  chmod 600 "${HOME}/.git-credentials"
  git config --global credential.helper store
fi

# The image's skills: the Claude Code config directory is the state volume,
# so the skills shipped by the image are copied into it on every start and
# follow image updates. Only the image's own skill directories are
# replaced; the user's skills, CLAUDE.md and settings there are untouched.
config_dir="${CLAUDE_CONFIG_DIR:-${HOME}/.claude}"
if [[ -w "$config_dir" ]]; then
  for skill in /opt/claude-typescript/skills/*/; do
    [[ -d "$skill" ]] || continue
    mkdir -p "${config_dir}/skills"
    target="${config_dir}/skills/$(basename "$skill")"
    rm -rf "$target"
    cp -R "$skill" "$target"
  done
fi

# Claude Code works in the current directory. When exactly one project is
# mounted under /home/claude/projects, start inside it so the TUI opens the
# project directly. With zero or several mounts the workspace stays the
# projects root; pass --workdir to the engine to start somewhere else.
shopt -s nullglob
projects=("/home/claude/projects"/*)
shopt -u nullglob
if [[ "$PWD" == /home/claude/projects && ${#projects[@]} -eq 1 && -d "${projects[0]}" ]]; then
  cd "${projects[0]}"
fi

# Project skills in OpenCode locations: Claude Code reads skills only from
# .claude/skills, so the working project's skills in .opencode/skills,
# .opencode/skill and .agents/skills are linked into the user skills
# directory as <project>-<skill>. The project's files are not touched. Links
# from earlier runs (any symlink pointing into the projects root) are
# removed first, so only the current project's skills are visible. A skill
# that the project also has in .claude/skills is skipped; Claude Code reads
# that one natively.
if [[ -w "$config_dir" ]]; then
  if [[ -d "${config_dir}/skills" ]]; then
    for link in "${config_dir}"/skills/*; do
      if [[ -L "$link" && "$(readlink "$link")" == /home/claude/projects/* ]]; then
        rm -f "$link"
      fi
    done
  fi
  if [[ "$PWD" == /home/claude/projects/* ]]; then
    rel="${PWD#/home/claude/projects/}"
    project_name="${rel%%/*}"
    project="/home/claude/projects/${project_name}"
    for dir in .opencode/skills .opencode/skill .agents/skills; do
      for skill in "${project}/${dir}"/*/; do
        skill="${skill%/}"
        [[ -f "${skill}/SKILL.md" ]] || continue
        name="$(basename "$skill")"
        [[ -e "${project}/.claude/skills/${name}" ]] && continue
        target="${config_dir}/skills/${project_name}-${name}"
        [[ -e "$target" || -L "$target" ]] && continue
        mkdir -p "${config_dir}/skills"
        ln -s "$skill" "$target"
      done
    done
  fi
fi

exec "$@"
