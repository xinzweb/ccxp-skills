#!/usr/bin/env bash
# reclaim-sweep-pr.sh
#
# ccxp Phase 0.5 (Dead task-claim reclaim sweep): frees task claims left by a
# CC session that died (crash / kill / reboot) before it could release them.
# The peer-mode lock (_session/task_claim.sh, build-pipeline-repo
# T20260611-104067) is heartbeat-free by design, so a claim whose owning
# session died is never released on its own — this sweep is the proactive
# backstop (on-demand reclaim in /task next covers the pick path).
#
# Detects first (read-only, via _session/reclaim_sweep.sh with no --apply) so
# a clean board is a no-op: nothing branched, nothing committed. Only when
# there's something to reclaim does it make a temporary worktree off the fetched
# default branch, apply the sweep there, run the doc-lint guard, commit only what
# the sweep changed, push and open a PR. This clone's checkout, index and files
# are never touched, so nothing of the owner's can end up in the PR
# (T20261230-380895). The claim owner is still judged from this clone, so its own
# claim is never freed.
#
# Run from the repo root. No-op (prints nothing, exits 0) when
# CCXP_PEER_MODE=0 (the old one-session-per-clone global-hold opt-out).
#
# On stdout when it did work: the reclaimed-lines summary (for the caller to
# forward to the configured `dev` Slack channel — a reclaim is never silent) followed by
# the PR URL. Prints nothing when there was nothing to reclaim.
set -euo pipefail

# Resolve sibling scripts relative to this script's own directory — not a
# hardcoded ~/.claude/skills/... path, which only exists under the retired
# symlink-install layout (T20260914-871616). Overridable via SKILLS_ROOT for
# tests (same seam as _taskid/url.sh's TASKID_GH).
SKILLS_ROOT="${SKILLS_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

if [ "${CCXP_PEER_MODE:-1}" == "0" ]; then
  exit 0
fi

base="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
fetched=1
git fetch -q origin "${base#origin/}" 2>/dev/null || fetched=0   # the activity the verdict reads
reclaimed=$(bash "$SKILLS_ROOT/_session/reclaim_sweep.sh" 2>/dev/null || true)
if [ -z "$reclaimed" ]; then
  exit 0
fi

branch_name="chore/reclaim-sweep-$(date +%Y%m%d-%H%M%S)"
tasks="${TASK_CLAIM_DIR:-dev/TODO}"
[ "$fetched" = 1 ] || { echo "reclaim-sweep-pr: cannot fetch $base: nothing was done" >&2; exit 1; }
parent="$(mktemp -d)"
work="$parent/sweep"
remove_work() {
  # no --force: a worktree a failed step left changes in stays, and is named
  if [ -d "$work" ]; then git worktree remove "$work" || echo "reclaim-sweep-pr: left the worktree $work" >&2; fi
  rmdir "$parent" 2>/dev/null || true
}
trap remove_work EXIT
git worktree add -q --no-track -b "$branch_name" "$work" "$base" >&2
TASK_CLAIM_DIR="$work/$tasks" bash "$SKILLS_ROOT/_session/reclaim_sweep.sh" --apply >/dev/null
# Only a claim this clone judged, and still the same one on the default branch: a claim it has
# not seen is not dead just because the default branch carries it.
claim_of() { sed -n 's/^claimed_by:[[:space:]]*//p' | head -1; }
kept=""
while IFS= read -r -d '' changed <&3; do
  [ -n "$changed" ] || continue
  name="${changed##*/}"; name="${name%.md}"
  line="$(printf '%s\n' "$reclaimed" | awk -v n="$name" '$1=="reclaimed" && (n==$2 || index(n, $2 "-")==1) { print; exit }')"
  if [ -n "$line" ] && [ -f "$changed" ] \
    && [ "$(git -C "$work" show "HEAD:$changed" | claim_of)" = "$(claim_of < "$changed")" ]; then
    kept="${kept:+$kept
}$line"
  else
    git -C "$work" checkout -q HEAD -- "$changed"
  fi
done 3< <(git -C "$work" diff -z --name-only)
reclaimed="$kept"
if [ -z "$(git -C "$work" status --porcelain)" ]; then
  # already freed on the default branch, or claimed anew: this clone is behind
  git worktree remove "$work"
  git branch -q -D "$branch_name"
  exit 0
fi
# doc-lint guard, scoped to exactly the files the sweep touched: the shared check-only
# script (never blocks; resolved from this script's own directory, SKILLS_ROOT passed
# through so the test seam holds). It replaces the inline porcelain/awk recipe that
# T20260910-919422 and T20260929-128287 each had to fix in two places.
lint="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lint-changed-md.sh"
pr_url="$(
  cd "$work"
  SKILLS_ROOT="$SKILLS_ROOT" bash "$lint" -- "$tasks/*.md" >&2
  git add -u -- "$tasks" >&2
  git commit -q -m "chore(reclaim): free dead task-claims (ccxp Phase-0 sweep)" -m "$reclaimed" >&2
  bash "${lint%/*}/../../gcpr/scripts/gcpr-prep.sh" prepush --base "${base#origin/}" >&2 || exit 1
  git push -q -u origin HEAD >&2
  gh pr create --fill
)"

echo "$reclaimed"
echo "$pr_url"
