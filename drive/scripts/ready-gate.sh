#!/usr/bin/env bash
# ready-gate.sh <T-id> [--auto-selected] [--root <dir>]
# ready-gate.sh <T-id> [--auto-selected] --stop <reason>
# /drive Phase 1 readiness step (T20261215-145872, design in T20261215-188784): the read-only check that
# runs BEFORE any status flip, claim branch or claim PR. It wraps task-ready.sh and fixes the one report
# line a task that cannot move ends with, so the autopilot reads it the same way every time.
#
# Writes nothing: no claim, no status flip, no branch, no PR.
#
# stdout, one line:
#   ready: <reason>                                   exit 0   task-ready.sh said READY: go on to the claim
#   NEEDS-ATTENTION: T<id> — [probe] <reason>         exit 20  stop, no claim (--auto-selected)
#   not-ready: <reason>                               exit 21  a typed (human) run: Phase 6 step 1a (check,
#                                                              push in-repo work, draft, ask) and claim only
#                                                              when there is real work to push
# --stop <reason> is the same stop for a case the script cannot read (the guardrail cases (a) to (h) of the
# dispatch prompt, an owner decision in the design text): it prints the line and exits 20 without asking
# task-ready.sh. Without --auto-selected the mark is left off: the `[probe]` mark means "stopped before the
# claim in an unattended run"; `autopilot-state.sh classify` will read it as outcome `probed` (S3b, T20261215-298278;
# until then it is an ordinary NEEDS-ATTENTION line).
# Exit: 0 ready | 2 usage | 3 no task file in <root>/dev/TODO (closed, parked or absent: preflight.sh decides) |
#       4 the readiness script gave no verdict (a crash: never read as a stop) | 20 stop, no claim |
#       21 not ready, human run.
#
# Env (tests): TASK_READY_SH overrides the readiness script.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() { echo "usage: ready-gate.sh <T-id> [--auto-selected] [--root <dir>] [--stop <reason>]" >&2; exit 2; }

function ready-gate() {
  local id="" auto=0 root="" stop="" have_stop=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --auto-selected) auto=1; shift ;;
      --root) [ $# -ge 2 ] || usage; root="$2"; shift 2 ;;
      --stop) [ $# -ge 2 ] || usage; stop="$2"; have_stop=1; shift 2 ;;
      -h|--help|-*) usage ;;
      *) [ -z "$id" ] || usage; id="$1"; shift ;;
    esac
  done
  [ -n "$id" ] || usage
  [[ "$id" =~ ^T[0-9]+(-[0-9]+)?$ ]] || { echo "ready-gate.sh: not a task id: $id" >&2; return 2; }

  local mark="" reason out rc
  [ "$auto" = 1 ] && mark="[probe] "

  if [ "$have_stop" = 1 ]; then
    reason="$(printf '%s' "$stop" | tr '\r\n\t' '   ' | tr -s ' ' | sed 's/^ //; s/ $//')"
    [ -n "$reason" ] || { echo "ready-gate.sh: --stop needs a reason" >&2; return 2; }
    printf 'NEEDS-ATTENTION: %s — %s%s\n' "$id" "$mark" "$reason"
    return 20
  fi

  local -a args=("$id")
  [ -z "$root" ] || args+=(--root "$root")
  out="$(bash "${TASK_READY_SH:-$HERE/task-ready.sh}" "${args[@]}")"; rc=$?
  case "$rc" in
    0|1) ;;
    *) return "$rc" ;;   # 2 usage, 3 no task file: nothing printed on stdout, the script's stderr stands
  esac
  # a crashed script can exit 1 with no verdict: that is a failure (4), never a stop
  [ "$(printf '%s\n' "$out" | head -1)" = "$([ "$rc" -eq 0 ] && echo READY || echo NOT-READY)" ] \
    || { echo "ready-gate.sh: readiness check gave no verdict" >&2; return 4; }
  reason="$(printf '%s\n' "$out" | sed -n 's/^reason: //p' | head -1 | tr '\r\n\t' '   ' | tr -s ' ' | sed 's/^ //; s/ $//')"
  [ -n "$reason" ] || reason="no reason given"
  if [ "$rc" -eq 0 ]; then
    printf 'ready: %s\n' "$reason"
    return 0
  fi
  if [ "$auto" = 1 ]; then
    printf 'NEEDS-ATTENTION: %s — %s%s\n' "$id" "$mark" "$reason"
    return 20
  fi
  printf 'not-ready: %s\n' "$reason"
  return 21
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ready-gate "$@"
  exit $?
fi
