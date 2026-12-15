#!/usr/bin/env bash
# claim-takeover.sh <pr-number> <task-id> <claimant> <head-sha> [--forced] — the one exception to the
# `owned:` verdict (T20261214-375954): a claim takeover PR is the very thing that
# clears the claim it is deferred for. Writes nothing. Run from the clone that
# takes over.
#
#   exit 0  PR <pr-number> may land; exit 1 anything else, any failed read included
#           (stderr says why); the caller keeps `owned:<claimant>`.
#
# All of these must hold:
#   - the PR head is still <head-sha>, the one entry-gate.sh reports;
#   - the PR is the gh user's, targets the default branch and changes exactly one
#     file: dev/TODO/<task-id>[-slug].md, modified (not added, removed, renamed);
#   - against the default branch's copy, the body and every non-claim
#     frontmatter line are byte-identical;
#   - the claim fields hold what a forced takeover writes (_session/README.md):
#     claimed_by = this clone's claimant id, claimed_takeover_from = <claimant>,
#     claimed_session absent, empty or 8 lowercase hex,
#     status In Progress or unchanged, claimed_role interactive|ccxp, scheduled
#     unchanged or a date;
#   - <claimant> holds the task on the default branch and
#     `task_claim.sh reclaimable --exclude-pr <pr-number>` says `reclaimable`.
#
# --forced (T20261215-137322, only entry-gate.sh passes it, after the owner typed the holder
# back): skips ONLY the last check, that <claimant> reads reclaimable. Every other check
# stands: the PR is ours, claim-only, and the holder named is the one on the default branch.
#
# Env (tests): GH_SH, TASK_CLAIM_SH override the sibling scripts.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"
TASK_CLAIM_SH="${TASK_CLAIM_SH:-$HERE/../../_session/task_claim.sh}"

no() { echo "claim-takeover.sh: $1" >&2; exit 1; }

forced=0
if [ "$#" -eq 5 ] && [ "$5" = "--forced" ]; then forced=1; set -- "$1" "$2" "$3" "$4"; fi
[ "$#" -eq 4 ] || no "usage: claim-takeover.sh <pr-number> <task-id> <claimant> <head-sha> [--forced]"
pr="$1" id="$2" claimant="$3" gated="$4"
[[ "$pr" =~ ^[0-9]+$ && "$id" =~ ^T[0-9]+(-[0-9]+)?$ && -n "$claimant" ]] || no "bad arguments"

repo_json="$(bash "$GH_SH" repo view --json nameWithOwner,defaultBranchRef 2>/dev/null)" || no "cannot read the repo"
repo="$(printf '%s' "$repo_json" | jq -r '.nameWithOwner // empty' 2>/dev/null)" || repo=""
branch="$(printf '%s' "$repo_json" | jq -r '.defaultBranchRef.name // empty' 2>/dev/null)" || branch=""
[ -n "$repo" ] && [ -n "$branch" ] || no "cannot read the repo's name and default branch"

me="$(bash "$GH_SH" api user --jq .login 2>/dev/null)" || me=""
view="$(bash "$GH_SH" pr view "$pr" --json author,headRefOid,baseRefName,changedFiles 2>/dev/null)" || no "cannot read PR #$pr"
field() { printf '%s' "$view" | jq -r "$1 // empty" 2>/dev/null; }
[ -n "$me" ] && [ "$(field .author.login)" = "$me" ] || no "PR #$pr is not by the gh user"
[ "$(field .baseRefName)" = "$branch" ] || no "PR #$pr does not target $branch"
[ "$(field .changedFiles)" = 1 ] || no "PR #$pr does not change exactly one file"
sha="$(field .headRefOid)"
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || no "cannot read the head of PR #$pr"
[ "$sha" = "$gated" ] || no "the head of PR #$pr moved while it was gated"

files="$(bash "$GH_SH" api --paginate "repos/$repo/pulls/$pr/files?per_page=100" 2>/dev/null)" || no "cannot list the files of PR #$pr"
path="$(printf '%s' "$files" | jq -rs 'add | if type == "array" and length == 1 and .[0].status == "modified" then .[0].filename else empty end' 2>/dev/null)" || path=""
[[ "$path" =~ ^dev/TODO/$id(-[^/]*)?\.md$ ]] || no "PR #$pr is not a modification of $id's task file alone"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/claim-takeover.XXXXXX")" || no "no temp dir"
trap 'rm -f "$tmp/base" "$tmp/head"; rmdir "$tmp" 2>/dev/null' EXIT
fetch() { # <ref> <out>
  bash "$GH_SH" api -H 'Accept: application/vnd.github.raw+json' \
    "repos/$repo/contents/$(jq -rn --arg p "$path" '$p | split("/") | map(@uri) | join("/")')?ref=$(jq -rn --arg r "$1" '$r | @uri')" > "$2" 2>/dev/null
}
fetch "$branch" "$tmp/base" || no "cannot read $path on $branch"
fetch "$sha" "$tmp/head" || no "cannot read $path on the PR head"

mine="$(bash "$TASK_CLAIM_SH" claimant-id 2>/dev/null)" || mine=""
[ -n "$mine" ] && [ "$mine" != "$claimant" ] || no "this clone has no claimant id of its own"

python3 -I - "$tmp/base" "$tmp/head" "$claimant" "$mine" <<'PY' || no "$path changes more than a takeover of $claimant's claim"
import re, sys

CLAIM = re.compile(rb"^(claimed_by|claimed_role|claimed_session|claimed_takeover_from|status|scheduled):(.*)$")


def need(ok):
    if not ok:
        sys.exit(1)


def split(path):
    with open(path, "rb") as f:
        lines = f.read().split(b"\n")
    need(lines[0] == b"---" and b"---" in lines[1:])
    end = lines.index(b"---", 1)
    fields, other = {}, []
    for i in range(1, end):
        m = CLAIM.match(lines[i])
        if not m:
            other.append(lines[i])
            continue
        key = m.group(1).decode()
        # one line per claim field, and no continuation line under it
        need(key not in fields and not lines[i + 1].startswith((b" ", b"\t")))
        fields[key] = m.group(2).strip()
    return fields, other, lines[end:]


base, base_other, base_body = split(sys.argv[1])
head, head_other, head_body = split(sys.argv[2])
old, mine = sys.argv[3].encode(), sys.argv[4].encode()

need(base_other == head_other and base_body == head_body)
need(b"".join(base.get("claimed_by", b"").split()) == old)
need(head.get("claimed_by") == mine)
need(head.get("claimed_takeover_from") == base.get("claimed_by"))
need(head.get("status") is not None and head["status"] in (b"In Progress", base.get("status")))
need(head.get("claimed_role") == base.get("claimed_role") or head.get("claimed_role") in (b"interactive", b"ccxp"))
need(head.get("scheduled") == base.get("scheduled") or re.fullmatch(rb"\d{4}-\d{2}-\d{2}", head.get("scheduled", b"")))
# claimed_session (T20261215-363036): absent, empty, or the last 8 hex characters of a session id
need(head.get("claimed_session", b"") == b"" or re.fullmatch(rb"[0-9a-f]{8}", head["claimed_session"]))
PY

if [ "$forced" = 1 ]; then exit 0; fi
verdict="$(bash "$TASK_CLAIM_SH" reclaimable "$id" --exclude-pr "$pr")" || no "cannot tell whether $claimant is reclaimable"
[ "$verdict" = reclaimable ] || no "$claimant is not reclaimable"
exit 0
