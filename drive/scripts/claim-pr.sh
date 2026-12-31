#!/usr/bin/env bash
# claim-pr.sh <task-id> [--status <S>] [--keep <task-id>]... [--no-branch] [--no-commit]
#                       [--message <msg>] [--ready-check [--auto-selected] [--work-to-push]]
# /drive Phase 1 Claim PR mechanics (and /pr address §1.6 free|new, /ipm step 3.4):
#   1. branch t<id>-claim off HEAD (skipped when already on it or with --no-branch)
#   2. PRE=$(task_claim.sh read <id> | cut -f1); task_claim.sh acquire <id>
#      acquire takes over a claim `reclaimable` calls stale (T20261230-324379)
#   3. task_claim.sh release-others <id>      free every other claim this clone holds, except on a
#      takeover (T20261230-160769): the PR gate admits a takeover only as a one-file PR, so the other
#      claims are named (`still-held:<id>`) for a release PR of their own, the status stays In Progress
#      (--status is ignored unless it is the status before), and only <id>'s file is committed
#   4. status-preserve: acquire hard-sets In Progress, so a PRE that is neither Open nor
#      In Progress (Design, Review, ..) is written back. --status <S> overrides
#      this with an explicit target (the /drive "Open -> Design" case).
#   5. --keep <id> (opt-in, repeatable): put that task's file back as it was before release-others,
#      so a claim that must stay (e.g. one held for the owner) is not dropped by this commit.
#   6. commit ONLY the modified task files under dev/TODO and dev/PARKING (path-scoped, so
#      other staged work is not swept in); --no-commit stops before this. A kept file is left out
#      of the commit, with any uncommitted lines it had.
#   The branch is cut from HEAD: run it from a fresh main.
# --ready-check (opt-in; /drive passes it, other callers keep the old behaviour): FIRST of all, before any
#   branch or edit, run task-ready.sh. NOT-READY makes no claim, no branch, no commit and exits 5 with
#   `not-ready: <reason>`, except for a typed (human) run that passes --work-to-push, i.e. it has real work to
#   push for this task (T20261215-145872). --auto-selected never claims a task that cannot move, and no flag
#   overrides a live claim of another session (that is exit 5 as well).
# Never pushes, never opens a PR, never forces a claim; judgment (push,
# gh pr create, /pr address, verify-landed) stays with the caller.
# stdout: on a takeover `reclaimed:<id> from=<holder>` and still-held:<id> per claim kept, else one line per
# freed task (released:<id>); kept:<id> per reverted edit, then claimed:<id> status=<final>. Exit 0 ok, 2 usage, 3 not a git repository / no task file,
# 4 a step failed (acquire refused included: the live claim of another session stands),
# 5 --ready-check: the task cannot move, nothing was written.

set -uo pipefail

usage() { echo "usage: claim-pr.sh <task-id> [--status <S>] [--keep <task-id>]... [--no-branch] [--no-commit] [--message <msg>] [--ready-check [--auto-selected] [--work-to-push]]" >&2; exit 2; }

id="" status_to="" nobranch=0 nocommit=0 msg="" keep=() rcheck=0 auto=0 work=0
while [ $# -gt 0 ]; do
  case "$1" in
    --status) [ $# -ge 2 ] || usage; status_to="$2"; shift 2 ;;
    --keep) [ $# -ge 2 ] || usage; keep+=("$2"); shift 2 ;;
    --message) [ $# -ge 2 ] || usage; msg="$2"; shift 2 ;;
    --no-branch) nobranch=1; shift ;;
    --ready-check) rcheck=1; shift ;;
    --auto-selected) auto=1; shift ;;
    --work-to-push) work=1; shift ;;
    --no-commit) nocommit=1; shift ;;
    -*) usage ;;
    *) [ -z "$id" ] || usage; id="$1"; shift ;;
  esac
done
[ -n "$id" ] || usage
if [ "$rcheck" -eq 0 ] && { [ "$auto" -eq 1 ] || [ "$work" -eq 1 ]; }; then
  echo "claim-pr.sh: --auto-selected and --work-to-push only apply with --ready-check" >&2; exit 2
fi
idre='^T[0-9]+(-[0-9]+)?$'
[[ "$id" =~ $idre ]] || { echo "claim-pr.sh: not a task id: $id" >&2; exit 2; }
for k in ${keep[@]+"${keep[@]}"}; do [[ "$k" =~ $idre ]] || { echo "claim-pr.sh: not a task id: $k" >&2; exit 2; }; done

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "claim-pr.sh: not a git repository" >&2; exit 3; }
cd "$root" || exit 3
claim="${TASK_CLAIM_SH:-$here/../../_session/task_claim.sh}"

if [ "$rcheck" -eq 1 ]; then
  ready_out="$(bash "${TASK_READY_SH:-$here/task-ready.sh}" "$id" --root "$root")"; ready_rc=$?
  case "$ready_rc" in
    0) ;;
    1)
      [ "${ready_out%%$'\n'*}" = "NOT-READY" ] || { echo "claim-pr.sh: readiness check gave no verdict" >&2; exit 4; }
      ready_reason="$(printf '%s\n' "$ready_out" | sed -n 's/^reason: //p' | head -1)"
      # real work to push never overrides another session's live claim
      if [ "$auto" -eq 1 ] || [ "$work" -eq 0 ] || [[ "$ready_reason" == "claimed by a live session"* ]]; then
        echo "not-ready: $ready_reason"
        exit 5
      fi ;;
    3) echo "claim-pr.sh: no task file for $id" >&2; exit 3 ;;
    *) echo "claim-pr.sh: readiness check failed (exit $ready_rc)" >&2; exit 4 ;;
  esac
fi

pre="$(bash "$claim" read "$id" 2>/dev/null | cut -f1)"
[ -n "$pre" ] || { echo "claim-pr.sh: no task file for $id" >&2; exit 3; }   # before any branch or edit

if [ "$nobranch" -eq 0 ]; then
  br="$(printf 't%s-claim' "${id#T}")"
  cur="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  if [ "$cur" != "$br" ]; then
    git checkout -q -b "$br" || { echo "claim-pr.sh: cannot create branch $br" >&2; exit 4; }
  fi
fi

acq="$(bash "$claim" acquire "$id")" || { printf '%s\n' "$acq" >&2; echo "claim-pr.sh: acquire refused or failed for $id" >&2; exit 4; }
printf '%s\n' "$acq" >&2

# A takeover: the file records a previous holder, and either acquire just took it over or the default
# branch still names that holder (a second run, or a forced takeover the owner had done by hand first).
# shellcheck disable=SC1090
file="$( (. "$claim"; _tc_find_file "$id") )"
file="${file#"$root"/}"
fm() { awk -v k="$1:" 'NR==1 && $0=="---" {f=1; next} f && $0=="---" {exit} f && index($0, k) == 1 {sub(/^[^:]*:[ \t]*/, ""); sub(/[ \t\r]+$/, ""); print; exit}'; }
prev="$(fm claimed_takeover_from < "$file")"
taken=0
if [ -n "$prev" ]; then
  base="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  [ -n "$base" ] || { git rev-parse -q --verify origin/main >/dev/null && base=origin/main || base=main; }
  case "$acq" in
    *taken-over:*) taken=1 ;;
    *) [ "$(git show "$base:$file" 2>/dev/null | fm claimed_by)" = "$prev" ] && taken=1 ;;
  esac
fi

# A kept task goes back to what it holds now, uncommitted lines included: release-others edits it.
kept_files=() kept_text=()
for k in ${keep[@]+"${keep[@]}"}; do
  f="$(ls dev/TODO/"$k"-*.md dev/TODO/"$k".md dev/PARKING/"$k"-*.md dev/PARKING/"$k".md 2>/dev/null | head -1)"
  [ -n "$f" ] || continue
  text="$(cat "$f"; printf x)"
  kept_files+=("$f") kept_text+=("${text%x}")
done

if [ "$taken" -eq 0 ]; then
  bash "$claim" release-others "$id" || { echo "claim-pr.sh: release-others failed" >&2; exit 4; }
else
  echo "reclaimed:$id from=$prev"
  me="$(bash "$claim" claimant-id 2>/dev/null)"
  for f in dev/TODO/*.md dev/PARKING/*.md; do
    [ -f "$f" ] && [ "$f" != "$file" ] && [ -n "$me" ] && [ "$(fm claimed_by < "$f")" = "$me" ] || continue
    k="${f##*/}"; k="${k%.md}"
    [[ "$k" =~ ^(T[0-9]+-[0-9]+|T[0-9]+) ]] && echo "still-held:${BASH_REMATCH[1]}"
  done
fi

target=""
if [ -n "$status_to" ] && { [ "$taken" -eq 0 ] || [ "$status_to" = "$pre" ]; }; then
  target="$status_to"
elif [ -n "$pre" ] && [ "$pre" != "Open" ] && [ "$pre" != "In Progress" ]; then
  target="$pre"
fi
if [ -n "$target" ]; then
  (
    # shellcheck disable=SC1090
    . "$claim"
    _tc_fm_set "$(_tc_find_file "$id")" status "$target"
  ) || { echo "claim-pr.sh: could not set status $target" >&2; exit 4; }
  bash "$here/../../_session/status.sh" "$id" "$target" >/dev/null 2>&1 || true   # board mirror, best-effort
fi

for i in ${kept_files[@]+"${!kept_files[@]}"}; do
  f="${kept_files[$i]}"
  if ! printf '%s' "${kept_text[$i]}" | cmp -s - "$f"; then
    printf '%s' "${kept_text[$i]}" > "$f" || { echo "claim-pr.sh: cannot revert $f" >&2; exit 4; }
    k="${f##*/}"; [[ "$k" =~ ^(T[0-9]+-[0-9]+|T[0-9]+) ]] && echo "kept:${BASH_REMATCH[1]}"
  fi
done

if [ "$nocommit" -eq 0 ]; then
  [ -n "$msg" ] || { msg="chore(todo): claim $id"; [ "$taken" -eq 0 ] || msg="$msg (reclaimed from $prev)"; }
  why=()
  [ "$taken" -eq 0 ] || why=(-m "Reclaimed from $prev, whose claim was stale or was forced.")
  files=()
  if [ "$taken" -eq 1 ]; then
    git diff --quiet -- "$file" || files=("$file")
  else
    for d in dev/TODO dev/PARKING; do
      [ -d "$d" ] || continue
      while IFS= read -r f; do
        [[ " ${kept_files[*]-} " == *" $f "* ]] || files+=("$f")
      done < <(git diff --name-only -- "$d")
    done
  fi
  [ "${#files[@]}" -gt 0 ] || { echo "claim-pr.sh: nothing to commit" >&2; exit 4; }
  git add -- "${files[@]}"
  git commit -q -m "$msg" ${why[@]+"${why[@]}"} -m "Ccxp-Tool: claim-pr.sh" -- "${files[@]}" || { echo "claim-pr.sh: commit failed (nothing to commit?)" >&2; exit 4; }
fi

final="$(bash "$claim" read "$id" 2>/dev/null | cut -f1)"
echo "claimed:$id status=${final:-?}"
