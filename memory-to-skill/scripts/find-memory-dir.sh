#!/usr/bin/env bash
# find-memory-dir.sh — resolve the CURRENT clone's Claude Code auto-memory
# directory from a working-directory path, with no glob sweep across other
# clones of the same repo (that's /retro Phase 1b's job, not this
# skill's — see memory/verbs/distill.md).
#
# Claude Code keys the memory directory by the git repository (its main working
# tree, so worktrees and subfolders share it; outside git, the directory itself),
# every character that is not a letter or digit replaced by "-" (e.g. /a/b.c ->
# -a-b-c), stored under <profile>/projects/<encoded-path>/memory/. This script
# reproduces that deterministically (T20261230-160769).
#
# Usage:
#   find-memory-dir.sh [--cwd PATH] [--claude-home PATH]
#
# Output: the memory directory's absolute path on stdout.
# Exit: 0 if the directory exists, 1 if it does not (message on stderr), 2 on
# a usage error.
#
# Sourceable: defines functions only, with no shell-option side effects on
# the sourcing shell — `set -euo pipefail` is scoped to the direct-execution
# guard at the bottom, not set unconditionally at source time (a caller that
# sources this file and calls memory-to-skill-find-dir directly, without
# forking a subshell the way bats' `run` does, must not inherit -e/-u/
# pipefail as a side effect of sourcing).

# Active profile dir (CCXP_PROFILE_DIR), see _session/profile-dir.sh.
# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"

memory-to-skill-find-dir-usage() {
  cat <<'EOF'
Usage:
  find-memory-dir.sh [--cwd PATH] [--claude-home PATH]

Prints the absolute path to the current clone's Claude Code auto-memory
directory (<profile>/projects/<encoded-root>/memory), derived from the git
repository of --cwd (or of the working directory when omitted). Exits 1 if no memory directory
exists for it yet (nothing has been remembered there).

Options:
  --cwd PATH          Working-directory path (default: pwd); its repository's root is encoded.
  --claude-home PATH  Override the profile dir (default: CLAUDE_CONFIG_DIR, else the default profile dir).
EOF
}

memory-to-skill-find-dir() {
  local target_cwd="" claude_home="${CCXP_PROFILE_DIR:-}"

  while [ "$#" -gt 0 ]; do
    case "$1" in
      --cwd|--claude-home)
        if [ "$#" -lt 2 ]; then
          echo "find-memory-dir.sh: $1 requires a value" >&2
          return 2
        fi
        [ "$1" = "--cwd" ] && target_cwd="$2" || claude_home="$2"
        shift 2
        ;;
      -h|--help) memory-to-skill-find-dir-usage; return 0 ;;
      *) echo "find-memory-dir.sh: unknown argument: $1" >&2; return 2 ;;
    esac
  done

  [ -n "$target_cwd" ] || target_cwd="$(pwd)"

  # Must be an absolute path — Claude Code's own encoding is always over the
  # absolute working-directory path, never a relative one.
  case "$target_cwd" in
    /*) ;;
    *) echo "find-memory-dir.sh: --cwd must be an absolute path, got: $target_cwd" >&2; return 2 ;;
  esac

  # the main working tree holds the common git dir; a submodule or bare layout falls back to its own top
  local root="" common
  common="$(git -C "$target_cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
  case "$common" in
    */.git) root="${common%/.git}" ;;
    ?*) root="$(git -C "$target_cwd" rev-parse --show-toplevel 2>/dev/null)" || root="" ;;
  esac
  local encoded="${root:-$target_cwd}"
  encoded="${encoded//[^a-zA-Z0-9]/-}"
  local dir="$claude_home/projects/$encoded/memory"

  if [ ! -d "$dir" ]; then
    echo "find-memory-dir.sh: no memory directory for $target_cwd (looked for $dir)" >&2
    return 1
  fi

  echo "$dir"
}

if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]]; then
  set -euo pipefail
  memory-to-skill-find-dir "$@"
fi
