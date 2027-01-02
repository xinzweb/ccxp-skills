#!/usr/bin/env bash
# merge.sh <pr-number> [--auto] [--match-head <sha>] [--force-claim=<holder>] — the only way /pr address
# merges: runs the hard gate (pre-merge-check.sh) and merges ONLY when it exits 0.
# A non-zero gate stops here with exit 30 and no `gh pr merge` is attempted. Never
# chain a bare `gh pr merge` after the gate with `;` or `||`: a repo without branch
# protection (ccxp-skills main) enforces nothing on GitHub's side, so this is the
# enforcement.
#
#   --auto              arm auto-merge (`gh pr merge --auto`); without it, merge now.
#   --match-head <sha>  the reviewed head (40 hex): merge only that commit, and only
#                       if entry-gate.sh, re-run now, still proceeds at that sha.
#                       Required for a trusted author and a claim takeover PR.
#
#   --force-claim=<holder>  (T20261215-137322) passed on to the entry gate this script re-runs
#                       with --match-head, so a forced claim takeover PR still proceeds (12);
#                       without it that PR reads owned (21) and is not merged. Needs
#                       --match-head. Relaxes no other gate.
#
# The admits that depend on the diff (admitted claim-takeover | claim-only | claim-in-pr | parked-docs-only |
# close-dead-clone, docs-dead-holder, T20261217-307599, T20261217-895005) are merged only with --match-head, so a push after the gate
# cannot slip in: without it the entry gate is run here, and one of these values stops the merge.
# Never with --auto either: an armed auto-merge does not re-pin.
#
# Every PR needs our clean review of exactly its head commit (review-state.sh
# --verdict), or that script's `proven` (T20270101-109628: the head changes only the claim
# or release of one task), and the merge is pinned to that commit. A proven PR also needs
# to be the gh user's, no --auto, and checks of that head that all ended in success,
# neutral or skipped, at least one in success: nothing else has looked at it, and right
# after a push the checks may not have started. Without --match-head our own
# PR is not merged when the entry gate says another session owns its task (21) or
# cannot answer.
#
# A PR whose author is not the gh user (a trusted author) also needs: --match-head,
# no --auto (auto-merge does not re-pin later pushes), an entry gate that says
# `admitted: trusted-author:…`, and checks of that head that all ended in success,
# neutral or skipped, at least one in success. Its head branch is never deleted.
# The gh user's own head is deleted unless keep-branch.sh says keep. GitHub's
# auto-delete would remove a head anyway, so where it is on the merge stops for
# our own head that must be kept and for any trusted author's unprotected one.
#
# A PR on hold is never merged (T20261225-386541): hold-gate.sh runs FIRST and refuses a draft,
# a PR with the `hold` label, or one whose title/body says not for merge. No flag skips it.
#
# Exit: 0 merge (or auto-merge arming) succeeded | 30 gate failed, NOT merged |
#       31 PR on hold, NOT merged | 32 PR unreadable for the hold check, NOT merged |
#       2 usage | other = gh pr merge's own exit code.
# Gates run, in order: hold-gate.sh, pre-merge-check.sh, _support/gate-pr.sh (no-op for
# non-support PRs; for an app author it ignores task ids in commit headlines),
# then the checks above.
# Env (tests): HOLD_GATE_SH, PRE_MERGE_CHECK_SH, SUPPORT_GATE_SH, ENTRY_GATE_SH, KEEP_BRANCH_SH,
# REVIEW_STATE_SH, GH_SH override the sibling scripts.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOLD_GATE_SH="${HOLD_GATE_SH:-$HERE/hold-gate.sh}"
PRE_MERGE_CHECK_SH="${PRE_MERGE_CHECK_SH:-$HERE/pre-merge-check.sh}"
SUPPORT_GATE_SH="${SUPPORT_GATE_SH:-$HERE/../../_support/gate-pr.sh}"
ENTRY_GATE_SH="${ENTRY_GATE_SH:-$HERE/entry-gate.sh}"
KEEP_BRANCH_SH="${KEEP_BRANCH_SH:-$HERE/keep-branch.sh}"
REVIEW_STATE_SH="${REVIEW_STATE_SH:-$HERE/review-state.sh}"
GH_SH="${GH_SH:-gh}"

usage() { echo "usage: merge.sh <pr-number> [--auto] [--match-head <sha>] [--force-claim=<holder>]" >&2; exit 2; }
refuse() { echo "merge.sh: $1: NOT merging." >&2; exit 30; }
# every check of the head has finished well, and at least one succeeded
checks_green() {
  printf '%s' "$view" | jq -e '[.statusCheckRollup[]? | .conclusion // .state]
    | any(. == "SUCCESS") and all(. == "SUCCESS" or . == "NEUTRAL" or . == "SKIPPED")' >/dev/null 2>&1
}

pr="${1:-}"
[[ "$pr" =~ ^[0-9]+$ ]] || usage
shift
auto=0 match="" force=""
while [ $# -gt 0 ]; do
  case "$1" in
    --force-claim=?*) [ -z "$force" ] || usage; force="$1"; shift ;;
    --auto) [ "$auto" = 0 ] || usage; auto=1; shift ;;
    --match-head) [ -z "$match" ] && [[ "${2:-}" =~ ^[0-9a-f]{40}$ ]] || usage; match="$2"; shift 2 ;;
    *) usage ;;
  esac
done

[ -z "$force" ] || [ -n "$match" ] || usage
# The hold gate first, for every PR and every flag combination (exit 31 held, 32 unreadable).
bash "$HOLD_GATE_SH" "$pr"; hold_rc=$?
if [ "$hold_rc" -ne 0 ]; then
  [ "$hold_rc" -eq 31 ] || hold_rc=32
  echo "merge.sh: PR #$pr is on hold or its hold state cannot be read (hold-gate.sh): NOT merging." >&2
  exit "$hold_rc"
fi
if ! bash "$PRE_MERGE_CHECK_SH" "$pr"; then
  refuse "pre-merge-check.sh failed for PR #$pr (fix the failures and re-run the gate)"
fi

view="$("$GH_SH" pr view "$pr" --json author,headRefName,headRefOid,isCrossRepository,statusCheckRollup 2>/dev/null)" \
  || refuse "cannot read PR #$pr"
author="$(printf '%s' "$view" | jq -r '.author.login // empty' 2>/dev/null)" || author=""
head_ref="$(printf '%s' "$view" | jq -r '.headRefName // empty' 2>/dev/null)" || head_ref=""
cross="$(printf '%s' "$view" | jq -r '.isCrossRepository == true' 2>/dev/null)" || cross=""
me="$("$GH_SH" api user --jq .login 2>/dev/null)" || me=""
own=0
[ -n "$me" ] && [ "$author" = "$me" ] && own=1

unset SESSION_PR_TASK_ID_NO_COMMITS
[[ "$own" = 0 && "$author" == app/* ]] && export SESSION_PR_TASK_ID_NO_COMMITS=1
if ! bash "$SUPPORT_GATE_SH" "$pr"; then
  refuse "support gate (_support/gate-pr.sh) blocked PR #$pr"
fi

if [ "$own" = 0 ]; then
  [ -n "$match" ] || refuse "PR #$pr is by ${author:-an unreadable author}, not the gh user: --match-head <reviewed sha> is required"
  [ "$auto" = 0 ] || refuse "PR #$pr is by $author: --auto is not allowed (merge now, pinned)"
  [ "$(printf '%s' "$view" | jq -r '.headRefOid // empty' 2>/dev/null)" = "$match" ] \
    || refuse "the checks of PR #$pr are not those of the reviewed $match"
  checks_green || refuse "PR #$pr needs a successful check and none failed or unfinished: NEEDS INPUT"
fi

# The review rule (pr/verbs/address.md §2.d), for every author.
head="$(printf '%s' "$view" | jq -r '.headRefOid // empty' 2>/dev/null)" || head=""
[[ "$head" =~ ^[0-9a-f]{40}$ ]] || refuse "the head commit of PR #$pr cannot be read"
verdict="$(bash "$REVIEW_STATE_SH" "$pr" --verdict)" && { [ "$verdict" = "clean $head" ] || [ "$verdict" = "proven $head" ]; } \
  || refuse "PR #$pr has no clean review of its head $head by us (review-state.sh: ${verdict:-unreadable})"
if [ "$verdict" = "proven $head" ]; then
  [ "$own" = 1 ] || refuse "PR #$pr is not by the gh user: a proof does not stand in for its review"
  [ "$auto" = 0 ] || refuse "PR #$pr merges on a proof of its head: --auto is not allowed (merge now, pinned)"
  checks_green || refuse "PR #$pr merges on a proof, so its head needs a successful check and none failed or unfinished: wait (wait-pr.sh) and run this again; a head with no check gets the usual review"
fi

# An admit that depends on the diff is never merged without the caller naming the commit.
if [ -z "$match" ] && [ "$own" = 1 ]; then
  gate="$(bash "$ENTRY_GATE_SH" "$pr" 2>/dev/null)"; rc=$?
  case "$rc" in
    0|10|11|12) ;;
    21) refuse "PR #$pr's task is owned by another session (entry-gate.sh exit 21)" ;;
    *) refuse "entry-gate.sh could not tell what admits PR #$pr (exit $rc): retry" ;;
  esac
  case "$(printf '%s' "$gate" | jq -r '.admitted // empty' 2>/dev/null)" in
    claim-takeover*|claim-only*|claim-in-pr*|parked-docs-only|close-dead-clone|docs-dead-holder)
      refuse "PR #$pr is admitted by a rule that depends on its diff: --match-head <reviewed sha> is required" ;;
  esac
fi

# The verdict that admitted the PR must still hold at the reviewed commit.
if [ -n "$match" ]; then
  gate="$(bash "$ENTRY_GATE_SH" "$pr" ${force:+"$force"})"; rc=$?
  [ "$rc" -eq 0 ] || [ "$rc" -eq 12 ] || refuse "entry-gate.sh no longer proceeds for PR #$pr (exit $rc)"
  [ "$(printf '%s' "$gate" | jq -r '.head_sha // empty' 2>/dev/null)" = "$match" ] \
    || refuse "the head of PR #$pr is not the reviewed $match (review the new head)"
  # an armed auto-merge does not re-pin later pushes: not for an admit that depends on the diff
  if [ "$auto" = 1 ]; then
    case "$(printf '%s' "$gate" | jq -r '.admitted // empty' 2>/dev/null)" in
      claim-takeover*|claim-only*|claim-in-pr*|parked-docs-only|close-dead-clone|docs-dead-holder)
        refuse "PR #$pr is admitted by a rule that depends on its diff: --auto is not allowed (merge now, pinned)" ;;
    esac
  fi
  if [ "$own" = 0 ]; then
    [[ "$(printf '%s' "$gate" | jq -r '.admitted // empty' 2>/dev/null)" == trusted-author:* ]] \
      || refuse "PR #$pr is not admitted as a trusted author"
  fi
fi

why="$(bash "$KEEP_BRANCH_SH" "$head_ref")"; rc=$?
[ "$rc" -eq 1 ] || { [ "$rc" -eq 0 ] && [ -n "$why" ]; } || why=unreadable
delete=0
[ "$own" = 1 ] && [ "$rc" -eq 1 ] && delete=1
check_auto_delete=0
case "$why" in
  release-name|unreadable) check_auto_delete=1 ;;
  '') [ "$own" = 1 ] || check_auto_delete=1 ;;   # a trusted author's ordinary-looking head
esac
if [ "$check_auto_delete" = 1 ] && [ "$cross" != true ]; then
  # `// empty` would turn false into empty, so compare the value itself.
  setting="$("$GH_SH" repo view --json deleteBranchOnMerge 2>/dev/null | jq -r '.deleteBranchOnMerge == false' 2>/dev/null)" || setting=""
  [ "$setting" = true ] \
    || refuse "head '$head_ref' must be kept (${why:-a branch of a trusted author}) but the repo auto-deletes merged branches (protect it or turn the setting off): NEEDS INPUT"
fi

args=(pr merge "$pr")
[ "$auto" = 1 ] && args+=(--auto)
args+=(--rebase)
[ "$delete" = 1 ] && args+=(--delete-branch)
args+=(--match-head-commit "$head")   # a push since the review stops the merge (--auto: only when arming)
"$GH_SH" "${args[@]}"
