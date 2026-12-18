#!/usr/bin/env bash
# entry-gate.sh <pr-number | pr-url | -> [--force-claim[=<holder>]] — /address-pr §1 (find the PR) + §1.3
# (authorship gate) + §1.6 (ownership verdict) as one read-only decision.
# Writes nothing: no claim, no Project-board update, no comment.
#
#   <n> | <url>   the PR to address (a .../pull/<n> URL is reduced to <n>, and must
#                 name the repo of the current clone: otherwise exit 2)
#   -             auto-pick (auto-pick.sh) the next pickable PR, then gate it
#   --force-claim[=<holder>]  (T20261215-137322) the owner asks to take the task over from
#                 its holder. Only with an explicit PR number or URL (never `-`), never
#                 under CCXP_CRON_MODE=1 (both: exit 2). On an `owned:<holder>` verdict only:
#                 without a value, or with a value that is not the holder's full claimed_by
#                 (whitespace removed on both sides): exit 23, nothing admitted, the holder and
#                 the exact flag to type on stderr; with the right value: exit 13, or exit 12
#                 when the PR itself is a claim-only takeover of the holder
#                 (claim-takeover.sh --forced, admitted: claim-takeover:forced). Any other
#                 verdict is unchanged. The write (the claim PR) is force-claim.sh's, never this gate's.
#
# stdout: one JSON line {number, task_id, author, verdict, head_ref, head_sha, admitted}.
#   verdict: mine | untracked | free | new | reclaim | foreign | owned:<agent> | unknown
#   task_id: "" when the PR maps to no task. author/head_ref/head_sha: "" when unreadable.
#   admitted: the rule that let the PR in: gh-user |
#     trusted-author:dev/address-pr-trusted-authors.txt | claim-takeover | claim-takeover:forced |
#     claim-only | claim-only:dead-clone | claim-in-pr | claim-in-pr:dead-clone | parked-docs-only |
#     close-dead-clone | docs-dead-holder ("" when foreign). All but the first four (T20261217-307599,
#     T20261217-895005) are narrow admits of our own PR past a `free` or `owned:` verdict; each depends
#     on the diff, so merge.sh requires --match-head for them (see claim-takeover.sh, task_claim.sh
#     pr-head-claim and pr-parked-docs). `:dead-clone` = the claim on the head is another clone of this
#     machine whose session is over; `docs-dead-holder` = a docs PR that leaves a dead holder's claim alone.
# Exit codes (the caller MUST stop on anything but 0, 10, 11 and 12):
#    0  proceed (verdict mine | untracked; also admitted claim-in-pr and parked-docs-only: merge
#       those with --match-head too)
#   10  proceed after claiming the task first: verdict free (separate claim PR)
#   13  verdict owned:<holder> with --force-claim=<holder> confirmed: take the claim over
#       through a claim PR of ours first (force-claim.sh), then gate this PR again
#   11  proceed after claiming on the PR's own branch: verdict new
#   12  proceed: verdict reclaim, a claim takeover PR of ours (claim-takeover.sh), a claim-only PR
#       on a free task (admitted claim-only) or our close PR of a task held by a removed clone of this
#       machine (admitted close-dead-clone); merge it only with merge.sh --match-head <head_sha>
#   20  foreign PR (author neither the current gh user nor a trusted author, or
#       author/user unreadable): take NO write action of any kind
#   21  owned by another session (verdict owned:<agent>): defer, do not touch
#   22  ownership unresolvable (verdict unknown, or an unrecognised/empty answer
#       from pr-owner): defer, fail-safe, never a silent merge
#   23  --force-claim asked on an owned PR without the holder typed back: stop and tell
#       the owner whose claim would be displaced
#    1  auto-pick found nothing pickable (nothing printed on stdout)
#    2  usage / not a PR number / URL of a different repo than this clone
# Fail-closed: a missing value (empty author, empty login, gh error, empty
# pr-owner answer) never yields a proceed code; the authorship check runs first and
# a foreign PR is never asked for its ownership.
# Trusted authors (T20261214-375954): trusted-authors.sh reads the list from the
# default branch; a trusted author's PR that changes the list is foreign. For an
# app/ author the task id never comes from commit headlines (a merge-back carries
# old ones). Ownership and every later gate are the same as for our own PRs.
# Judgment stays with the caller: what to tell the user, how to claim.
#
# Env (tests): GH_SH, TASK_CLAIM_SH, PR_TASK_ID_SH, AUTO_PICK_SH, TRUSTED_AUTHORS_SH,
# CLAIM_TAKEOVER_SH override the sibling scripts.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"
TASK_CLAIM_SH="${TASK_CLAIM_SH:-$HERE/../../_session/task_claim.sh}"
PR_TASK_ID_SH="${PR_TASK_ID_SH:-$HERE/../../_session/pr_task_id.sh}"
AUTO_PICK_SH="${AUTO_PICK_SH:-$HERE/auto-pick.sh}"
TRUSTED_AUTHORS_SH="${TRUSTED_AUTHORS_SH:-$HERE/trusted-authors.sh}"
CLAIM_TAKEOVER_SH="${CLAIM_TAKEOVER_SH:-$HERE/claim-takeover.sh}"
# Set below for an app author only; never inherited.
unset SESSION_PR_TASK_ID_NO_COMMITS

usage() { echo "usage: entry-gate.sh <pr-number | pr-url | -> [--force-claim[=<holder>]]" >&2; exit 2; }
arg="" force=0 typed=""
for a in "$@"; do
  case "$a" in
    --force-claim) [ "$force" = 0 ] || usage; force=1 ;;
    --force-claim=*) [ "$force" = 0 ] || usage; force=1; typed="${a#--force-claim=}" ;;
    -?*) usage ;;
    *) [ -z "$arg" ] || usage; arg="$a" ;;
  esac
done
[ -n "$arg" ] || usage
if [ "$force" = 1 ]; then
  [ "$arg" != "-" ] || { echo "entry-gate.sh: --force-claim needs an explicit PR number or URL, never auto-pick" >&2; exit 2; }
  [ "${CCXP_CRON_MODE:-}" != 1 ] || { echo "entry-gate.sh: --force-claim is refused in an unattended run (CCXP_CRON_MODE=1)" >&2; exit 2; }
fi

if [ "$arg" = "-" ]; then
  picked="$(bash "$AUTO_PICK_SH")" || picked=""
  num="$(printf '%s' "$picked" | jq -r '.number // empty' 2>/dev/null)" || num=""
  [ -n "$num" ] || { echo "entry-gate.sh: no open PR to address" >&2; exit 1; }
elif [[ "$arg" =~ ^[0-9]+$ ]]; then
  num="$arg"
elif [[ "$arg" =~ ^https?://[^/]+/([^/]+/[^/]+)/pull/([0-9]+)([/?#].*)?$ ]]; then
  # The gate reads the PR of the CURRENT clone's repo, so a URL for another repo
  # must not be reduced to its number: refuse unless it is this repo.
  num="${BASH_REMATCH[2]}"; url_repo="${BASH_REMATCH[1]}"
  here="$(bash "$GH_SH" repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)" || here=""
  if [ -z "$here" ] || [ "$(printf '%s' "$here" | tr '[:upper:]' '[:lower:]')" != "$(printf '%s' "$url_repo" | tr '[:upper:]' '[:lower:]')" ]; then
    echo "entry-gate.sh: PR URL is for $url_repo but this clone's repo is '${here:-unreadable}'; cd into the right clone (or pass the number)" >&2
    exit 2
  fi
else
  echo "entry-gate.sh: not a PR number or URL: $arg" >&2; usage
fi

head_sha="" admitted=""
emit() { # <task_id> <author> <verdict> <head_ref>
  jq -cn --argjson n "$num" --arg t "$1" --arg a "$2" --arg v "$3" --arg h "$4" --arg s "$head_sha" --arg r "$admitted" \
    '{number: $n, task_id: $t, author: $a, verdict: $v, head_ref: $h, head_sha: $s, admitted: $r}'
}

me="$(bash "$GH_SH" api user --jq .login 2>/dev/null)" || me=""
view="$(bash "$GH_SH" pr view "$num" --json author,headRefName,headRefOid,changedFiles 2>/dev/null)" || view=""
author="$(printf '%s' "$view" | jq -r '.author.login // empty' 2>/dev/null)" || author=""
head_ref="$(printf '%s' "$view" | jq -r '.headRefName // empty' 2>/dev/null)" || head_ref=""

head_sha="$(printf '%s' "$view" | jq -r '.headRefOid // empty' 2>/dev/null)" || head_sha=""

foreign() { admitted=""; emit "" "$author" foreign "$head_ref"; exit 20; }

# §1.3: ours, or a trusted author. An unreadable author or login is foreign (err
# toward not touching).
[ -n "$me" ] && [ -n "$author" ] || foreign
if [ "$author" = "$me" ]; then
  admitted=gh-user
else
  # §1.4: the default branch's list, and a PR that leaves that list alone.
  list="$(bash "$TRUSTED_AUTHORS_SH" check "$author")" || foreign
  count="$(printf '%s' "$view" | jq -r '.changedFiles // empty' 2>/dev/null)" || count=""
  bash "$TRUSTED_AUTHORS_SH" untouched "$num" "$count" || foreign
  admitted="trusted-author:$list"
  [[ "$author" == app/* ]] && export SESSION_PR_TASK_ID_NO_COMMITS=1
fi

task_id="$(bash "$PR_TASK_ID_SH" "$num" 2>/dev/null)" || task_id=""
task_id="$(printf '%s' "$task_id" | head -n1 | tr -d '[:space:]')"

# §1.6: ownership derives from the task claim.
own="$(bash "$TASK_CLAIM_SH" pr-owner "$num" 2>/dev/null)" || own=""
own="$(printf '%s' "$own" | head -n1 | tr -d '[:space:]')"
case "$own" in
  mine|untracked) emit "$task_id" "$author" "$own" "$head_ref"; exit 0 ;;
  free)
    # T20261217-307599: three shapes of our own PR that the claim PR procedure cannot serve.
    if [ "$admitted" = gh-user ] && [ -n "$task_id" ]; then
      # T20261217-895005: the claim on the head is this clone's, or that of another clone of this machine whose
      # session is over (dead-clone): the claim PRs the owner's removed worktrees left behind.
      kind="$(bash "$CLAIM_TAKEOVER_SH" "$num" "$task_id" "" "$head_sha" --free 2>/dev/null | head -n1 | tr -d '[:space:]')" || kind=""
      case "$kind" in
        this-clone) admitted=claim-only; emit "$task_id" "$author" reclaim "$head_ref"; exit 12 ;;
        dead-clone) admitted=claim-only:dead-clone; emit "$task_id" "$author" reclaim "$head_ref"; exit 12 ;;
      esac
      case "$(bash "$TASK_CLAIM_SH" pr-head-claim "$num" 2>/dev/null | head -n1 | tr -d '[:space:]')" in
        mine)       admitted=claim-in-pr; emit "$task_id" "$author" mine "$head_ref"; exit 0 ;;
        dead-clone) admitted=claim-in-pr:dead-clone; emit "$task_id" "$author" mine "$head_ref"; exit 0 ;;
      esac
      if [ "$(bash "$TASK_CLAIM_SH" pr-parked-docs "$num" 2>/dev/null | head -n1 | tr -d '[:space:]')" = parked-docs ]; then
        admitted=parked-docs-only; emit "$task_id" "$author" untracked "$head_ref"; exit 0
      fi
    fi
    emit "$task_id" "$author" free "$head_ref"; exit 10 ;;
  new)            emit "$task_id" "$author" new "$head_ref"; exit 11 ;;
  owned:?*)
    # The one exception: our own PR whose whole diff takes over the stale claim.
    if [ "$admitted" = gh-user ] && [ -n "$task_id" ] \
      && bash "$CLAIM_TAKEOVER_SH" "$num" "$task_id" "${own#owned:}" "$head_sha" >/dev/null; then
      admitted=claim-takeover
      emit "$task_id" "$author" reclaim "$head_ref"
      exit 12
    fi
    # Our close PR of a task whose holder is a removed clone of this machine (T20261217-307599).
    if [ "$admitted" = gh-user ] && [ -n "$task_id" ] \
      && bash "$CLAIM_TAKEOVER_SH" "$num" "$task_id" "${own#owned:}" "$head_sha" --close >/dev/null; then
      admitted=close-dead-clone
      emit "$task_id" "$author" reclaim "$head_ref"
      exit 12
    fi
    # Our docs PR on a task whose holder is a removed or dead clone of this machine: the claim is left alone
    # (T20261217-895005). Verdict untracked, like a parked docs-only PR; merge it pinned (--match-head).
    if [ "$admitted" = gh-user ] && [ -n "$task_id" ] \
      && bash "$CLAIM_TAKEOVER_SH" "$num" "$task_id" "${own#owned:}" "$head_sha" --docs >/dev/null; then
      admitted=docs-dead-holder
      emit "$task_id" "$author" untracked "$head_ref"
      exit 0
    fi
    # --force-claim (T20261215-137322): the owner names the holder, then the claim is taken
    # over through a claim PR of ours. Nothing is written here.
    if [ "$force" = 1 ] && [ -n "$admitted" ] && [ -n "$task_id" ]; then
      holder="${own#owned:}"
      if [ -z "$typed" ] || [ "$(printf '%s' "$typed" | tr -d '[:space:]')" != "$holder" ]; then
        echo "entry-gate.sh: PR #$num implements $task_id, claimed by '$holder'. To take that claim over, type exactly: --force-claim=$holder" >&2
        emit "$task_id" "$author" "$own" "$head_ref"; exit 23
      fi
      if [ "$admitted" = gh-user ] && bash "$CLAIM_TAKEOVER_SH" "$num" "$task_id" "$holder" "$head_sha" --forced >/dev/null; then
        admitted="claim-takeover:forced"
        emit "$task_id" "$author" reclaim "$head_ref"
        exit 12
      fi
      emit "$task_id" "$author" "$own" "$head_ref"; exit 13
    fi
    emit "$task_id" "$author" "$own" "$head_ref"; exit 21 ;;
  *)              emit "$task_id" "$author" unknown "$head_ref"; exit 22 ;;
esac
