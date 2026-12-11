#!/usr/bin/env bash
# Filter and group dev/TODO tasks by time / place / person / event
# (T20261114-380745). Read-only; see task_query.py for the flags.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "${CCXP_ROUTINES_PROFILE_FILE:-}" ] && [ -f "$HERE/../../_session/profile-dir.sh" ]; then
  # shellcheck source=../../_session/profile-dir.sh
  . "$HERE/../../_session/profile-dir.sh"
  [ -z "${CCXP_PROFILE_DIR:-}" ] || export CCXP_ROUTINES_PROFILE_FILE="$CCXP_PROFILE_DIR/ccxp-routines.yml"
fi
# --repo <name|path>: resolve through repo-resolve (T20261101-115518).
# shellcheck source=_lib.sh
source "$HERE/_lib.sh"
todo-repo-args "$@" || exit $?
if [ -n "$TODO_REPO_ARG" ]; then
  todo-repo-root || exit $?
  export TODO_QUEUE_DIR
  set -- ${TODO_ARGS[@]+"${TODO_ARGS[@]}"}
fi
exec python3 -I "$HERE/task_query.py" "$@"
