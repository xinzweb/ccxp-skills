#!/usr/bin/env bash
# journal-stats.sh [--json] [--repo <dir>]
#
# HUD stats (T20261215-384299): the tasks FINISHED in the last 24 hours and the rolling 28-day average per day,
# both counted from the repo's dev/JOURNAL, nothing else. Read-only: git object reads, no checkout, no network.
#
#   - Source: the tree of refs/remotes/origin/<default> (origin/HEAD, else origin/main, else origin/master); a repo
#     with no such ref reads its working tree instead. <dir> defaults to the repo that holds the current directory.
#   - A task entry is dev/JOURNAL/YYYY-MM-DD-T<digits>...md, or the same under dev/JOURNAL/archive/YYYY-MM/ (a month
#     that /journal-compact moved). Digests (YYYY-MM-digest.md) and notes (no -T<id>) never match; a name counts once.
#   - 28-day average: entries dated from today minus 27 days through today (local dates) divided by the window in
#     days: 28, or the journal's own span (first entry to today, inclusive) when that is shorter. Numerator and
#     divisor always cover the same days.
#   - 24 h count: entries whose add-commit time (earliest per name) lies in (now-86400, now], looking only at
#     entries dated tomorrow through three days ago and commits of the last 5 days; an entry with no commit time (working-tree read, shallow history) counts when its
#     date prefix is today.
#   - trend compares the 24 h count with the average rounded to one decimal: up | down | flat.
#   - JSON: {finished_24h, avg_finished_day (2 decimals), window_days, trend}; text (average at 1 decimal): "24h: 8 finished · 28d average 9.3/day".
#     No lifetime figure, total or first-entry date is ever printed. Nothing is printed when the journal holds no
#     task entry or cannot be read. Never fails. LEDGER_NOW overrides the clock (tests).
set -euo pipefail

# $1 repo dir -> the default-branch ref name (refs/remotes/origin/<b>), or nothing.
journal-stats-ref() {
  local root="$1" ref b cand
  if ref=$(git -C "$root" symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null) && [[ -n "$ref" ]]; then
    b="${ref#refs/remotes/origin/}"
    git -C "$root" rev-parse --verify -q "refs/remotes/origin/$b^{commit}" >/dev/null 2>&1 && printf 'refs/remotes/origin/%s' "$b"
    return 0
  fi
  for cand in main master; do
    if git -C "$root" rev-parse --verify -q "refs/remotes/origin/$cand^{commit}" >/dev/null 2>&1; then printf 'refs/remotes/origin/%s' "$cand"; return 0; fi
  done
  return 0
}

# $1 repo dir, $2 ref (may be empty) -> the journal file paths, one per line.
journal-stats-names() {
  local root="$1" ref="$2"
  if [[ -n "$ref" ]]; then
    git -C "$root" -c core.quotepath=false ls-tree -r --name-only "$ref" -- dev/JOURNAL 2>/dev/null || true
  elif [[ -d "$root/dev/JOURNAL" ]]; then
    (cd "$root" && find dev/JOURNAL -type f -name '*.md' 2>/dev/null) || true
  fi
}

# $1 repo dir, $2 ref, $3 now -> "@<commit epoch>" lines each followed by the journal files that commit added, for the
# commits of the last 5 days (--since bounds the walk: a plain dev/JOURNAL pathspec then costs about 40 ms on ~400 entries).
journal-stats-adds() {
  local root="$1" ref="$2" now="$3"
  [[ -n "$ref" ]] || return 0
  # a shallow history "adds" every file at its boundary commit: no commit times there, the date-prefix fallback applies
  [[ "$(git -C "$root" rev-parse --is-shallow-repository 2>/dev/null)" == true ]] && return 0
  git -C "$root" -c core.quotepath=false log "$ref" --since="$((now - 5 * 86400))" --diff-filter=A --no-renames --format='@%ct' --name-only -- dev/JOURNAL 2>/dev/null || true
}

journal-stats() {
  local json=0 repo="" now root ref names today d4 adds i
  local days=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json) json=1; shift ;;
      --repo) repo="${2:-}"; shift 2 || { echo "usage: journal-stats.sh [--json] [--repo <dir>]" >&2; return 2; } ;;
      *) echo "usage: journal-stats.sh [--json] [--repo <dir>]" >&2; return 2 ;;
    esac
  done
  now="${LEDGER_NOW:-$(date +%s)}"
  [[ "$now" =~ ^[0-9]+$ ]] || return 0
  [[ -n "$repo" ]] || repo="$PWD"
  root=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || return 0
  ref=$(journal-stats-ref "$root")
  names=$(journal-stats-names "$root" "$ref")
  [[ -n "$names" ]] || return 0
  # tomorrow (an author in a zone ahead of this one dates a close with its own day) and the last four local dates, today
  # first (UTC arithmetic on the date string, so DST never shifts a day)
  today=$(jq -n -r --argjson now "$now" '$now | localtime | strftime("%Y-%m-%d")')
  for i in -1 0 1 2 3; do
    days+=("$(jq -n -r --arg t "$today" --argjson i "$i" '($t + "T00:00:00Z" | fromdate) - $i * 86400 | strftime("%Y-%m-%d")')")
  done
  adds=$(journal-stats-adds "$root" "$ref" "$now")
  d4=$(printf '%s\n' "${days[@]}" | jq -R . | jq -s -c .)
  printf '%s\n' "$names" | jq -R -s -r -c --argjson now "$now" --arg today "$today" --argjson days "$d4" --arg adds "$adds" --argjson json "$json" '
    def r2: (. * 100 | round) / 100;
    def epoch: (. + "T00:00:00Z" | fromdate);
    def base: split("/") | last;
    [ split("\n")[]
      | select(test("^dev/JOURNAL/(archive/[0-9]{4}-[0-9]{2}/)?[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])-T[0-9][^/]*\\.md$"))
      | {name: base, d: (base | .[0:10])} ]
    | unique_by(.name) as $e
    | select(($e | length) > 0)
    | ($today | epoch) as $te
    | ((($te - 27 * 86400) | strftime("%Y-%m-%d"))) as $from
    | ($e | map(.d) | min) as $first
    | ((($te - ($first | epoch)) / 86400) | round + 1) as $span
    | ([$span, 28] | min | if . < 1 then 1 else . end) as $win
    | ([$e[] | select(.d >= $from and .d <= $today)] | length) as $n28
    | ($n28 / $win | r2) as $avg
    | ( reduce ($adds | split("\n")[]) as $l ({ct: null, m: {}};
          if ($l | test("^@[0-9]+$")) then .ct = ($l[1:] | tonumber)
          elif ($l | length) > 0 and .ct != null then ($l | base) as $b | .m[$b] = ([.m[$b], .ct] | map(select(. != null)) | min)
          else . end) | .m ) as $ct
    | ([$e[] | select(.d as $d | $days | index($d))
        | select( if $ct[.name] != null then ($ct[.name] > ($now - 86400) and $ct[.name] <= $now) else (.d == $today) end )] | length) as $n24
    | {finished_24h: $n24, avg_finished_day: $avg, window_days: $win,
       trend: (($avg * 10 | round) / 10 | if $n24 > . then "up" elif $n24 < . then "down" else "flat" end)}
    | if $json == 1 then . else "24h: \(.finished_24h) finished · \(.window_days)d average \((.avg_finished_day * 10 | round) / 10)/day" end' 2>/dev/null || true
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  journal-stats "$@"
fi
