#!/usr/bin/env bash
# render-rulebook.sh: render the decisions log (ccxp-decisions.json) as a markdown rule book grouped by tier codes.
#   render-rulebook.sh [--decisions <file>] [--config <file>] [--scope <s>] [--out <file>]
# Only active decisions; deterministic (no dates or counters); read-only on the inputs.
# Tier code per decision: a leading "[CODE]" in the text (with a config, only configured codes count), else untiered.
# Optional config JSON: {"title","intro","untiered_title","tiers":[{"code","title","description"}]}; its order is the section order.
# Output goes to stdout, or atomically to --out. See agent-pairing/rulebook.md (T20261211-106390).
# An --out file that is not what was last written there is copied first (_files/keep-copy.sh).
set -euo pipefail

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../_files/keep-copy.sh"

function render-rulebook-usage() {
  echo "usage: render-rulebook.sh [--decisions <file>] [--config <file>] [--scope <s>] [--out <file>]" >&2
}

function render-rulebook-jq() {
  cat <<'JQ'
def raw_code: (.text | capture("^\\[(?<c>[A-Za-z0-9._-]+)\\]\\s*(?<rest>\\S.*)$") | .c) // "";
def one_line: gsub("[\\r\\n\\t]+"; " ");
def num: .ref[1:] | tonumber;
(if ($cfg | type) == "object" then $cfg else {} end) as $c
| (if ($c.tiers | type) == "array" then [$c.tiers[] | select(type == "object" and ((.code | type) == "string") and (.code | length > 0))] else [] end
   | reduce .[] as $t ([]; if any(.[]; .code == $t.code) then . else . + [$t] end)) as $tiers
| ($tiers | map(.code)) as $known
| (type == "object") as $obj
| (if $obj and ((.schema | numbers // 1) > 1) then error("schema newer than 1") else . end)
| ((if $obj then . else {} end).decisions // []) as $raw
| [$raw[] | select(type == "object"
      and ((.ref | type) == "string") and (.ref | test("\\Ad[0-9]{1,9}\\z"))
      and ((.text | type) == "string") and (.text | length > 0)
      and (((.status | strings) // "active") as $s | ($s != "superseded" and $s != "retired")))
   | raw_code as $rc
   | (if $rc == "" then false elif ($tiers | length) > 0 then ($known | index($rc) != null) else true end) as $tiered
   | {ref, n: num,
      tier: (if $tiered then $rc else "" end),
      text: (if $tiered then (.text | sub("^\\[[A-Za-z0-9._-]+\\]\\s*"; "")) else .text end),
      scope: ((.scope | strings | select(length > 0)) // "global"), quote: ((.quote | strings) // ""), enforced_by: ((.enforced_by | strings) // "")}
   | select($scope == "" or .scope == $scope)] as $d
| ([$d[].tier | select(. != "" and (. as $k | $known | index($k) | not))] | unique) as $extra
| ($tiers + ($extra | map({code: ., title: .}))) as $sections
| def entry:
    "- **\(.ref)**: \(.text | one_line)"
    + (if .scope != "global" then "\n  - Scope: \(.scope | one_line)" else "" end)
    + (if .quote != "" then "\n  - Quote: \"\(.quote | one_line)\"" else "" end)
    + (if .enforced_by != "" then "\n  - Enforced by: \(.enforced_by | one_line)" else "" end);
  def section($title; $desc; $items):
    "## \($title | one_line)\n\n" + (if $desc != "" then "\($desc | one_line)\n\n" else "" end)
    + ($items | sort_by(.n) | map(entry) | join("\n")) + "\n";
  ([ $sections[] as $s | ($d | map(select(.tier == $s.code))) as $items
     | select($items | length > 0)
     | section(($s.title | strings | select(length > 0)) // $s.code; ($s.description | strings) // ""; $items) ]
   + [ ($d | map(select(.tier == ""))) as $items
       | select($items | length > 0)
       | section((($c.untiered_title | strings | select(length > 0)) // "Other"); ""; $items) ]) as $secs
  | "# \((($c.title | strings | select(length > 0)) // "Rule book") | one_line)\n"
    + (if (($c.intro | strings) // "") != "" then "\n\($c.intro | one_line)\n" else "" end)
    + (if ($secs | length) > 0 then "\n" + ($secs | join("\n")) else "" end)
JQ
}

function render-rulebook() {
  local dec="" cfg="" scope="" out="" cfgjson="null" body tmp last copy
  while [ $# -gt 0 ]; do
    case "$1" in
      --decisions) [ $# -ge 2 ] || { render-rulebook-usage; return 2; }; dec="$2"; shift 2 ;;
      --config) [ $# -ge 2 ] || { render-rulebook-usage; return 2; }; cfg="$2"; shift 2 ;;
      --scope) [ $# -ge 2 ] || { render-rulebook-usage; return 2; }; scope="$2"; shift 2 ;;
      --out) [ $# -ge 2 ] || { render-rulebook-usage; return 2; }; out="$2"; shift 2 ;;
      -h|--help) render-rulebook-usage; return 0 ;;
      *) render-rulebook-usage; return 2 ;;
    esac
  done
  command -v jq >/dev/null 2>&1 || { echo "render-rulebook: jq is required" >&2; return 1; }
  if [ -z "$dec" ]; then
    dec="${CCXP_DECISIONS_FILE:-}"
    if [ -z "$dec" ]; then
      # shellcheck source=/dev/null
      [ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"
      dec="${CCXP_PROFILE_DIR:-}/ccxp-decisions.json"
    fi
  fi
  [ -r "$dec" ] || { echo "render-rulebook: cannot read decisions file: $dec" >&2; return 1; }
  jq -e . "$dec" >/dev/null 2>&1 || { echo "render-rulebook: not valid JSON: $dec" >&2; return 1; }
  if [ -n "$cfg" ]; then
    [ -r "$cfg" ] || { echo "render-rulebook: cannot read config file: $cfg" >&2; return 1; }
    cfgjson=$(jq -c . "$cfg" 2>/dev/null) || { echo "render-rulebook: not valid JSON: $cfg" >&2; return 1; }
  fi
  body=$(jq -r --argjson cfg "$cfgjson" --arg scope "$scope" "$(render-rulebook-jq)" "$dec") || { echo "render-rulebook: render failed" >&2; return 1; }
  if [ -z "$out" ]; then
    printf '%s\n' "$body"
    return 0
  fi
  out=$(link-target "$out") || return 1
  # checksum of what was last written to this path, to tell it from a hand edit
  last="${dec%.json}.rulebook-written.$(printf '%s' "$out" | cksum | cut -d' ' -f1)"
  tmp=$(mktemp "$out.XXXXXX") || return 1
  if printf '%s\n' "$body" > "$tmp" && chmod 644 "$tmp"; then
    if [ -f "$out" ] && ! cmp -s "$out" "$tmp" && [ "$(cksum < "$out")" != "$(cat "$last" 2>/dev/null)" ]; then
      copy=$(keep-copy "$out") || { unlink "$tmp"; echo "render-rulebook: no copy of $out could be kept, so it was not written" >&2; return 1; }
      echo "render-rulebook: $out was not as last written from here; kept as $copy" >&2
    fi
    if mv "$tmp" "$out"; then
      cksum < "$out" > "$last" 2>/dev/null || true
      return 0
    fi
  fi
  unlink "$tmp" 2>/dev/null || true
  return 1
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  render-rulebook "$@"
fi
