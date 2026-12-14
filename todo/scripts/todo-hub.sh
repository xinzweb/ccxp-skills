#!/usr/bin/env bash
# todo-hub.sh — read-only cross-repo view of every member backlog (T20261210-756563).
#
# Reads the hub repo's dev/HUB.md (members + pins) from `origin/<default>` of the
# hub clone (`git show`, so a clone that is behind origin still sees the latest
# HUB.md), finds each member's local
# clone through the repo registry (_repos), reads that clone's
# `origin/<default>` dev/TODO with `git archive` (never the working tree, no
# fetch, no checkout) and prints every open task: pins first in pin order, then
# the rest by ascending task id (the date comes first in the id). Writes nothing.
#
#   todo-hub.sh [--hub <path>] [--worktree] [--json] [--limit N]
#     --hub <path>  hub repo (default: TODO_QUEUE_DIR, else the repo this session acts on (/repo switch), else this repo)
#     --worktree    read dev/HUB.md from the hub's working tree (edit pins locally before pushing)
#     --json        one JSON object {hub, members, warnings, tasks}; text output otherwise
#     --limit N     text only: print the first N tasks, then a "... M more" line
#
# dev/HUB.md (outside dev/TODO, so `todo-sweep.sh` never sees it):
#   ## Members   - owner/repo            optional local path hint: - owner/repo (path: ~/dir/repo)
#   ## Pins      - repo:T<id>            optional note: - repo:T<id> — why   (repo = name or owner/repo)
# Fenced code blocks and every other heading are ignored.
#
# HUB.md falls back to the working tree, with a note on stderr, only when the hub is not a
# git repo or has no origin default ref. The script never fetches: it reads the last-fetched
# origin (the HUD's detached, rate-limited fetch keeps that fresh); run `git fetch` to refresh.
#
# A member with no registry entry, a missing clone or no origin ref gets a
# warning and is skipped; so does a pin that names a non-member or a task that
# is not open. Warnings go to stderr (and into the JSON `warnings` array).
# Exit: 0 ok (warnings included) | 2 usage, missing HUB.md, or malformed registry.
# Needs jq >= 1.6, git, tar; bash 3.2 safe. Sourceable: the CLI runs only under the guard below.
set -euo pipefail

TODO_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./_lib.sh
source "$TODO_SCRIPTS_DIR/_lib.sh"
# shellcheck source=../../_repos/repos.sh
source "$TODO_LIB_REPO_ROOT/_repos/repos.sh"

# hub-git <dir> <git args...> — read-only git: no fsmonitor, no index refresh, no lazy fetch.
function hub-git() {
  local d="$1"; shift
  GIT_NO_LAZY_FETCH=1 git -c core.fsmonitor=false --no-optional-locks -C "$d" "$@"
}

# hub-root [explicit] — physical path of the hub repo (git toplevel when inside one).
function hub-root() {
  local dir top
  if [ -n "${1:-}" ]; then dir="$1"; else dir="$(todo-default-repo-dir)"; fi
  [ -d "$dir" ] || { printf 'todo-hub: not a folder: %s\n' "$dir" >&2; return 2; }
  top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -n "$top" ]; then dir="$top"; fi
  CDPATH='' cd -P -- "$dir" && pwd -P
}

# hub-source <hub> <worktree 0|1> <out-file> — writes dev/HUB.md to <out-file> and prints where it came from.
# rc 0 ok | 2 no HUB.md (message on stderr). Falls back to the working tree (noted on stderr) only
# when the hub is not a git repo or has no origin default ref.
function hub-source() {
  local hub="$1" wt="$2" out="$3" ref="" why=""
  if [ "$wt" -eq 1 ]; then
    [ -f "$hub/dev/HUB.md" ] || { printf 'todo-hub: no dev/HUB.md in %s working tree\n' "$hub" >&2; return 2; }
    cp "$hub/dev/HUB.md" "$out"; return 0
  fi
  if ! hub-git "$hub" rev-parse --git-dir >/dev/null 2>&1; then why="$hub is not a git repo"
  elif ! ref="$(hub-default-ref "$hub")"; then why="$hub has no origin/main or origin/master ref"
  fi
  if [ -n "$why" ]; then
    printf 'todo-hub: %s; reading dev/HUB.md from the working tree\n' "$why" >&2
    [ -f "$hub/dev/HUB.md" ] || { printf 'todo-hub: no dev/HUB.md in %s (pass --hub <path> or /repo switch to the hub repo)\n' "$hub" >&2; return 2; }
    cp "$hub/dev/HUB.md" "$out"; return 0
  fi
  hub-git "$hub" show "$ref:dev/HUB.md" >"$out" 2>/dev/null \
    || { printf 'todo-hub: no dev/HUB.md on %s in %s (git fetch, pass --hub <path>, or --worktree for the local file)\n' "$ref" "$hub" >&2; return 2; }
}

# hub-parse <file> — TSV on stdout: `M<TAB>owner/repo<TAB>hint`, `P<TAB>repo<TAB>T<id><TAB>note`,
# `W<TAB>message` (a bullet in a section that does not parse).
function hub-parse() {
  local file="$1" line n=0 sect="" fence="" body marker
  local mpat='^([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)([[:space:]]+\(path:[[:space:]]*([^)]+)\))?[[:space:]]*$'
  local ppat='^([A-Za-z0-9_./-]+):(T[0-9]+-[0-9]+)([[:space:]]+(—|--|-)[[:space:]]+(.*))?[[:space:]]*$'
  local hpat='^##[[:space:]]+([A-Za-z]+)[[:space:]]*$' bpat='^[-*][[:space:]]+(.*)$'
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    line="${line%$'\r'}"
    marker="${line#"${line%%[![:space:]]*}"}"; marker="${marker:0:3}"
    case "$marker" in
      '```'|'~~~')
        if [ -z "$fence" ]; then fence="$marker"; elif [ "$fence" = "$marker" ]; then fence=""; fi
        continue ;;
    esac
    [ -z "$fence" ] || continue
    if [[ "$line" =~ ^#+[[:space:]] ]]; then
      sect=""
      if [[ "$line" =~ $hpat ]]; then
        case "$(printf '%s' "${BASH_REMATCH[1]}" | tr '[:upper:]' '[:lower:]')" in
          members) sect=members ;;
          pins) sect=pins ;;
        esac
      fi
      continue
    fi
    [ -n "$sect" ] || continue
    [[ "$line" =~ $bpat ]] || continue
    body="${BASH_REMATCH[1]}"
    if [ "$sect" = members ]; then
      if [[ "$body" =~ $mpat ]]; then
        printf 'M\t%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]:-}"
      else
        printf 'W\tdev/HUB.md:%d: unrecognised member line ignored (expected "- owner/repo" or "- owner/repo (path: ~/dir)")\n' "$n"
      fi
    else
      if [[ "$body" =~ $ppat ]]; then
        printf 'P\t%s\t%s\t%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[5]:-}"
      else
        printf 'W\tdev/HUB.md:%d: unrecognised pin line ignored (expected "- repo:T<id>" with an optional " — note")\n' "$n"
      fi
    fi
  done < "$file"
}

# hub-resolve-member <owner/repo> <hint> — prints the clone path.
# rc 0 found | 3 not in the registry | 4 registered but no folder on disk | 5 malformed registry.
# Registry match: slug equals owner/repo, or an alias equals owner/repo or the repo name
# (case-insensitive). The hint only breaks ties between several clones of one slug.
function hub-resolve-member() {
  local slug="$1" hint="${2:-}" reg lc cands p first="" hint_abs=""
  reg="$(repos-registry-read)" || return 5
  lc="$(printf '%s' "$slug" | tr '[:upper:]' '[:lower:]')"
  cands="$(printf '%s' "$reg" | jq -r --arg s "$lc" --arg n "${lc#*/}" '
    (.repos // [])[]
    | select(((.slug // "") | ascii_downcase) == $s
             or ((.aliases // []) | map(ascii_downcase) | any(. == $s or . == $n)))
    | .path' | LC_ALL=C sort)"
  [ -n "$cands" ] || return 3
  if [ -n "$hint" ]; then hint_abs="$(repos-abs "$(repos-expand "$hint")" 2>/dev/null || true)"; fi
  while IFS= read -r p; do
    [ -n "$p" ] && [ -d "$p" ] || continue
    [ -n "$first" ] || first="$p"
    if [ -n "$hint_abs" ] && [ "$p" = "$hint_abs" ]; then printf '%s\n' "$p"; return 0; fi
  done <<<"$cands"
  [ -n "$first" ] || return 4
  printf '%s\n' "$first"
}

# hub-default-ref <clone> — the clone's remote default branch ref (origin/HEAD, else origin/main|master).
function hub-default-ref() {
  local d="$1" c head
  head="$(hub-git "$d" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  for c in "$head" origin/main origin/master; do
    [ -n "$c" ] || continue
    if hub-git "$d" rev-parse --verify -q "${c}^{commit}" >/dev/null 2>&1; then printf '%s\n' "$c"; return 0; fi
  done
  return 1
}

# hub-member-rows <slug> <clone> <ref> <scratch> — TSV per open-or-not task of <ref>:dev/TODO:
# slug name id status claimed_by deps(comma) estimation title. rc 1 when dev/TODO cannot be read.
function hub-member-rows() {
  local slug="$1" clone="$2" ref="$3" scratch="$4" dir
  dir="$(mktemp -d "$scratch/m.XXXXXX")"
  hub-git "$clone" archive "$ref" dev/TODO 2>/dev/null | tar -x -C "$dir" 2>/dev/null || return 1
  compgen -G "$dir/dev/TODO/T*.md" >/dev/null || return 0
  LC_ALL=C awk -v slug="$slug" '
    function clean(s) { gsub(/\t/, " ", s); return s }
    function ids(s,   out, id) {
      out = ""
      while (match(s, /T[0-9]+-[0-9]+/)) {
        id = substr(s, RSTART, RLENGTH); out = out (out == "" ? "" : ",") id
        s = substr(s, RSTART + RLENGTH)
      }
      return out
    }
    function emit() {
      if (id == "") return
      split(slug, parts, "/")
      sub(/^T[0-9]+(-[0-9]+)?:[ ]*/, "", title)
      sub(/^T[0-9]+(-[0-9]+)? (—|-) /, "", title)
      printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", slug, parts[2], id, clean(status), clean(claimed), ids(deps), clean(est), clean(title)
    }
    FNR == 1 {
      emit()
      id = ""; status = ""; claimed = ""; deps = ""; est = ""; title = ""; infm = 0; indep = 0
      f = FILENAME; sub(/^.*\//, "", f)
      if (match(f, /^T[0-9]+(-[0-9]+)?/)) id = substr(f, 1, RLENGTH)
    }
    { sub(/\r$/, "") }
    FNR == 1 && $0 == "---" { infm = 1; next }
    infm && $0 == "---" { infm = 0; next }
    infm {
      if ($0 ~ /^depends_on:/) { indep = 1; line = $0; sub(/#.*$/, "", line); deps = deps " " line; next }
      if (indep && $0 ~ /^[ \t]*-/) { line = $0; sub(/#.*$/, "", line); deps = deps " " line; next }
      if (indep && $0 ~ /^[ \t]*(#.*)?$/) next
      indep = 0
      if ($0 ~ /^status:/) { status = $0; sub(/^status:[ ]*/, "", status); next }
      if ($0 ~ /^claimed_by:/) { claimed = $0; sub(/^claimed_by:[ ]*/, "", claimed); gsub(/^["\047]|["\047]$/, "", claimed); if (claimed == "null" || claimed == "~") claimed = ""; next }
      if ($0 ~ /^estimation:/) { est = $0; sub(/^estimation:[ ]*/, "", est); next }
      next
    }
    title == "" && $0 ~ /^# / { title = $0; sub(/^#[ ]+/, "", title) }
    END { emit() }
  ' "$dir"/dev/TODO/T*.md
}

# hub-load-members <members.tsv> <scratch> — one TSV line per member to <scratch>/members.tsv
# (slug name state path ref), task rows to <scratch>/rows.tsv, warnings to <scratch>/warnings.txt.
function hub-load-members() {
  local list="$1" scratch="$2" kind slug hint path ref rc name seen="" key
  : >"$scratch/members.tsv"; : >"$scratch/rows.tsv"; : >"$scratch/warnings.txt"
  while IFS=$'\t' read -r kind slug hint; do
    [ "$kind" = M ] || continue
    key="$(printf '%s' "$slug" | tr '[:upper:]' '[:lower:]')"
    case "$seen" in
      *"|$key|"*) printf 'member %s: listed twice in dev/HUB.md; the repeat is ignored\n' "$slug" >>"$scratch/warnings.txt"; continue ;;
    esac
    seen="$seen|$key|"
    name="${slug#*/}"
    rc=0; path="$(hub-resolve-member "$slug" "$hint")" || rc=$?
    case "$rc" in
      0) ;;
      3) printf 'member %s: not in the repo registry (clone it and run /repo scan); skipped\n' "$slug" >>"$scratch/warnings.txt"
         printf '%s\t%s\tskipped\t\t\n' "$slug" "$name" >>"$scratch/members.tsv"; continue ;;
      4) printf 'member %s: registered, but its folder is gone (run /repo scan); skipped\n' "$slug" >>"$scratch/warnings.txt"
         printf '%s\t%s\tskipped\t\t\n' "$slug" "$name" >>"$scratch/members.tsv"; continue ;;
      *) return 2 ;;
    esac
    if ! ref="$(hub-default-ref "$path")"; then
      printf 'member %s: %s has no origin/main or origin/master ref (fetch it); skipped\n' "$slug" "$path" >>"$scratch/warnings.txt"
      printf '%s\t%s\tskipped\t%s\t\n' "$slug" "$name" "$path" >>"$scratch/members.tsv"; continue
    fi
    if ! hub-member-rows "$slug" "$path" "$ref" "$scratch" >>"$scratch/rows.tsv"; then
      printf 'member %s: %s has no dev/TODO on %s; skipped\n' "$slug" "$path" "$ref" >>"$scratch/warnings.txt"
      printf '%s\t%s\tskipped\t%s\t%s\n' "$slug" "$name" "$path" "$ref" >>"$scratch/members.tsv"; continue
    fi
    printf '%s\t%s\tok\t%s\t%s\n' "$slug" "$name" "$path" "$ref" >>"$scratch/members.tsv"
  done <"$list"
}

# hub-rank <hub> <scratch> <parsed.tsv> — the ranked JSON object on stdout.
function hub-rank() {
  local hub="$1" scratch="$2" parsed="$3" pins parse_warn
  pins="$(awk -F'\t' '$1 == "P" { print $2 "\t" $3 "\t" $4 }' "$parsed")"
  parse_warn="$(awk -F'\t' '$1 == "W" { print $2 }' "$parsed")"
  jq -n --arg hub "$hub" \
    --rawfile members "$scratch/members.tsv" --rawfile rows "$scratch/rows.tsv" \
    --rawfile warns "$scratch/warnings.txt" --arg pins "$pins" --arg pwarns "$parse_warn" '
    def tsv: split("\n") | map(select(length > 0) | split("\t"));
    def lc: ascii_downcase;
    def lines: split("\n") | map(select(length > 0));
    ($members | tsv | map({slug: .[0], name: .[1], state: .[2], path: .[3], ref: .[4]})) as $M
    | ($rows | tsv | map({slug: .[0], repo: .[1], id: .[2], status: .[3], claimed_by: .[4],
                          deps: (.[5] | if . == "" then [] else split(",") end),
                          estimation: .[6], title: .[7]})
       | map(select(.status | test("^[[:space:]]*(done|parked|revisit)([^a-zA-Z]|$)"; "i") | not))) as $open
    | ($open | map({key: (.slug + "|" + .id), value: .}) | from_entries) as $byk
    | ($open | map(. as $t | . + {
         gated: ((.status | test("(^|[^a-zA-Z])blocked by([^a-zA-Z]|$)"; "i"))
                 or (.deps | any(. as $d | $byk[$t.slug + "|" + $d] != null))),
         claimed: (.claimed_by != "") })) as $tasks
    | ($tasks | map({key: (.slug + "|" + .id), value: .}) | from_entries) as $tk
    | ($pins | tsv | map({token: .[0], id: .[1], note: (.[2] // "")})) as $P
    | (reduce ($P | to_entries[]) as $e ({seen: {}, pinned: [], warns: []};
        ($e.key + 1) as $n | $e.value as $p
        | ([$M[] | select((.slug | lc) == ($p.token | lc) or (.name | lc) == ($p.token | lc))] | first // null) as $m
        | "pin \($n) \($p.token):\($p.id)" as $label
        | if $m == null then .warns += ["\($label): \($p.token) is not a member of the hub; skipped"]
          elif $m.state != "ok" then .warns += ["\($label): member \($m.slug) was skipped (no readable clone); pin skipped"]
          else ($m.slug + "|" + $p.id) as $k
            | if .seen[$k] then .warns += ["\($label): duplicate of an earlier pin; ignored"]
              elif $tk[$k] == null then .warns += ["\($label): not an open task in \($m.slug) (closed, parked or moved); skipped"]
              else .seen[$k] = true | .pinned += [$tk[$k] + {pin: $n, note: $p.note}] end
          end)) as $R
    | ($tasks | map(select($R.seen[.slug + "|" + .id] | not)) | sort_by([.id, .repo])) as $rest
    | (($R.pinned + $rest) | to_entries | map(.value + {rank: (.key + 1), pinned: (.value.pin != null)}
        | . + {state: ([(if .pinned then "pin" else empty end),
                        (if .gated then "gated" else empty end),
                        (if .claimed then "claimed:" + .claimed_by else empty end)]
                       | if length == 0 then ["ready"] else . end)}
        | {rank, repo, slug, id, title, status, estimation, state, pinned, pin: (.pin // null), note: (.note // ""),
           gated, claimed_by}
        )) as $out
    | {hub: $hub,
       members: $M,
       warnings: (($warns | lines) + ($pwarns | lines) + $R.warns),
       tasks: $out}'
}

# hub-render <json-file> <limit> — the text table.
function hub-render() {
  local json="$1" limit="$2"
  jq -r --argjson limit "$limit" '
    ([.members[] | select(.state == "ok")] | length) as $ok
    | "hub: \(.hub) (members read: \($ok) of \(.members | length); open tasks: \(.tasks | length); pinned: \([.tasks[] | select(.pinned)] | length))",
      "| # | Repo | ID | Title | Status | State |",
      "|---|------|----|-------|--------|-------|",
      ((if $limit > 0 then .tasks[:$limit] else .tasks end)[]
       | "| \(.rank) | \(.repo) | \(.id) | \((.title + (if .note != "" then " [" + .note + "]" else "" end)) | gsub("\\|"; "\\|")) | \((if (.status | length) > 40 then .status[:39] + "…" else .status end) | gsub("\\|"; "\\|")) | \(.state | join(", ")) |"),
      (if $limit > 0 and (.tasks | length) > $limit then "... \((.tasks | length) - $limit) more (use --limit 0 for all)" else empty end)
  ' "$json"
}

function todo-hub-main() {
  local hub_arg="" json=0 limit=0 wt=0 hub scratch rc=0 file
  while [ $# -gt 0 ]; do
    case "$1" in
      --hub) [ $# -ge 2 ] || { printf 'usage: --hub needs a path\n' >&2; return 2; }; hub_arg="$2"; shift ;;
      --json) json=1 ;;
      --worktree) wt=1 ;;
      --limit) [[ "${2:-}" =~ ^[0-9]+$ ]] || { printf 'usage: --limit needs a non-negative integer\n' >&2; return 2; }; limit="$2"; shift ;;
      *) printf 'usage: todo-hub.sh [--hub <path>] [--worktree] [--json] [--limit N]\n' >&2; return 2 ;;
    esac
    shift
  done
  command -v jq >/dev/null 2>&1 || { printf 'todo-hub: jq is required\n' >&2; return 2; }
  hub="$(hub-root "$hub_arg")" || return 2
  scratch="$(mktemp -d "${TMPDIR:-/tmp}/todo-hub.XXXXXX")"
  # shellcheck disable=SC2064  # expand now: $scratch is local and gone when the EXIT trap fires
  trap "rm -rf '$scratch'" EXIT
  file="$scratch/HUB.md"
  hub-source "$hub" "$wt" "$file" || return 2
  hub-parse "$file" >"$scratch/parsed.tsv"
  hub-load-members <(awk -F'\t' '$1 == "M"' "$scratch/parsed.tsv") "$scratch" || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  hub-rank "$hub" "$scratch" "$scratch/parsed.tsv" >"$scratch/out.json"
  jq -r '.warnings[] | "warning: " + .' "$scratch/out.json" >&2
  if [ "$json" -eq 1 ]; then cat "$scratch/out.json"; else hub-render "$scratch/out.json" "$limit"; fi
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  todo-hub-main "$@"
fi
