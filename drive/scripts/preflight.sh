#!/usr/bin/env bash
# preflight.sh <task-id|-> [--auto-selected] — /drive Phase 0 skip rule and the
# Phase 1 pre-claim gate chain, as one verdict.
#
#   <task-id>        an explicit id: run the gates below, in this order
#   -                bare /drive (auto-pick): nothing to gate (/task next only
#                    surfaces free, unfrozen tasks of this clone)
#   --auto-selected  the id came from an orchestrator (/autopilot), not a human
#   --no-active      do not look at the session's active repo (stay in this clone); so does DRIVE_STRICT_CLONE=1
#
# Active repo (T20261214-565295): when the session acts on another repo than this clone (`/repo switch`, `/autopilot on`; the
# session record via _repos/active.sh, never another session's pointer file) and the id lives there (its origin/<default>
# snapshot), the gates below run against THAT task file and the verdict is `go` with an extra `repo=<path>` field before
# `detail=`: the work happens in a fresh clone of that repo, never in its working tree (drive/SKILL.md Phase 1.5). A bare `-`
# says the same. `--no-active` (or DRIVE_NO_ACTIVE=1) skips this. /autopilot's dispatch clone needs no flag: it is a clone of the
# session's repo. A clone or worktree of the session's repo counts as here, so no `repo=` appears there. An id found only in this
# clone behaves as before; closed in the active repo gives `closed` 13.
#
# Gates (first failure wins):
#   1 clone-locality  _taskid/in-this-repo.sh: absent here -> cross-repo,
#                     only in dev/JOURNAL -> closed
#   2 claim           _session/task_claim.sh: claimed_by held by someone else and
#                     not reclaimable -> held (mine, free or reclaimable pass);
#                     skipped when CCXP_PEER_MODE=0 (no claim registry then)
#   3 lint-frozen     _session/lint_frozen.sh: a claim PR could not merge -> frozen
#
# stdout, one line:  verdict=<v> phase0=<run|skip> detail=<free text to end of line>
#   phase0=skip when a human gave an explicit id (no --auto-selected): skip the PR drain.
# Exit codes: 0 go | 10 held | 11 frozen | 12 cross-repo | 13 closed | 14 refused
# (cross-repo while DRIVE_STRICT_CLONE=1: abort) | 2 usage.
# Judgment stays with the caller: what to do on cross-repo (clone the hub fresh),
# whether to re-pick on held/frozen, whether a task is Blocked (Phase 6).
#
# Env (tests): IN_THIS_REPO_SH, TASK_CLAIM_SH, LINT_FROZEN_SH override the helpers;
# TASK_CLAIM_DIR (default dev/TODO) is where the task file is looked up.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IN_THIS_REPO_SH="${IN_THIS_REPO_SH:-$HERE/../../_taskid/in-this-repo.sh}"
TASK_CLAIM_SH="${TASK_CLAIM_SH:-$HERE/../../_session/task_claim.sh}"
LINT_FROZEN_SH="${LINT_FROZEN_SH:-$HERE/../../_session/lint_frozen.sh}"
ACTIVE_SH="${ACTIVE_SH:-$HERE/../../_repos/active.sh}"

usage() { echo "usage: preflight.sh <task-id|-> [--auto-selected] [--no-active]" >&2; exit 2; }

id="" auto=0 noactive="${DRIVE_NO_ACTIVE:-0}"
for a in "$@"; do
  case "$a" in
    --auto-selected) auto=1 ;;
    --no-active) noactive=1 ;;
    -h|--help) usage ;;
    -) [ -z "$id" ] || usage; id=- ;;
    -*) usage ;;
    *) [ -z "$id" ] || usage; id="$a" ;;
  esac
done
[ -n "$id" ] || usage
if [ "$id" != - ] && ! [[ "$id" =~ ^T[0-9]+(-[0-9]+)?$ ]]; then
  echo "preflight.sh: not a task id: $id" >&2; exit 2
fi

phase0=run
if [ "$id" != - ] && [ "$auto" = 0 ]; then phase0=skip; fi

WORK_REPO=""
verdict() { # <verdict> <exit> <detail>
  if [ -n "$WORK_REPO" ] && [ "$1" = go ]; then printf 'verdict=%s phase0=%s repo=%s detail=%s\n' "$1" "$phase0" "$WORK_REPO" "$3"
  else printf 'verdict=%s phase0=%s detail=%s\n' "$1" "$phase0" "$3"; fi
  exit "$2"
}

# the repo this session acts on, when it is not this clone (a clone or worktree of it counts as here)
active="" snap="" in_active=0
# DRIVE_STRICT_CLONE=1 (unattended loops that must own every task from their own clone) never takes the fresh-clone route.
if [ "$noactive" != 1 ] && [ "${DRIVE_STRICT_CLONE:-0}" != 1 ] && [ -r "$ACTIVE_SH" ]; then
  active="$(bash -c 'source "$1" || exit 1; p="$(active-resolve 2>/dev/null)" || exit 1; active-differs-from-cwd "$p" && printf "%s" "$p"' _ "$ACTIVE_SH" 2>/dev/null)" || active=""
  if [ -n "$active" ]; then snap="$(bash -c 'source "$1" && active-snapshot "$2"' _ "$ACTIVE_SH" "$active" 2>/dev/null)" || snap=""; fi
fi

if [ -n "$active" ]; then
  if [ "$id" = - ]; then WORK_REPO="$active"; verdict go 0 "auto-pick in the active repo; work in a fresh clone of it"; fi
  if [ -n "$snap" ]; then
    if compgen -G "$snap/dev/TODO/$id-*.md" >/dev/null || compgen -G "$snap/dev/PARKING/$id-*.md" >/dev/null; then
      WORK_REPO="$active"; in_active=1
      export TASK_CLAIM_DIR="$snap/dev/TODO"
    else
      ref="$(bash -c 'source "$1" && active-default-ref "$2"' _ "$ACTIVE_SH" "$active" 2>/dev/null || true)"
      if [ -n "$ref" ] && git -C "$active" ls-tree -r --name-only "$ref" -- dev/JOURNAL 2>/dev/null | grep -Eq -- "/[0-9-]*${id}(\.md$|-[^0-9])"; then
        verdict closed 13 "closed in the active repo $active (task file is in dev/JOURNAL); do not re-work, file a new task"
      fi
    fi
  fi
fi

[ "$id" != - ] || verdict go 0 auto-pick

# 1 clone-locality (already decided when the id was found in the active repo's snapshot)
if [ "$in_active" = 1 ]; then rc=0; err=""; else err="$(bash "$IN_THIS_REPO_SH" "$id" 2>&1 >/dev/null)"; rc=$?; fi
case "$rc" in
  0) ;;
  3) verdict closed 13 "closed here (task file is in dev/JOURNAL); do not re-work, file a new task" ;;
  1|2)
    slug="$(printf '%s\n' "$err" | sed -n 's/^  Clone: //p' | head -n1)"
    note="not in this clone; hub is ${slug:-unknown (slug could not be detected)}"
    [ "$rc" = 1 ] && verdict refused 14 "$note; DRIVE_STRICT_CLONE=1 forbids working it from this clone"
    verdict cross-repo 12 "$note; clone it fresh" ;;
  *) echo "preflight.sh: in-this-repo.sh failed ($rc)" >&2; exit 2 ;;
esac

# 2 claim
note=free
file=""
for m in "${TASK_CLAIM_DIR:-dev/TODO}/$id"-*.md "${TASK_CLAIM_DIR:-dev/TODO}/$id".md; do [ -e "$m" ] && { file="$m"; break; }; done
if [ -z "$file" ]; then
  note="no task file in ${TASK_CLAIM_DIR:-dev/TODO} (parked?); claim and freeze checks skipped"
else
  if [ "${CCXP_PEER_MODE:-1}" = 0 ]; then
    note="peer mode off; claim check skipped"
  elif row="$(bash "$TASK_CLAIM_SH" read "$id" 2>/dev/null)"; then
    by="${row#*$'\t'}"
    if [ -n "$by" ]; then
      mine="$(bash "$TASK_CLAIM_SH" claimant-id 2>/dev/null || true)"
      if [ -n "$mine" ] && [ "$by" = "$mine" ]; then
        note=mine
      elif [ "$in_active" = 1 ]; then
        # staleness is judged from the commits, PRs and runs of the repo it runs in; this clone is another repo
        verdict held 10 "claimed_by $by in the active repo (liveness is judged from a clone of it); re-pick, or exit for an explicit id"
      elif [ "$(bash "$TASK_CLAIM_SH" reclaimable "$id" 2>/dev/null || true)" = reclaimable ]; then
        note="reclaimable (stale claim by $by)"
      else
        verdict held 10 "claimed_by $by (live); re-pick via /task next, or exit for an explicit id"
      fi
    fi
  fi
  # 3 lint-frozen
  if probe="$(bash "$LINT_FROZEN_SH" is-frozen "$file" 2>&1 >/dev/null)"; then
    verdict frozen 11 "lint-frozen ($file): a claim PR cannot merge; re-pick, or exit with this reason"
  fi
  # the probe speaks only when it could not look
  [ -z "$probe" ] || note="$note; ${probe//$'\n'/ }"
fi
if [ -n "$WORK_REPO" ]; then note="$note; the task is in the active repo, work in a fresh clone of it"; fi
verdict go 0 "$note"
