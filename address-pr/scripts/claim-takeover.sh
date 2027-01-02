#!/usr/bin/env bash
# claim-takeover.sh <pr-number> <task-id> <claimant> <head-sha> [--forced|--free|--close|--docs|--proof] — the
# exceptions to the entry gate's `owned:` and `free` verdicts (T20261214-375954, T20261217-307599):
# a claim takeover PR is the very thing that clears the claim it is deferred for. Writes nothing.
# Run from the clone that takes over.
#
#   exit 0  PR <pr-number> may land; exit 1 anything else, any failed read included
#           (stderr says why); the caller keeps `owned:<claimant>`.
#
# All of these must hold:
#   - the PR head is still <head-sha>, the one entry-gate.sh reports;
#   - the PR is the gh user's, targets the default branch and changes exactly one
#     file: dev/TODO/<task-id>[-slug].md, modified (not added, removed, renamed);
#   - against the copy at the commit the PR was cut from (merge base with the default branch), the body
#     and every non-claim frontmatter line are byte-identical;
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
# --free (T20261217-307599, entry-gate.sh, verdict `free`): <claimant> is "". A claim-only PR on a task
# nobody holds. Same shape checks, with: base claimed_by empty or `none` and base status Open, Design or
# In Progress; head claimed_by = this clone, claimed_takeover_from absent or empty, status In Progress or
# Design. No reclaimable test: there is nothing to reclaim.
#
# --close (T20261217-307599, entry-gate.sh, verdict `owned:`): the PR is our close of the task: exactly its
# move from dev/TODO to dev/JOURNAL (one rename, or one removed plus one added file), the journal copy has
# status Done and every claim field empty or absent (body free). <claimant> is the holder on the default
# branch, of the form cc1-<this machine's id>:<hash>, and reads reclaimable (a removed clone at once, for a
# base status In Progress or Review; else the stale window). No other open PR may name the task id. The
# base-branch checks stand.
#
# T20261217-895005 (the real shapes of the stuck PRs, written by clones that were later removed):
#   --free     the head claim may also be that of another clone of THIS machine whose session is over
#              (task_claim.sh host-state: gone or dead). Prints `this-clone` or `dead-clone` on
#              stdout so the gate can name the rule. A live clone, another machine, a human name: refused.
#   --close    the diff may also carry dev/TODO/queue.md (modified; only removed lines, each naming the
#              task) and dev/EPICS/*.md (modified; every changed line names the task): what
#              close-move.sh and the queue strike write besides the move. Nothing else.
#   --docs     <claimant> is the holder on the default branch (a clone of this machine that reads
#              reclaimable, as for --close, and no other open PR names the task). The PR leaves the claim alone: the task file, if changed, keeps
#              its whole frontmatter byte for byte (the body may change), and every other changed file is a
#              doc (task_claim.sh is-doc-path), never under dev/TODO, dev/PARKING or a SKILL.md.
#
# --proof (T20270101-109628, review-state.sh): <task-id> and <claimant> are "", both read from the diff. Exit 0
# means the PR may merge WITHOUT a review agent, and prints `claim <id>` or `release <id>`. All of:
#   - ours, on the default branch, head still <head-sha>, exactly ONE commit with one parent (a rebase merge
#     replays every commit) and exactly one file: dev/TODO/<id>[-slug].md, modified, mode 100644 before and after;
#   - body and every non-claim frontmatter line byte-identical; each changed claim line is exactly `key: value`
#     or `key:` with a plain value, and the line after it is another key or the closing `---`;
#   - claim: nobody holds it on the default branch; claimed_by = this clone, status In Progress or Design;
#   - release: this clone holds it; every claim field empty, status unchanged or In Progress -> Open,
#     scheduled unchanged;
#   - claimed_takeover_from unchanged. Another holder's claim, a takeover, anything else: exit 1, usual review.
#
# Env (tests): GH_SH, TASK_CLAIM_SH override the sibling scripts.

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-gh}"
TASK_CLAIM_SH="${TASK_CLAIM_SH:-$HERE/../../_session/task_claim.sh}"

no() { echo "claim-takeover.sh: $1" >&2; exit 1; }

usage="usage: claim-takeover.sh <pr-number> <task-id> <claimant> <head-sha> [--forced|--free|--close|--docs|--proof]"
mode=takeover
if [ "$#" -eq 5 ]; then
  case "$5" in --forced) mode=forced ;; --free) mode=free ;; --close) mode=close ;; --docs) mode=docs ;; --proof) mode=proof ;; *) no "$usage" ;; esac
  set -- "$1" "$2" "$3" "$4"
fi
[ "$#" -eq 4 ] || no "$usage"
pr="$1" id="$2" claimant="$3" gated="$4"
[[ "$pr" =~ ^[0-9]+$ ]] || no "bad arguments"
if [ "$mode" = proof ]; then
  [ -z "$id$claimant" ] || no "bad arguments"
else
  [[ "$id" =~ ^T[0-9]+(-[0-9]+)?$ ]] || no "bad arguments"
  if [ "$mode" = free ]; then [ -z "$claimant" ] || no "bad arguments"; else [ -n "$claimant" ] || no "bad arguments"; fi
fi

repo_json="$("$GH_SH" repo view --json nameWithOwner,defaultBranchRef 2>/dev/null)" || no "cannot read the repo"
repo="$(printf '%s' "$repo_json" | jq -r '.nameWithOwner // empty' 2>/dev/null)" || repo=""
branch="$(printf '%s' "$repo_json" | jq -r '.defaultBranchRef.name // empty' 2>/dev/null)" || branch=""
[ -n "$repo" ] && [ -n "$branch" ] || no "cannot read the repo's name and default branch"

me="$("$GH_SH" api user --jq .login 2>/dev/null)" || me=""
view="$("$GH_SH" pr view "$pr" --json author,headRefOid,baseRefName,changedFiles 2>/dev/null)" || no "cannot read PR #$pr"
field() { printf '%s' "$view" | jq -r "$1 // empty" 2>/dev/null; }
[ -n "$me" ] && [ "$(field .author.login)" = "$me" ] || no "PR #$pr is not by the gh user"
[ "$(field .baseRefName)" = "$branch" ] || no "PR #$pr does not target $branch"
if [ "$mode" = close ]; then
  [[ "$(field .changedFiles)" =~ ^[1-9]$ ]] || no "PR #$pr is not a move of a task file with a few bookkeeping files"
elif [ "$mode" = docs ]; then
  [[ "$(field .changedFiles)" =~ ^[0-9]+$ && "$(field .changedFiles)" -ge 1 ]] || no "PR #$pr changes no file"
else
  [ "$(field .changedFiles)" = 1 ] || no "PR #$pr does not change exactly one file"
fi
sha="$(field .headRefOid)"
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || no "cannot read the head of PR #$pr"
[ "$sha" = "$gated" ] || no "the head of PR #$pr moved while it was gated"

files="$("$GH_SH" api --paginate "repos/$repo/pulls/$pr/files?per_page=100" 2>/dev/null)" || no "cannot list the files of PR #$pr"
# one array; its length must be what the PR says it changes (a short list is unreadable, not smaller)
files="$(printf '%s' "$files" | jq -cs 'add | if type == "array" then . else empty end' 2>/dev/null)" || files=""
[ -n "$files" ] || no "cannot list the files of PR #$pr"
[ "$(printf '%s' "$files" | jq 'length')" = "$(field .changedFiles)" ] || no "the file list of PR #$pr is incomplete"
if [ "$mode" = close ] || [ "$mode" = docs ]; then
  # prints "<old>\t<new>" (close: the move; docs: the task file, twice, or empty) after checking the other files
  moved="$(printf '%s' "$files" | python3 -I -c '
import json, re, sys
mode, tid = sys.argv[1], sys.argv[2]
files = json.load(sys.stdin)
for f in files:
    for k in ("filename", "previous_filename"):
        if any(ord(c) < 32 or ord(c) == 127 for c in (f.get(k) or "")):
            sys.exit(1)
todo = re.compile(r"^dev/TODO/" + re.escape(tid) + r"(-[^/]*)?\.md$")
journal = re.compile(r"^dev/JOURNAL/[0-9]{4}-[0-9]{2}-[0-9]{2}-" + re.escape(tid) + r"(-[^/]*)?\.md$")
epic = re.compile(r"^dev/EPICS/(?!(SKILL|CLAUDE|AGENTS)\.md$)[^/]+\.md$")
rest, task = [], []
for f in files:
    name, st, patch = f.get("filename", ""), f.get("status"), f.get("patch")
    if mode == "close" and name == "dev/TODO/queue.md":
        # the queue strike: removed lines only, each naming the task
        ok = st == "modified" and isinstance(patch, str)
        for l in (patch.split("\n") if ok else []):
            if l.startswith(("@@", " ", "\\")) or l == "":
                continue
            if not re.match(r"^-- \[" + re.escape(tid) + r"\]\(", l):
                ok = False
        if not ok:
            sys.exit(1)
    elif mode == "close" and epic.match(name):
        # epic-links sync: the member line of this task and nothing else
        ok = st == "modified" and isinstance(patch, str)
        for l in (patch.split("\n") if ok else []):
            if l.startswith(("@@", " ", "\\")) or l == "":
                continue
            if not re.match(r"^[+-]- (\[)?" + re.escape(tid) + r"\b", l):
                ok = False
        if not ok:
            sys.exit(1)
    elif mode == "docs" and todo.match(name):
        if st != "modified":
            sys.exit(1)
        task.append(name)
    else:
        rest.append(f)
if mode == "docs":
    if len(task) > 1:
        sys.exit(1)
    for f in rest:
        if f.get("status") not in ("added", "modified") or f.get("previous_filename"):
            sys.exit(1)
        print("DOC\t" + f["filename"])
    print("TASK\t" + (task[0] if task else ""))
    sys.exit(0)
if len(rest) == 1 and rest[0].get("status") == "renamed":
    print(rest[0]["previous_filename"] + "\t" + rest[0]["filename"])
elif len(rest) == 2 and sorted(f.get("status") for f in rest) == ["added", "removed"]:
    rm = [f for f in rest if f["status"] == "removed"][0]["filename"]
    ad = [f for f in rest if f["status"] == "added"][0]["filename"]
    print(rm + "\t" + ad)
else:
    sys.exit(1)
' "$mode" "$id" 2>/dev/null)" || no "PR #$pr changes more than the move of $id's task file to the journal (queue strike and epic link lines aside)"
  if [ "$mode" = close ]; then
    path="${moved%%$'\t'*}"; newpath="${moved#*$'\t'}"
    [[ "$path" =~ ^dev/TODO/$id(-[^/]*)?\.md$ && "$newpath" =~ ^dev/JOURNAL/[0-9]{4}-[0-9]{2}-[0-9]{2}-$id(-[^/]*)?\.md$ ]] \
      || no "PR #$pr is not the move of $id's task file to the journal alone"
  else
    path="$(printf '%s\n' "$moved" | sed -n 's/^TASK\t//p')"
    [ -n "$path" ] || no "PR #$pr does not change the task file of $id: the holder cannot be read from it"
    newpath="$path"
    # every other changed file must be a doc the gate never executes or reads
    while IFS=$'\t' read -r kind d; do
      [ "$kind" = DOC ] || continue
      case "$d" in dev/TODO/*|dev/PARKING/*) no "PR #$pr changes $d: not a doc" ;; esac
      bash "$TASK_CLAIM_SH" is-doc-path "$d" </dev/null || no "PR #$pr changes $d: not a doc"
    done <<<"$moved"
  fi
else
  path="$(printf '%s' "$files" | jq -r 'if length == 1 and .[0].status == "modified" then .[0].filename else empty end' 2>/dev/null)" || path=""
  if [ "$mode" = proof ]; then
    [[ "$path" =~ ^dev/TODO/(T[0-9]+(-[0-9]+)?)(-[^/]*)?\.md$ && "$path" != *[[:cntrl:]]* ]] \
      || no "PR #$pr is not a modification of one task file in dev/TODO"
    id="${BASH_REMATCH[1]}"
  fi
  [[ "$path" =~ ^dev/TODO/$id(-[^/]*)?\.md$ ]] || no "PR #$pr is not a modification of $id's task file alone"
  newpath="$path"
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/claim-takeover.XXXXXX")" || no "no temp dir"
trap 'rm -f "$tmp/base" "$tmp/head" "$tmp/mbase" "$tmp/direction"; rmdir "$tmp" 2>/dev/null' EXIT
fetch() { # <ref> <path> <out>
  "$GH_SH" api -H 'Accept: application/vnd.github.raw+json' \
    "repos/$repo/contents/$(jq -rn --arg p "$2" '$p | split("/") | map(@uri) | join("/")')?ref=$(jq -rn --arg r "$1" '$r | @uri')" > "$3" 2>/dev/null
}
fetch "$branch" "$path" "$tmp/base" || no "cannot read $path on $branch"
fetch "$sha" "$newpath" "$tmp/head" || no "cannot read $newpath on the PR head"
# What the PR itself changes is head against the commit it was cut from (T20261217-895005): the default
# branch may have moved on in a line the PR never touched (a re-quoted `source:`), which is no change of the
# PR's. The claim facts stay those of the default branch tip.
# The git mode of dev/TODO/<name> at a commit, walked tree by tree: the file list and the raw contents say
# nothing about a mode change or a symlink.
mode_of() { # <commit-sha> <name>
  local tree="$1" part
  for part in dev TODO; do
    tree="$("$GH_SH" api "repos/$repo/git/trees/$tree" 2>/dev/null \
      | jq -r --arg p "$part" '.tree[] | select(.path == $p and .type == "tree") | .sha' 2>/dev/null)" || return 1
    [[ "$tree" =~ ^[0-9a-f]{40}$ ]] || return 1
  done
  "$GH_SH" api "repos/$repo/git/trees/$tree" 2>/dev/null \
    | jq -r --arg p "$2" '.tree[] | select(.path == $p and .type == "blob") | .mode' 2>/dev/null
}
if [ "$mode" = close ]; then
  cp "$tmp/base" "$tmp/mbase"
elif [ "$mode" = proof ]; then
  # What a rebase merge puts on the default branch is each commit of the PR, so the proof takes one commit
  # with one parent, the merge base: then parent -> head is all of it.
  cmp="$("$GH_SH" api "repos/$repo/compare/$(jq -rn --arg r "$branch" '$r | @uri')...$sha" 2>/dev/null)" || cmp=""
  mb="$(printf '%s' "$cmp" | jq -r --arg s "$sha" 'if .total_commits == 1 and (.commits | length) == 1
    and .commits[0].sha == $s and (.commits[0].parents | length) == 1
    and .commits[0].parents[0].sha == .merge_base_commit.sha then .merge_base_commit.sha else empty end' 2>/dev/null)" || mb=""
  [[ "$mb" =~ ^[0-9a-f]{40}$ ]] || no "PR #$pr is not exactly one commit on the commit it was cut from"
  # the PR's file list follows the PR, not <head-sha>: the commit's own list has to say the same
  printf '%s' "$cmp" | jq -e --arg p "$path" '[.files[]? | [.filename, .status]] == [[$p, "modified"]]' >/dev/null 2>&1 \
    || no "the commit of PR #$pr changes more than $path"
  for ref in "$mb" "$sha"; do
    m="$(mode_of "$ref" "${path##*/}")" || m=""
    [ "$m" = 100644 ] || no "$path is not a plain file of mode 100644 before and after"
  done
  fetch "$mb" "$path" "$tmp/mbase" || no "cannot read $path where PR #$pr was cut from"
else
  mb="$("$GH_SH" api "repos/$repo/compare/$(jq -rn --arg r "$branch" '$r | @uri')...$sha" --jq '.merge_base_commit.sha' 2>/dev/null)" || mb=""
  mb="$(printf '%s' "$mb" | head -n1 | tr -d '[:space:]')"
  [[ "$mb" =~ ^[0-9a-f]{40}$ ]] || no "cannot find the commit PR #$pr was cut from"
  fetch "$mb" "$path" "$tmp/mbase" || no "cannot read $path where PR #$pr was cut from"
fi

mine="$(bash "$TASK_CLAIM_SH" claimant-id 2>/dev/null)" || mine=""
[ -n "$mine" ] && [ "$mine" != "$claimant" ] || no "this clone has no claimant id of its own"
if [ "$mode" = close ] || [ "$mode" = docs ]; then
  # the holder must be a clone of THIS machine (the machine id is the first half of both ids)
  [[ "$claimant" =~ ^cc1-[0-9a-f]{8}:[0-9a-f]{16}$ && "${claimant%%:*}" = "${mine%%:*}" ]] \
    || no "$claimant is not a clone of this machine"
fi

kind=this-clone
if [ "$mode" = free ]; then
  # T20261217-895005: the head's claim may be that of another clone of this machine whose session is over
  # (it wrote the claim PR, then its clone was removed). The first frontmatter fence only; a live clone,
  # another machine and a human name stay refused by the python check below (it still wants `mine`).
  hc="$(awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm && index($0, "claimed_by:") == 1 {sub(/^claimed_by:/, ""); gsub(/[ \t\r]/, ""); print; exit}' "$tmp/head")"
  hs="$(awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm && index($0, "claimed_session:") == 1 {sub(/^claimed_session:/, ""); gsub(/[ \t\r]/, ""); print; exit}' "$tmp/head")"
  if [ -n "$hc" ] && [ "$hc" != "$mine" ] && [[ "$hc" =~ ^cc1-[0-9a-f]{8}:[0-9a-f]{16}$ && "${hc%%:*}" = "${mine%%:*}" ]]; then
    case "$(bash "$TASK_CLAIM_SH" host-state "$hc" "$hs" 2>/dev/null)" in
      gone|dead) mine="$hc"; kind=dead-clone ;;
    esac
  fi
fi

if [ "$mode" = proof ]; then why="$path changes more than this clone's claim or release of it"; else why="$path changes more than a takeover of $claimant's claim"; fi
python3 -I - "$tmp/base" "$tmp/head" "$claimant" "$mine" "$mode" "$tmp/mbase" > "$tmp/direction" <<'PY' || no "$why"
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


base, _, _ = split(sys.argv[1])
_, base_other, base_body = split(sys.argv[6])   # the commit the PR was cut from
head, head_other, head_body = split(sys.argv[2])
old, mine, mode = sys.argv[3].encode(), sys.argv[4].encode(), sys.argv[5]

if mode in ("close", "docs"):
    # reclaimable takes a removed clone in any status (T20261219-379897); these two stay with active tasks
    need(re.match(rb"(In Progress|Review)( |$)", base.get("status", b"").strip(b"\"'")))

if mode == "docs":
    # the claim stays as it is: the whole frontmatter is byte for byte that of the commit the PR was cut from
    need(b"".join(base.get("claimed_by", b"").split()) == old)
    with open(sys.argv[6], "rb") as fb, open(sys.argv[2], "rb") as fh:
        bl, hl = fb.read().split(b"\n"), fh.read().split(b"\n")
    need(bl[: bl.index(b"---", 1) + 1] == hl[: hl.index(b"---", 1) + 1])
    sys.exit(0)

if mode == "close":
    # the journal copy: Done, and no claim field left; the rest of the file is the closer's
    need(b"".join(base.get("claimed_by", b"").split()) == old)
    need(head.get("status") == b"Done")
    for k in ("claimed_by", "claimed_role", "claimed_session", "claimed_takeover_from"):
        need(head.get(k, b"") == b"")
    sys.exit(0)

need(base_other == head_other and base_body == head_body)
if mode == "proof":
    parent, _, _ = split(sys.argv[6])
    keys = ("claimed_by", "claimed_role", "claimed_session", "status", "scheduled")
    with open(sys.argv[6], "rb") as fp, open(sys.argv[2], "rb") as fh:
        sides = [f.read().split(b"\n") for f in (fp, fh)]
    plain = {
        "claimed_by": rb"(cc1-[0-9a-f]{8}:[0-9a-f]{16})?",
        "claimed_role": rb"(interactive|ccxp)?",
        "claimed_session": rb"([0-9a-f]{8})?",
        "status": rb"Open|Design|In Progress|Review",
        "scheduled": rb"[0-9]{4}-[0-9]{2}-[0-9]{2}",
    }
    raw, place, total = [{}, {}], [{}, {}], [0, 0]
    for side, lines in enumerate(sides):
        others = 0
        for i in range(1, lines.index(b"---", 1)):
            m = CLAIM.match(lines[i])
            if m:
                raw[side][m.group(1).decode()] = (lines[i], lines[i + 1])
                place[side][m.group(1).decode()] = others
            else:
                others += 1
        total[side] = others
    # a claim line that stays keeps its place: moved, it could cut another field's list or block in two
    need(all(place[1].get(k, at) == at for k, at in place[0].items()))
    # a new one goes just above the closing fence, as claim-pr.sh writes it: nowhere inside a quoted value
    need(all(at == total[1] for k, at in place[1].items() if k not in place[0]))
    need(raw[0].get("claimed_takeover_from", (None,))[0] == raw[1].get("claimed_takeover_from", (None,))[0])
    for k in keys:
        old, new = raw[0].get(k), raw[1].get(k)   # (the line, the line under it)
        if old == new:
            continue
        if (old and old[0]) != (new and new[0]):
            # a changed line is plain on the new side; only a claim field may be dropped
            need(new is not None or k.startswith("claimed_"))
            if new is not None:
                m = re.fullmatch(k.encode() + rb":(?: (.*))?", new[0])
                need(m and m.group(1) != b"" and re.fullmatch(plain[k], m.group(1) or b""))
        # changed or moved: nothing hangs under it, on either side
        for hit in (old, new):
            if hit:
                need(re.match(rb"---$|[A-Za-z_][A-Za-z0-9_-]*:( |$)", hit[1]))
    was, now = parent.get("status"), head.get("status")
    need(was is not None and now is not None and re.match(rb"(Open|Design|In Progress|Review)( |$)", was))
    nobody = (b"", b"none")
    holds = [d.get("claimed_by", b"") for d in (base, parent, head)]
    if holds[0] in nobody and holds[1] in nobody and holds[2] == mine:
        need(parent.get("claimed_takeover_from", b"") == b"")
        need(was in (b"Open", b"Design", b"In Progress") and now in (b"In Progress", b"Design"))
        print("claim")
    else:
        need(holds == [mine, mine, b""])
        need(head.get("claimed_role", b"") == b"" and head.get("claimed_session", b"") == b"")
        need(now == was or (was, now) == (b"In Progress", b"Open"))
        need(head.get("scheduled") == parent.get("scheduled"))
        print("release")
    sys.exit(0)
if mode == "free":
    need(b"".join(base.get("claimed_by", b"").split()) in (b"", b"none"))
    need(base.get("status") in (b"Open", b"Design", b"In Progress"))
    need(head.get("claimed_by") == mine)
    need(head.get("claimed_takeover_from", b"") == b"")
    need(head.get("status") in (b"In Progress", b"Design"))
else:
    need(b"".join(base.get("claimed_by", b"").split()) == old)
    need(head.get("claimed_by") == mine)
    need(head.get("claimed_takeover_from") == base.get("claimed_by"))
    need(head.get("status") is not None and head["status"] in (b"In Progress", base.get("status")))
need(head.get("claimed_role") == base.get("claimed_role") or head.get("claimed_role") in (b"interactive", b"ccxp"))
need(head.get("scheduled") == base.get("scheduled") or re.fullmatch(rb"\d{4}-\d{2}-\d{2}", head.get("scheduled", b"")))
# claimed_session (T20261215-363036): absent, empty, or the last 8 hex characters of a session id
need(head.get("claimed_session", b"") == b"" or re.fullmatch(rb"[0-9a-f]{8}", head["claimed_session"]))
PY

case "$mode" in forced) exit 0 ;; free) echo "$kind"; exit 0 ;; proof) echo "$(cat "$tmp/direction") $id"; exit 0 ;; esac
if [ "$mode" = close ] || [ "$mode" = docs ]; then
  # the work behind the close (or the docs) may still be in flight: no other open PR may name the task
  prs="$("$GH_SH" pr list --state open --limit 200 --json number,headRefName,title,body 2>/dev/null)" || no "cannot list the open PRs"
  busy="$(printf '%s' "$prs" | jq -r --argjson n "$pr" --arg id "$id" 'if type == "array" and length < 200
    then [.[] | select(.number != $n) | select(([.headRefName, .title, .body] | map(. // "" | ascii_downcase) | join("\n")) | contains($id | ascii_downcase))] | length
    else "bad" end' 2>/dev/null)" || busy="bad"
  [ "$busy" = 0 ] || no "another open PR names $id (or the list is unreadable): the work may be in flight"
fi
verdict="$(bash "$TASK_CLAIM_SH" reclaimable "$id" --exclude-pr "$pr")" || no "cannot tell whether $claimant is reclaimable"
[ "$verdict" = reclaimable ] || no "$claimant is not reclaimable"
exit 0
