#!/usr/bin/env bash
# throwaway-profile.sh <folder> <command> [args]: run a command where no real profile is in reach.
# Plugin scripts take the profile, the ledger, state files and tokens from inherited variables, so the
# command starts from an empty environment, with HOME and the profile pointing into <folder>.
set -euo pipefail

if [ $# -lt 2 ]; then
  echo "usage: throwaway-profile.sh <folder> <command> [args]" >&2
  exit 64
fi
mkdir -p "$1/home" "$1/profile"
dir="$(CDPATH= cd -- "$1" >/dev/null && pwd -P)"
shift
exec env -i PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" LANG="${LANG:-en_US.UTF-8}" TERM="${TERM:-dumb}" USER="${USER:-test}" \
  HOME="$dir/home" CLAUDE_CONFIG_DIR="$dir/profile" CCXP_PROFILE_DIR="$dir/profile" \
  GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid \
  GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid "$@"
