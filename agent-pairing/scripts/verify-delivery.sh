#!/usr/bin/env bash
# verify-delivery.sh: read-only delivery check the dispatcher runs on a job report before it relays "done"
# (T20261218-276338, design T20261218-385153: option B).
#
#   verify-delivery.sh [--job <n>] [--repo <owner/repo>] [--clone <dir>] [--tmp-root <dir>]
#                      [--ledger-file <f>] [--shared-clone <dir>]... [--expect-merged] [--require-delivery] <report-file>
#   verify-delivery.sh --accept-only --job <n> [--dir <d>] [--answer <id>=yes|no]... [<result-file>]
#
# Acceptance checks (T20261223-204860): a job with checks bound (`ledger.sh checks bind`) also gets them run here
# (acceptance.py): one `check <id>: pass|FAIL|unclear` line each and a total; unclear is never a pass. --dir (default
# --clone) is where they run when the checks file names no folder. --accept-only skips the delivery checks (local jobs).
#
# The report is untrusted data: it is only searched for ids by strict pattern (PR numbers, 40-hex shas,
# T<8 digits>-<6 digits> task ids); nothing in it is executed, and no report text is echoed. Every value that
# reaches gh or git matched a pattern first.
#
# Checks (each prints one line; a check that cannot be run prints `unverified:`):
#   ledger   --job <n>: the ledger row is no longer `running` (ledger.sh show --all, read-only; `ledger.sh finish` drops the row;
#            a missing or unreadable ledger is `unverified`)
#   clones   --job <n>: no <tmp-root>/job<n>-* clone or worktree is left behind (default tmp root /tmp), and no
#            worktree of --clone registered under <tmp-root>/job<n>-* (a registration whose directory is gone is FAIL too)
#   shared   each --shared-clone <dir> (the clones the job prompt names): `git status --porcelain` empty is verified,
#            any output is FAIL (stray writes; only the count of lines is printed, never file names from the report)
#   PR       each PR number: state MERGED and its merge commit is on origin/main of --clone (default .);
#            CLOSED unmerged is FAIL; OPEN is `unverified` (FAIL with --expect-merged)
#   branch   the PR head branch is gone from origin, and no other open PR comes from it
#   sha      each 40-hex sha is a commit on origin/main
#   claim    each task id found in dev/JOURNAL at origin/main: status Done, claimed_by empty, `## Closed (`
#            present (the checks of drive/scripts/verify-close.sh, read from origin/main); a task still in
#            dev/TODO is `unverified` (open work may hold a claim); a claim on a journaled task is FAIL
#   queue    each task id still in dev/TODO at origin/main: a line naming it in dev/TODO/queue.md is verified, none is
#            `unverified` (a filed task that was never queued); an unreadable queue is `unverified`
#   duplicate each task id still in dev/TODO: another open task whose file-name words share at least 3 words and
#            at least 75% of the shorter title is `unverified` (a possible duplicate; the words are heuristic, so a
#            person decides); none found is verified
#   report   credential-like text: FAIL, nothing else checked; instruction-like text: `unverified`, ignored
#   delivery the report's DELIVERY block (below): absent or malformed is `unverified` (FAIL with --require-delivery);
#            the job's own `tests:` counts with failures are FAIL; non-empty `leftovers:` and `unknown:` are `unverified`
#
# DELIVERY block: a line `DELIVERY` alone, then `key: value` lines up to the first blank line (the last such block wins).
# Keys, each at most once: prs, merge-shas, files, commands, tests, leftovers, unknown. `UNKNOWN` and `none` are allowed
# values; `tests:` reads `<command>: <N> pass[, <M> fail]`. The block only names what to check; it never replaces a check
# (a job fills it from belief). Contract text for jobs: agent-pairing/job-prompt.md, "The DELIVERY block".
#
# stdout: `verified: <what>` / `unverified: <what>` / `FAIL: <what>` lines, then a `summary:` line.
# Exit: 0 no FAIL (unverified lines may exist), 1 at least one FAIL, 2 usage or unreadable report,
#       3 no FAIL but an acceptance check is unclear (only for a job with checks bound).
# Writes nothing, needs no secret (gh and git reads only).

# Reuse the lessons store's instruction filter (job output is untrusted data).
# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../hud/scripts/lessons.sh"

_vd_ok=0 _vd_unv=0 _vd_fail=0

vd-say() { # <verified|unverified|FAIL> <text>
  case "$1" in
    verified) _vd_ok=$((_vd_ok + 1)) ;;
    unverified) _vd_unv=$((_vd_unv + 1)) ;;
    FAIL) _vd_fail=$((_vd_fail + 1)) ;;
  esac
  printf '%s: %s\n' "$1" "$2"
}

# Credential-like text in the report: token prefixes, bearer headers, key=value secrets.
vd-credential-like() {
  grep -Eiq '(gh[pousr]_|github_pat_|glpat-|xox[abprs]-|AKIA|AIza|npm_)[A-Za-z0-9_-]{8,}|\bsk-[A-Za-z0-9_-]{16,}|bearer[ ]+[A-Za-z0-9+/_=.-]{20,}|(token|passw(or)?d|secret|api[_-]?key)[A-Za-z_]*["'"'"']?[ ]*[:=][ ]*["'"'"']?[A-Za-z0-9+/_=.-]{8,}|-----BEGIN [A-Z ]*PRIVATE KEY' "$1"
}

vd-on-main() { # <clone> <sha> -> 0 when the commit is an ancestor of origin/main
  git -C "$1" cat-file -e "$2^{commit}" 2>/dev/null &&
    git -C "$1" merge-base --is-ancestor "$2" origin/main 2>/dev/null
}

vd-gh() { # gh run from the clone (so it resolves that repo), with the optional --repo
  if [[ -n "${_vd_repo:-}" ]]; then (cd "$_vd_clone" && gh "$@" --repo "$_vd_repo"); else (cd "$_vd_clone" && gh "$@"); fi
}

vd-check-ledger() { # <job> <ledger-file>
  local job="$1" lf="$2" here json
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if ! json=$(CCXP_LEDGER_FILE="$lf" bash "$here/../../hud/scripts/ledger.sh" show --all 2>/dev/null) || [[ -z "$json" ]]; then
    vd-say unverified "ledger row $job (ledger unreadable)"; return
  fi
  if ! printf '%s' "$json" | jq -e '.schema' >/dev/null 2>&1; then
    vd-say unverified "ledger row $job (ledger missing or unreadable)"
  elif printf '%s' "$json" | jq -e --argjson j "$job" '(.running // []) | any(.job == $j)' >/dev/null 2>&1; then
    vd-say FAIL "ledger row $job is still running"
  else
    vd-say verified "ledger row $job is not running"
  fi
}

vd-check-clones() { # <job> <tmp-root>
  local job="$1" root="$2" p left=0
  shopt -s nullglob
  for p in "$root"/job"$job"-*; do
    vd-say FAIL "left behind: $p"; left=1
  done
  shopt -u nullglob
  local wt realroot
  realroot=$(cd "$root" 2>/dev/null && pwd -P) || realroot="$root"
  while IFS= read -r wt; do
    [[ "$wt" == "$root"/job"$job"-* || "$wt" == "$realroot"/job"$job"-* ]] || continue
    [[ -e "$wt" ]] || { vd-say FAIL "stale worktree registration under $root/job$job-* (directory gone, run git worktree prune)"; left=1; }
  done < <(git -C "$_vd_clone" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
  [[ $left -eq 1 ]] || vd-say verified "no $root/job$job-* clone or worktree left"
}

vd-check-shared() { # <dir>: a clone the job prompt names must have a clean working tree
  local d="$1" out
  if [[ ! -d "$d" ]] || ! out=$(git -C "$d" status --porcelain 2>/dev/null); then
    vd-say unverified "shared clone $d (not a readable git clone)"; return
  fi
  if [[ -n "$out" ]]; then
    vd-say FAIL "shared clone $d is not clean ($(printf '%s\n' "$out" | wc -l | tr -d ' ') changed path(s))"
  else
    vd-say verified "shared clone $d is clean"
  fi
}

vd-check-branch() { # <clone> <branch>
  local clone="$1" b="$2" n
  if [[ ! "$b" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]{0,99}$ ]]; then
    vd-say unverified "a PR head branch name did not match the safe pattern"; return
  fi
  if git -C "$clone" ls-remote --exit-code origin "refs/heads/$b" >/dev/null 2>&1; then
    vd-say FAIL "branch $b is still on origin"
  else
    case $? in
      2) vd-say verified "branch $b is gone from origin" ;;
      *) vd-say unverified "branch $b (origin unreadable)" ;;
    esac
  fi
  if n=$(vd-gh pr list --head "$b" --state open --json number 2>/dev/null | jq 'length' 2>/dev/null) && [[ "$n" =~ ^[0-9]+$ ]]; then
    if [[ "$n" -gt 0 ]]; then vd-say FAIL "$n other open PR(s) from branch $b"; else vd-say verified "no other open PR from branch $b"; fi
  else
    vd-say unverified "open PRs from branch $b (gh unreadable)"
  fi
}

vd-check-pr() { # <clone> <number> <expect-merged>
  local clone="$1" n="$2" expect="$3" info state sha branch
  if ! info=$(vd-gh pr view "$n" --json state,mergeCommit,headRefName 2>/dev/null) ||
    ! state=$(printf '%s' "$info" | jq -r '.state // ""' 2>/dev/null) || [[ -z "$state" ]]; then
    vd-say unverified "PR #$n (gh unreadable)"; return
  fi
  sha=$(printf '%s' "$info" | jq -r '.mergeCommit.oid // ""')
  branch=$(printf '%s' "$info" | jq -r '.headRefName // ""')
  case "$state" in
    MERGED)
      if [[ "$sha" =~ ^[0-9a-f]{40}$ ]] && vd-on-main "$clone" "$sha"; then
        vd-say verified "PR #$n merged, ${sha:0:7} is on origin/main"
      elif [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then
        vd-say FAIL "PR #$n merged but ${sha:0:7} is not on origin/main of the clone (fetch, or a stale clone)"
      else
        vd-say unverified "PR #$n merged (no merge commit read)"
      fi
      [[ -z "$branch" ]] || vd-check-branch "$clone" "$branch" ;;
    CLOSED) vd-say FAIL "PR #$n was closed without merging" ;;
    OPEN)
      if [[ "$expect" == 1 ]]; then vd-say FAIL "PR #$n is still open"; else vd-say unverified "PR #$n is open, not merged"; fi ;;
    *) vd-say unverified "PR #$n (state not recognised)" ;;
  esac
}

vd-check-task() { # <clone> <task-id>
  local clone="$1" id="$2" jf tf body status claim
  jf=$(git -C "$clone" ls-tree -r --name-only origin/main -- dev/JOURNAL 2>/dev/null | grep -E "/[0-9]{4}-[0-9]{2}-[0-9]{2}-${id}[-.]" | head -1)
  if [[ -n "$jf" ]]; then
    body=$(git -C "$clone" show "origin/main:$jf" 2>/dev/null) || { vd-say unverified "$id (journal file unreadable)"; return; }
    status=$(printf '%s\n' "$body" | awk '/^---$/{f++; next} f==1 && /^status:/{sub(/^status:[ ]*/,""); print; exit}' | sed -E 's/^["'"'"']//')
    claim=$(printf '%s\n' "$body" | awk '/^---$/{f++; next} f==1 && /^claimed_by:/{sub(/^claimed_by:[ ]*/,""); print; exit}' | sed -E 's/^["'"'"']//; s/["'"'"'][ ]*$//; s/[ ]+$//')
    case "$claim" in null | "~" | '""' | "''") claim="" ;; esac
    if [[ "$status" != Done* ]]; then vd-say FAIL "$id is in dev/JOURNAL but its status is not Done"; return; fi
    if [[ -n "$claim" ]]; then vd-say FAIL "$id is closed but its claim is still set"; return; fi
    if ! printf '%s\n' "$body" | grep -q '^## Closed ('; then vd-say FAIL "$id is closed without a '## Closed (' section"; return; fi
    vd-say verified "$id closed on origin/main (Done, claim released, Closed section)"
    return
  fi
  tf=$(git -C "$clone" ls-tree -r --name-only origin/main -- dev/TODO 2>/dev/null | grep -E "/$id-" | head -1)
  if [[ -n "$tf" ]]; then
    vd-say unverified "$id is still open in dev/TODO (not closed)"
    vd-check-queue "$clone" "$id"
    vd-check-duplicate "$clone" "$id" "$tf"
  else
    vd-say unverified "$id has no task file on origin/main of this clone"
  fi
}

vd-check-queue() { # <clone> <task-id>: the filed task has a line in dev/TODO/queue.md at origin/main
  local q
  if ! q=$(git -C "$1" show origin/main:dev/TODO/queue.md 2>/dev/null); then
    vd-say unverified "$2 queue line (dev/TODO/queue.md unreadable on origin/main)"; return
  fi
  if printf '%s\n' "$q" | grep -qF -- "[$2]"; then
    vd-say verified "$2 has a line in dev/TODO/queue.md"
  else
    vd-say unverified "$2 is filed but has no line in dev/TODO/queue.md"
  fi
}

# Title words of a task file name: lowercase words of 3+ letters, the id and a few filler words dropped.
vd-title-words() { # <file-path>
  basename "$1" .md | sed -E 's/^T[0-9]{8}-[0-9]{6}-?//' | tr 'A-Z-' 'a-z\n' |
    grep -E '^[a-z]{3,}$' | grep -vxE 'the|and|for|with|from|into|that|this|are|not|its|via' | sort -u
}

vd-check-duplicate() { # <clone> <task-id> <task-file-path>
  local clone="$1" id="$2" tf="$3" mine other ow n shared small hits=""
  mine=$(vd-title-words "$tf")
  [[ -n "$mine" ]] || { vd-say unverified "$id duplicate check (no title words)"; return; }
  while IFS= read -r other; do
    [[ "$other" == */"$id"-* || -z "$other" ]] && continue
    ow=$(vd-title-words "$other")
    [[ -n "$ow" ]] || continue
    shared=$(comm -12 <(printf '%s\n' "$mine") <(printf '%s\n' "$ow") | wc -l | tr -d ' ')
    n=$(printf '%s\n' "$mine" | wc -l | tr -d ' ')
    small=$(printf '%s\n' "$ow" | wc -l | tr -d ' ')
    [[ "$small" -lt "$n" ]] || small=$n
    if [[ "$shared" -ge 3 && $((shared * 4)) -ge $((small * 3)) ]]; then
      hits="$hits $(basename "$other" .md | grep -oE '^T[0-9]{8}-[0-9]{6}')"
    fi
  done < <(git -C "$clone" ls-tree -r --name-only origin/main -- dev/TODO 2>/dev/null | grep -E '/T[0-9]{8}-[0-9]{6}-.*\.md$')
  if [[ -n "${hits// /}" ]]; then
    vd-say unverified "$id may duplicate open task(s):$hits (title words overlap; a person decides)"
  else
    vd-say verified "$id has no open task with the same title words"
  fi
}

# 0 when a tests line reports a non-zero fail count in any common form (`2 fail`, `2 FAILED`, `failed: 2`, `fail=2`); a safe-side match.
vd-tests-failed() {
  local v; v=$(printf "%s" "$1" | tr "[:upper:]" "[:lower:]")
  local nums
  nums=$({ printf '%s' "$v" | grep -oE '[0-9]+[[:space:]]*fail[a-z]*' || true; printf '%s' "$v" | grep -oE 'fail[a-z]*[[:space:]]*[:=]?[[:space:]]*[0-9]+' || true; } | grep -oE '[0-9]+' || true)
  [[ -n "$nums" ]] && printf '%s\n' "$nums" | grep -qvE '^0+$'
}

# Runs the job's bound acceptance checks and counts their lines. Sets _vd_unclear=1 when one is unclear.
vd-check-acceptance() { # <job> <ledger-file> <dir> <result-file or ""> [answer args...]
  local job="$1" lf="$2" dir="$3" result="$4" here out rc=0 line
  shift 4
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  lf=$(CCXP_LEDGER_FILE="$lf" bash "$here/../../hud/scripts/ledger.sh" file 2>/dev/null) || lf=""
  [[ -n "$lf" ]] || { vd-say unverified "acceptance checks (ledger unreadable)"; _vd_unclear=1; return; }
  out=$(python3 "$here/acceptance.py" run --ledger "$lf" --job "$job" --dir "$dir" ${result:+--result "$result"} "$@" 2>&1) || rc=$?
  printf '%s\n' "$out"
  # acceptance.py's exit is the verdict; the lines only count. Anchored: evidence and questions may hold any words.
  local pass_re='^check [A-Za-z0-9_.-]+: pass$' fail_re='^check [A-Za-z0-9_.-]+: FAIL' unclear_re='^check [A-Za-z0-9_.-]+: unclear'
  local failed=0
  while IFS= read -r line; do
    if [[ "$line" =~ $pass_re ]]; then _vd_ok=$((_vd_ok + 1))
    elif [[ "$line" =~ $fail_re ]]; then _vd_fail=$((_vd_fail + 1)); failed=1
    elif [[ "$line" =~ $unclear_re ]]; then _vd_unv=$((_vd_unv + 1))
    fi
  done <<<"$out"
  case "$rc" in
    0) ;;
    1) [[ $failed -eq 1 ]] || vd-say FAIL "acceptance checks did not pass" ;;
    3) _vd_unclear=1 ;;
    4) [[ "${VD_ACCEPT_ONLY:-0}" != 1 ]] || _vd_unclear=1 ;;   # nothing was checked: not a pass for a local job
    *) vd-say FAIL "acceptance checks could not run" ;;
  esac
}

# Parse the DELIVERY block. Prints nothing about its text (untrusted): fixed strings and counts only.
vd-check-delivery() { # <report> <require 0|1>
  local report="$1" req="$2" block line key val seen=" " bad="" n=0
  # The last block with at least one field wins; it ends at a blank line or an uppercase tag line (LESSON:, NEEDS INPUT:).
  block=$(awk '
    /^DELIVERY[[:space:]]*$/ { if (on && buf != "") last = buf; buf = ""; on = 1; next }
    on && (/^[[:space:]]*$/ || /^[A-Z][A-Za-z -]*:/) { if (buf != "") last = buf; buf = ""; on = 0; next }
    on { buf = buf $0 "\n" }
    END { if (on && buf != "") last = buf; printf "%s", last }' "$report")
  if ! grep -Eq '^DELIVERY[[:space:]]*$' "$report"; then
    if [[ "$req" == 1 ]]; then vd-say FAIL "report has no DELIVERY block"; else vd-say unverified "report has no DELIVERY block"; fi
    return
  fi
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    n=$((n + 1))
    if [[ ! "$line" =~ ^([a-z-]+):[[:space:]]*(.*)$ ]]; then bad="a line is not key: value"; continue; fi
    key="${BASH_REMATCH[1]}" val="${BASH_REMATCH[2]}"
    case "$key" in
      prs | merge-shas | files | commands | tests | leftovers | unknown) ;;
      *) bad="an unknown key"; continue ;;
    esac
    if [[ "$seen" == *" $key "* ]]; then bad="a repeated key"; continue; fi
    seen="$seen$key "
    [[ ${#val} -le 500 ]] || { bad="a value over 500 characters"; continue; }
    [[ -n "$val" ]] || { bad="an empty value"; continue; }
    case "$key" in
      tests)
        if vd-tests-failed "$val"; then
          vd-say FAIL "the job's own tests line reports failures"
        elif [[ "$val" =~ [0-9]+[[:space:]]+pass ]]; then
          vd-say unverified "the job's tests line carries counts (not re-run here; CI or a re-run is the evidence)"
        elif [[ "$val" != UNKNOWN && "$val" != none ]]; then
          vd-say unverified "the job's tests line has no pass counts"
        else
          vd-say unverified "the job ran no tests, or does not know"
        fi ;;
      leftovers) [[ "$val" == none ]] || vd-say unverified "the job lists leftovers (read its report)" ;;
      unknown) [[ "$val" == none ]] || vd-say unverified "the job lists unknown items (read its report)" ;;
    esac
  done <<<"$block"
  for key in prs merge-shas files commands tests leftovers unknown; do
    [[ "$seen" == *" $key "* ]] || { bad="${bad:-a missing key}"; }
  done
  if [[ $n -eq 0 ]]; then bad="the block has no fields"; fi
  if [[ -n "$bad" ]]; then
    if [[ "$req" == 1 ]]; then vd-say FAIL "DELIVERY block is malformed ($bad)"; else vd-say unverified "DELIVERY block is malformed ($bad)"; fi
  else
    vd-say verified "DELIVERY block is well formed"
  fi
}

verify-delivery() {
  local job="" repo="" clone="." tmp_root="/tmp" ledger_file="" expect=0 require=0 report="" accept_only=0 dir=""
  local -a shared_clones=() answers=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --job) [[ $# -ge 2 ]] || { echo "usage: --job <n>" >&2; return 2; }; job="$2"; shift 2 ;;
      --repo) [[ $# -ge 2 ]] || return 2; repo="$2"; shift 2 ;;
      --clone) [[ $# -ge 2 ]] || return 2; clone="$2"; shift 2 ;;
      --tmp-root) [[ $# -ge 2 ]] || return 2; tmp_root="$2"; shift 2 ;;
      --ledger-file) [[ $# -ge 2 ]] || return 2; ledger_file="$2"; shift 2 ;;
      --shared-clone) [[ $# -ge 2 ]] || return 2; shared_clones+=("$2"); shift 2 ;;
      --expect-merged) expect=1; shift ;;
      --require-delivery) require=1; shift ;;
      --accept-only) accept_only=1; shift ;;
      --dir) [[ $# -ge 2 ]] || return 2; dir="$2"; shift 2 ;;
      --answer) [[ $# -ge 2 ]] || return 2; answers+=(--answer "$2"); shift 2 ;;
      -*) echo "verify-delivery.sh: unknown option $1" >&2; return 2 ;;
      *) [[ -z "$report" ]] || { echo "verify-delivery.sh: one report file only" >&2; return 2; }; report="$1"; shift ;;
    esac
  done
  if [[ "$accept_only" == 1 ]]; then
    [[ -n "$job" ]] || { echo "usage: verify-delivery.sh --accept-only --job <n> [<result-file>]" >&2; return 2; }
    [[ -z "$report" || -f "$report" ]] || { echo "verify-delivery.sh: no such result file" >&2; return 2; }
  else
    [[ -n "$report" && -r "$report" && -f "$report" ]] || { echo "usage: verify-delivery.sh [options] <report-file>" >&2; return 2; }
  fi
  [[ -z "$job" || "$job" =~ ^[0-9]{1,6}$ ]] || { echo "verify-delivery.sh: --job must be a number" >&2; return 2; }
  [[ -z "$repo" || "$repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || { echo "verify-delivery.sh: --repo must be owner/repo" >&2; return 2; }
  _vd_repo="$repo" _vd_clone="$clone" _vd_ok=0 _vd_unv=0 _vd_fail=0 _vd_unclear=0

  if [[ "$accept_only" == 1 ]]; then
    VD_ACCEPT_ONLY=1 vd-check-acceptance "$((10#$job))" "${ledger_file:-${CCXP_LEDGER_FILE:-}}" "${dir:-$clone}" "$report" ${answers[@]+"${answers[@]}"}
    [[ $_vd_fail -eq 0 ]] || return 1
    [[ $_vd_unclear -eq 0 ]] || return 3
    return 0
  fi

  if vd-credential-like "$report"; then
    vd-say FAIL "report contains credential-like text; nothing else was checked (text not echoed)"
    printf 'summary: verified=%d unverified=%d fail=%d\n' "$_vd_ok" "$_vd_unv" "$_vd_fail"
    return 1
  fi
  if lessons-instruction "$(cat "$report")"; then
    vd-say unverified "report contains instruction-like text (ignored, not echoed)"
  fi

  vd-check-delivery "$report" "$require"

  local -a prs=() shas=() tasks=()
  local n
  # the job's own label (#n at the very start, or [#n]) is no pull request; #n anywhere else may be one
  while IFS= read -r n; do prs+=("$n"); done < <(
    { sed -E -e "1s/^([[:space:]*]*)#${job:-none}([^0-9]|\$)/\1\2/" -e "s/\[#${job:-none}\]//g" "$report" | grep -oE '(#|/pull/)[0-9]{1,6}\b' | grep -oE '[0-9]+' || true
      grep -iE '^[[:space:]]*prs?:[[:space:]]*#?[0-9]{1,6}([[:space:]]*[, ][[:space:]]*#?[0-9]{1,6})*[[:space:]]*$' "$report" | grep -oE '[0-9]{1,6}' || true; } | sort -un)
  while IFS= read -r n; do shas+=("$n"); done < <(grep -oE '\b[0-9a-f]{40}\b' "$report" | sort -u || true)
  while IFS= read -r n; do tasks+=("$n"); done < <(grep -oE '\bT[0-9]{8}-[0-9]{6}\b' "$report" | sort -u || true)

  # each one costs a gh or git call, so there is a limit; what is over it is said, never dropped in silence
  local max=50
  [ "${#prs[@]}" -le "$max" ] || { vd-say unverified "$((${#prs[@]} - max)) more PRs named than the $max that are checked"; prs=("${prs[@]:0:max}"); }
  [ "${#shas[@]}" -le "$max" ] || { vd-say unverified "$((${#shas[@]} - max)) more commit ids named than the $max that are checked"; shas=("${shas[@]:0:max}"); }
  [ "${#tasks[@]}" -le "$max" ] || { vd-say unverified "$((${#tasks[@]} - max)) more task ids named than the $max that are checked"; tasks=("${tasks[@]:0:max}"); }

  if ! git -C "$clone" rev-parse --verify -q origin/main >/dev/null 2>&1; then
    vd-say unverified "origin/main not readable in clone $clone (PR, sha and task checks skipped)"
    prs=() shas=() tasks=()
  fi

  [[ -z "$job" ]] || {
    vd-check-ledger "$job" "${ledger_file:-${CCXP_LEDGER_FILE:-}}"
    vd-check-clones "$job" "$tmp_root"
  }
  for n in ${shared_clones[@]+"${shared_clones[@]}"}; do vd-check-shared "$n"; done
  for n in ${prs[@]+"${prs[@]}"}; do vd-check-pr "$clone" "$n" "$expect"; done
  for n in ${shas[@]+"${shas[@]}"}; do
    if ! git -C "$clone" cat-file -e "$n^{commit}" 2>/dev/null; then vd-say unverified "${n:0:7} is not a commit in this clone (stale clone or not a commit id)"
    elif vd-on-main "$clone" "$n"; then vd-say verified "commit ${n:0:7} is on origin/main"
    else vd-say FAIL "commit ${n:0:7} is not on origin/main"; fi
  done
  for n in ${tasks[@]+"${tasks[@]}"}; do vd-check-task "$clone" "$n"; done

  if [[ ${#prs[@]} -eq 0 && ${#shas[@]} -eq 0 && ${#tasks[@]} -eq 0 ]]; then
    vd-say unverified "nothing to check in the report: it names no PR, sha or task id"
  fi
  [[ -z "$job" ]] || vd-check-acceptance "$((10#$job))" "${ledger_file:-${CCXP_LEDGER_FILE:-}}" "${dir:-$clone}" "$report" \
    ${answers[@]+"${answers[@]}"}
  printf 'summary: verified=%d unverified=%d fail=%d\n' "$_vd_ok" "$_vd_unv" "$_vd_fail"
  [[ $_vd_fail -eq 0 ]] || return 1
  [[ $_vd_unclear -eq 0 ]] || return 3
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -euo pipefail
  rc=0
  verify-delivery "$@" || rc=$?
  exit "$rc"
fi
