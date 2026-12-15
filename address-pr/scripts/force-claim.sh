#!/usr/bin/env bash
# force-claim.sh — the one script that writes a forced claim takeover for /address-pr
# <n> --force-claim=<holder> (T20261215-137322). The owner typed the holder back; the
# gate said exit 13; this prepares the claim PR and records it. It never pushes, never
# opens a PR and never merges: the caller does, through the normal /address-pr loop.
#
#   force-claim.sh prepare <pr> <holder>
#       Needs entry-gate.sh <pr> --force-claim=<holder> to exit 13 (anything else stops).
#       Needs a clean tree, a clone not behind origin/main, the task file here, and that
#       file's claimed_by equal to <holder> (a stale clone would write a takeover from
#       nobody). Cuts t<id>-claim, takes the claim over by force (the manual-only
#       takeover of _session/README.md, written to ONE file), and commits it as
#         docs(claim): claim T<id> (FORCED takeover from <holder>)
#       stdout: {"branch","task_id","holder","body_file"}; body_file is the claim PR body.
#   force-claim.sh record <pr> <claim-pr-url> <holder>
#       Appends "Claim forced by owner ..., previous holder <holder>, claim PR <url>" to
#       the body of PR <pr> (idempotent: a marker comment names the claim PR).
#
# Exit: 0 ok, 2 usage, 3 refused (gate, tree, clone or task state), 4 a write failed.
# Env (tests): ENTRY_GATE_SH, TASK_CLAIM_SH, GH_SH override the sibling scripts;
# COMMIT_TRAILER is appended to the commit message when set (the attribution line).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENTRY_GATE_SH="${ENTRY_GATE_SH:-$HERE/entry-gate.sh}"
TASK_CLAIM_SH="${TASK_CLAIM_SH:-$HERE/../../_session/task_claim.sh}"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"

usage() { echo "usage: force-claim.sh prepare <pr> <holder> | record <pr> <claim-pr-url> <holder>" >&2; exit 2; }
refuse() { echo "force-claim.sh: $1" >&2; exit 3; }
fail() { echo "force-claim.sh: $1" >&2; exit 4; }

line() { # <pr> <holder> [<claim-pr-url>] -> the sentence recorded on the PRs
  printf 'Claim forced by owner (`/address-pr %s --force-claim`), previous holder %s' "$1" "$2"
  [ -z "${3:-}" ] || printf ', claim PR %s' "$3"
  printf '.'
}

prepare() {
  local pr="${1:-}" holder="${2:-}" gate rc id verdict root file cur raw br body msg out prev
  [[ "$pr" =~ ^[0-9]+$ ]] && [ -n "$holder" ] || usage
  gate="$(bash "$ENTRY_GATE_SH" "$pr" "--force-claim=$holder" 2>/dev/null)"; rc=$?
  [ "$rc" -eq 13 ] || refuse "the entry gate does not say 'take the claim over first' for PR #$pr (exit $rc)"
  id="$(printf '%s' "$gate" | jq -r '.task_id // empty' 2>/dev/null)" || id=""
  verdict="$(printf '%s' "$gate" | jq -r '.verdict // empty' 2>/dev/null)" || verdict=""
  [[ "$id" =~ ^T[0-9]+(-[0-9]+)?$ ]] || refuse "the gate names no task for PR #$pr"
  [ "$verdict" = "owned:$(printf '%s' "$holder" | tr -d '[:space:]')" ] || refuse "the gate's holder ($verdict) is not the one typed"
  holder="$(printf '%s' "$holder" | tr -d '[:space:]')"

  root="$(git rev-parse --show-toplevel 2>/dev/null)" || refuse "not a git repository"
  cd "$root" || exit 3
  [ -z "$(git status --porcelain --untracked-files=no)" ] || refuse "the working tree is not clean"
  if git rev-parse --verify -q origin/main >/dev/null 2>&1; then
    git fetch -q origin main 2>/dev/null || refuse "cannot fetch origin/main to check that this clone is fresh"
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] \
      || refuse "HEAD is not origin/main (behind or with local commits): start from a fresh main, the claim PR must be only the claim"
  fi
  file="$(ls dev/TODO/"$id"-*.md dev/TODO/"$id".md 2>/dev/null | head -1)"
  [ -n "$file" ] || refuse "no task file for $id in this clone"
  raw="$(bash "$TASK_CLAIM_SH" read "$id" 2>/dev/null | cut -f2)"
  cur="$(printf '%s' "$raw" | tr -d '[:space:]')"
  [ "$cur" = "$holder" ] || refuse "this clone's $id has claimed_by '$cur', not the holder '$holder' (stale clone?)"
  br="$(printf 't%s-claim' "${id#T}")"
  git rev-parse --verify -q "refs/heads/$br" >/dev/null 2>&1 && refuse "branch $br already exists"

  prev="$(git symbolic-ref -q --short HEAD 2>/dev/null || git rev-parse HEAD)"   # the branch, or the commit when detached
  git checkout -q -b "$br" || fail "cannot create branch $br"
  # Any failure from here on puts the clone back: the file, the branch, the old checkout.
  # (the tree was clean when we started, so a hard reset only drops what this script wrote)
  undo() { git reset -q --hard HEAD 2>/dev/null; git checkout -q "$prev" 2>/dev/null; git branch -q -D "$br" 2>/dev/null; fail "$1"; }
  out="$(bash "$TASK_CLAIM_SH" acquire "$id" --force 2>/dev/null)" || undo "the forced takeover failed"
  # The takeover names the old claim as it is written (it may hold a space); compare without whitespace.
  [ "$(printf '%s' "${out#taken-over:}" | tr -d '[:space:]')" = "$holder" ] && [ "${out#taken-over:}" != "$out" ] \
    || undo "unexpected takeover result '$out'"
  [ "$(git diff --name-only)" = "$file" ] || undo "the takeover changed more than $file"
  msg="docs(claim): claim $id (FORCED takeover from $raw)

$(line "$pr" "$raw")${COMMIT_TRAILER:+

$COMMIT_TRAILER}"
  git add -- "$file" && git commit -q -m "$msg" -- "$file" || undo "commit failed"

  body="$(mktemp "${TMPDIR:-/tmp}/force-claim-body.XXXXXX")" || fail "no temp file"
  {
    line "$pr" "$raw"; printf '\n\n'
    printf 'Takes over %s for PR #%s. The diff is the claim fields of the task file only (a forced takeover); independent review, required checks and the hard gate apply as for any claim PR.\n\n' "$id" "$pr"
    printf '🤖 Generated with [Claude Code](https://claude.com/claude-code)\n'
  } > "$body"
  jq -cn --arg b "$br" --arg t "$id" --arg h "$raw" --arg f "$body" '{branch: $b, task_id: $t, holder: $h, body_file: $f}'
}

record() {
  local pr="${1:-}" url="${2:-}" holder="${3:-}" cur marker tmp
  [[ "$pr" =~ ^[0-9]+$ ]] && [[ "$url" =~ ^https?://[^[:space:]]+/pull/[0-9]+$ ]] && [ -n "$holder" ] || usage
  marker="<!-- force-claim: $url -->"
  cur="$(bash "$GH_SH" pr view "$pr" --json body --jq '.body // ""' 2>/dev/null)" || fail "cannot read PR #$pr"
  case "$cur" in *"$marker"*) exit 0 ;; esac
  tmp="$(mktemp "${TMPDIR:-/tmp}/force-claim-pr.XXXXXX")" || fail "no temp file"
  { printf '%s\n\n' "$cur"; printf '%s\n%s\n' "$marker" "$(line "$pr" "$holder" "$url")"; } > "$tmp"
  bash "$GH_SH" pr edit "$pr" --body-file "$tmp" >/dev/null 2>&1 || fail "cannot edit the body of PR #$pr"
}

main() {
  local verb="${1:-}"; [ $# -eq 0 ] || shift
  case "$verb" in
    prepare) prepare "$@" ;;
    record) record "$@" ;;
    *) usage ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  main "$@"
fi
