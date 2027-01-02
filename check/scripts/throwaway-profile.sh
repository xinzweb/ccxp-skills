#!/usr/bin/env bash
# throwaway-profile.sh <folder> <command> [args]: run a command where no real profile is in reach.
# Plugin scripts take the profile, the ledger and the session from inherited variables, so every one
# of ours, of Claude's and of the services goes, and HOME and the profile point into <folder>.
set -euo pipefail

if [ $# -lt 2 ]; then
  echo "usage: throwaway-profile.sh <folder> <command> [args]" >&2
  exit 64
fi
mkdir -p "$1/home" "$1/profile"
dir="$(CDPATH= cd -- "$1" >/dev/null && pwd -P)"
shift
for v in $(compgen -e); do
  case "$v" in CCXP_*|CLAUDE_*|ANTHROPIC_*|SLACK_*|GH_*|GITHUB_*|XDG_*|GIT_*) unset "$v" ;; esac
done
export HOME="$dir/home" CLAUDE_CONFIG_DIR="$dir/profile" CCXP_PROFILE_DIR="$dir/profile"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
exec "$@"
