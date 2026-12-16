#!/usr/bin/env bash
# migrate/scripts/release-checklist.sh — what the release gate needs, printed (T20261215-215382; rules: upgrades.md section 7).
#
#   release-checklist.sh <version> [--root <dir>] [--last-tag <tag>]
#   release-checklist.sh --report [--root <dir>]
#
# <version> is the release being cut (X.Y.Z, a leading v is allowed). Reads dev/DEPRECATIONS.md, `git tag` and
# `git diff <last tag> -- migrate/migrations` (working tree, untracked units included) of --root, which must be the top level
# of a git checkout (default: the repo this script lives in, so run it from the repo checkout, not the installed plugin); prints:
#   Due           rows whose removal falls at or below <version> and whose window is met: remove them or re-date them
#   Too early     rows due at <version> with no release between `since` and <version>: re-date or drop the removal
#   Leftover next rows still saying `since: next`: the bump PR fills in the version
#   Units added   migration units new since the last tag, each with its number checked (above the last tag, at most <version>)
#   Release notes skeleton: Deprecated, Removed, Migrations due, Owner steps after updating
# Exit 0 when nothing needs action, 1 when any Due, Too early, Leftover next or wrong unit number is listed (or the registry
# is malformed), 2 on a usage or git error.
# --report (first argument; T20261215-425450; for /retro and /ipm) needs no <version>: it reads the same registry against the
# latest release tag and prints "Overdue" (a row whose `remove in` release is already cut: a version at or below the latest tag,
# or `next MAJOR` with an X.0.0 tag newer than `since`) and "Waiting for a MAJOR" (every other row), plus "Registry problems"
# when the header is wrong, a row is malformed or a `remove in` is unreadable. --root defaults to the git checkout of the
# current directory in this mode. Exit 0 whatever it lists (it reports, the release step gates), 2 on a usage or git error. Read-only: it never tags, bumps a version, edits a file or pushes (it runs
# `bash <unit> title` for each added unit, as migrate.sh does, so --root is a checkout you trust). Bash 3.2 safe, sourceable.
set -euo pipefail

_RC_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_RC_US=$'\037'   # a field separator that is not whitespace, so empty registry cells survive `read`

function rc_usage() { printf 'usage: release-checklist.sh <version> [--root <dir>] [--last-tag <tag>] | --report [--root <dir>]\n' >&2; }

# rc_vnum X.Y.Z -> one integer that sorts like the version (each part below 1000); empty when not a version
function rc_vnum() {
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 0
  local a b c
  IFS=. read -r a b c <<<"$1"
  [[ ${#b} -le 3 && ${#c} -le 3 ]] || return 0
  printf '%s' $(( 10#$a * 1000000 + 10#$b * 1000 + 10#$c ))
}

# rc_tags <root>: "<number><TAB><version><TAB><tag>" per release tag, oldest first
function rc_tags() {
  local t
  git -C "$1" tag --list 2>/dev/null | while IFS= read -r t; do
    if [[ "$t" =~ v?([0-9]+\.[0-9]+\.[0-9]+)$ ]]; then
      printf '%s\t%s\t%s\n' "$(rc_vnum "${BASH_REMATCH[1]}")" "${BASH_REMATCH[1]}" "$t"
    fi
  done | sort -n
}

# rc_rows <registry file>: "H<US>cells" for the header, "R<US>cells" per row, "B<US>line" for a row with the wrong cell count
function rc_rows() {
  awk -F'|' -v US="$_RC_US" '
    function trim(s) { gsub(/^[ \t]+/, "", s); gsub(/[ \t]+$/, "", s); return s }
    /^[ \t]*\|/ {
      if (st == 0) {
        if (tolower(trim($2)) != "id") next
        st = 1; printf "H"; for (i = 2; i < NF; i++) printf "%s%s", US, tolower(trim($i)); printf "\n"; next
      }
      if (st == 1) { st = 2; next }
      if (NF != 10) { printf "B%s%d\n", US, NR; next }
      printf "R"; for (i = 2; i < NF; i++) printf "%s%s", US, trim($i); printf "\n"; next
    }
    st == 2 { exit }
  ' "$1"
}

# rc_sec <title> <body>: a section, "- none" when the body is empty
function rc_sec() { printf '\n## %s\n' "$1"; if [[ -n "$2" ]]; then printf '%s' "$2"; else printf -- '- none\n'; fi; }

# rc_report [--root <dir>]: the weekly view of the registry (see the header), read-only
function rc_report() {
  local root="" arg
  while [[ $# -gt 0 ]]; do
    arg="$1"; shift
    case "$arg" in
      --root) [[ $# -gt 0 ]] || { rc_usage; return 2; }; root="$1"; shift ;;
      -h|--help) rc_usage; return 0 ;;
      *) rc_usage; return 2 ;;
    esac
  done
  [[ -n "$root" ]] || root="$PWD"
  [[ -d "$root" ]] || { printf 'release-checklist: no such directory: %s\n' "$root" >&2; return 2; }
  root="$(cd "$root" && pwd -P)"
  local top; top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" || top=""
  [[ -n "$top" ]] || { printf 'release-checklist: not inside a git checkout: %s\n' "$root" >&2; return 2; }
  root="$(cd "$top" && pwd -P)"

  local tags latest_num="" latest_ver="" n v t
  tags="$(rc_tags "$root")"
  while IFS=$'\t' read -r n v t; do
    [[ -n "$n" ]] && { latest_num="$n"; latest_ver="$v"; }
  done <<<"$tags"

  local reg="$root/dev/DEPRECATIONS.md" rec kind id what use since remove_in task lineno rnum snum is_overdue
  local overdue="" waiting="" bad_registry="" header_ok=0
  if [[ -f "$reg" ]]; then
    while IFS= read -r rec; do
      kind="${rec%%"$_RC_US"*}"
      case "$kind" in
        H) [[ "$rec" == "H${_RC_US}id${_RC_US}what${_RC_US}kind${_RC_US}use instead${_RC_US}since${_RC_US}remove in${_RC_US}removal task${_RC_US}gate" ]] && header_ok=1 ;;
        B) lineno="${rec#B"$_RC_US"}"; bad_registry="$bad_registry- registry line $lineno does not have 8 cells (run the registry lint)"$'\n' ;;
        R)
          IFS="$_RC_US" read -r _ id what _ use since remove_in task _ <<<"$rec"
          is_overdue=0
          if [[ "$remove_in" = "next MAJOR" ]]; then
            snum="$(rc_vnum "$since")"
            if [[ -n "$snum" ]]; then
              while IFS=$'\t' read -r n v t; do
                [[ -n "$n" && "$v" =~ ^[0-9]+\.0\.0$ && "$n" -gt "$snum" ]] && is_overdue=1
              done <<<"$tags"
            fi
          else
            rnum="$(rc_vnum "$remove_in")"
            if [[ -z "$rnum" ]]; then bad_registry="$bad_registry- row $id: remove in '$remove_in' is neither \`next MAJOR\` nor a version"$'\n'; continue; fi
            [[ -n "$latest_num" && "$rnum" -le "$latest_num" ]] && is_overdue=1
          fi
          if [[ "$is_overdue" = 1 ]]; then
            overdue="$overdue- $id: $what; remove in $remove_in is cut (latest release $latest_ver) but the row still stands (task $task): remove it or re-date it with the reason written in the row"$'\n'
          else
            waiting="$waiting- $id: $what; remove in $remove_in, deprecated since $since; use instead: $use (task $task)"$'\n'
          fi ;;
      esac
    done < <(rc_rows "$reg")
    [[ "$header_ok" = 1 ]] || bad_registry="${bad_registry}- registry header is not: id | what | kind | use instead | since | remove in | removal task | gate"$'\n'
  fi

  printf '# Deprecation rows (latest release: %s)\n' "${latest_ver:-none found}"
  [[ -f "$reg" ]] || printf 'note: no dev/DEPRECATIONS.md under %s, no deprecation rows\n' "$root"
  rc_sec "Overdue" "$overdue"
  rc_sec "Waiting for a MAJOR" "$waiting"
  [[ -z "$bad_registry" ]] || rc_sec "Registry problems" "$bad_registry"
  return 0
}

function rc_check() {
  local version="" root="$_RC_HERE/../.." last_tag_arg="" arg
  while [[ $# -gt 0 ]]; do
    arg="$1"; shift
    case "$arg" in
      --root) [[ $# -gt 0 ]] || { rc_usage; return 2; }; root="$1"; shift ;;
      --last-tag) [[ $# -gt 0 ]] || { rc_usage; return 2; }; last_tag_arg="$1"; shift ;;
      -h|--help) rc_usage; return 0 ;;
      -*) rc_usage; return 2 ;;
      *) [[ -z "$version" ]] || { rc_usage; return 2; }; version="${arg#v}" ;;
    esac
  done
  local vnum; vnum="$(rc_vnum "$version")"
  [[ -n "$vnum" ]] || { rc_usage; return 2; }
  [[ -d "$root" ]] || { printf 'release-checklist: no such directory: %s\n' "$root" >&2; return 2; }
  root="$(cd "$root" && pwd -P)"
  local top; top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null)" || top=""
  [[ -n "$top" && "$top" = "$root" ]] || { printf 'release-checklist: --root must be the top level of a git checkout: %s\n' "$root" >&2; return 2; }

  local is_major=0 minor patch
  IFS=. read -r _ minor patch <<<"$version"
  [[ "$minor" = 0 && "$patch" = 0 ]] && is_major=1

  # last release before <version>
  local tags last_num="" last_ver="" last_tag="" n v t
  tags="$(rc_tags "$root")"
  if [[ -n "$last_tag_arg" ]]; then
    last_tag="$last_tag_arg"
    git -C "$root" rev-parse --verify --quiet "$last_tag^{commit}" >/dev/null || { printf 'release-checklist: --last-tag is not a commit or tag here: %s\n' "$last_tag" >&2; return 2; }
    [[ "$last_tag" =~ v?([0-9]+\.[0-9]+\.[0-9]+)$ ]] || { printf 'release-checklist: --last-tag must end in a version (X.Y.Z): %s\n' "$last_tag" >&2; return 2; }
    last_ver="${BASH_REMATCH[1]}"; last_num="$(rc_vnum "$last_ver")"
  elif [[ -n "$tags" ]]; then
    while IFS=$'\t' read -r n v t; do
      [[ "$n" -lt "$vnum" ]] && { last_num="$n"; last_ver="$v"; last_tag="$t"; }
    done <<<"$tags"
  fi

  local findings=0 due="" early="" leftover="" deprecated="" removed="" bad_registry=""
  local reg="$root/dev/DEPRECATIONS.md" kind rec
  local id what use since remove_in task lineno
  local snum rnum has_between
  if [[ -f "$reg" ]]; then
    local header_ok=0
    while IFS= read -r rec; do
      kind="${rec%%"$_RC_US"*}"
      case "$kind" in
        H) [[ "$rec" == "H${_RC_US}id${_RC_US}what${_RC_US}kind${_RC_US}use instead${_RC_US}since${_RC_US}remove in${_RC_US}removal task${_RC_US}gate" ]] && header_ok=1 ;;
        B) lineno="${rec#B"$_RC_US"}"; bad_registry="$bad_registry- registry line $lineno does not have 8 cells (run the registry lint)"$'\n' ;;
        R)
          IFS="$_RC_US" read -r _ id what _ use since remove_in task _ <<<"$rec"
          # Deprecated block: rows this release announces
          if [[ "$since" = next || "$since" = "$version" ]]; then deprecated="$deprecated- $id: $what; use instead: $use; removal in $remove_in (task $task)"$'\n'; fi
          if [[ "$since" = next ]]; then leftover="$leftover- $id: since is \`next\`; the bump PR sets it to $version"$'\n'; fi
          # due?
          local is_due=0
          if [[ "$remove_in" = "next MAJOR" ]]; then
            [[ "$is_major" = 1 ]] && is_due=1
          else
            rnum="$(rc_vnum "$remove_in")"
            if [[ -z "$rnum" ]]; then bad_registry="$bad_registry- row $id: remove in '$remove_in' is neither \`next MAJOR\` nor a version"$'\n'
            else
              [[ "$remove_in" =~ ^[0-9]+\.0\.0$ ]] || bad_registry="$bad_registry- row $id: remove in '$remove_in' must be an X.0.0 version (a MAJOR)"$'\n'
              [[ "$rnum" -le "$vnum" ]] && is_due=1
            fi
          fi
          if [[ "$is_due" = 1 ]]; then
            has_between=0; snum="$(rc_vnum "$since")"
            [[ "$since" = next || -n "$snum" ]] || bad_registry="$bad_registry- row $id: since '$since' is neither \`next\` nor a version"$'\n'
            if [[ -n "$snum" ]]; then
              while IFS=$'\t' read -r n v t; do
                [[ -n "$n" && "$n" -gt "$snum" && "$n" -lt "$vnum" ]] && has_between=1
              done <<<"$tags"
            fi
            removed="$removed- $id: $what (confirm it is gone)"$'\n'
            if [[ "$since" = next ]]; then :   # reported once, under Leftover next
            elif [[ "$has_between" = 1 ]]; then due="$due- $id: remove in $remove_in (task $task): remove it in this release or re-date it with the reason written in the row"$'\n'
            else early="$early- $id: remove in $remove_in but no release lies between $since and $version: re-date it or drop the removal"$'\n'; fi
          fi ;;
      esac
    done < <(rc_rows "$reg")
    [[ "$header_ok" = 1 ]] || bad_registry="${bad_registry}- registry header is not: id | what | kind | use instead | since | remove in | removal task | gate"$'\n'
  fi

  # units added since the last tag
  local units="" unit_findings="" files f base rel title mark
  if [[ -n "$last_tag" ]]; then
    files="$(git -C "$root" -c core.quotePath=false diff --name-only --no-renames --diff-filter=A "$last_tag" -- migrate/migrations)" \
      || { printf 'release-checklist: git diff against %s failed\n' "$last_tag" >&2; return 2; }
    files="$files"$'\n'"$(git -C "$root" -c core.quotePath=false ls-files --others --exclude-standard -- migrate/migrations)"   # not yet added to git still counts
  else
    files="$(cd "$root" && ls migrate/migrations/*.sh 2>/dev/null || true)"
  fi
  local installs="" migrations=""
  while IFS= read -r f; do
    [[ "$f" == migrate/migrations/*.sh && "${f#migrate/migrations/}" != */* ]] || continue   # top-level units only, as migrate.sh reads them
    base="$(basename "$f" .sh)"; rel="${base%%-*}"
    n="$(rc_vnum "$rel")"; mark="ok"
    if [[ -z "$n" ]]; then mark="WRONG NUMBER: name does not start with <release>-"
    elif [[ "$n" -gt "$vnum" ]]; then mark="WRONG NUMBER: $rel is above $version"
    elif [[ -n "$last_num" && "$n" -le "$last_num" ]]; then mark="WRONG NUMBER: $rel is not above the last release $last_ver"; fi
    title="$(bash "$root/$f" title </dev/null 2>/dev/null | head -n 1 || true)"; [[ -n "$title" ]] || title="$base"
    units="$units- $base: $title [$mark]"$'\n'
    [[ "$mark" = ok ]] || unit_findings="$unit_findings$base"$'\n'
    migrations="$migrations- $base: $title"$'\n'
    [[ "$base" == *install* ]] && installs="$installs- Install step: $base ($title); /migrate asks install or skip"$'\n'
  done <<<"$files"

  # print
  printf '# Release checklist for %s (last release: %s)\n' "$version" "${last_ver:-none found}"
  [[ -f "$reg" ]] || printf 'note: no dev/DEPRECATIONS.md under %s, no deprecation rows to check\n' "$root"
  [[ -n "$last_tag" ]] || printf 'note: no earlier release tag, every unit counts as added\n'
  rc_sec "Due" "$due"
  rc_sec "Too early" "$early"
  # shellcheck disable=SC2016  # the backticks are markdown, not a command substitution
  rc_sec 'Leftover `next`' "$leftover"
  rc_sec "Units added" "$units"
  [[ -z "$bad_registry" ]] || rc_sec "Registry problems" "$bad_registry"
  printf '\n## Release notes skeleton\n\n### Deprecated\n'
  [[ -n "$deprecated" ]] && printf '%s' "$deprecated" || printf -- '- none\n'
  printf '\n### Removed\n'
  [[ -n "$removed" ]] && printf '%s' "$removed" || printf -- '- none\n'
  printf '\n### Migrations due\n'
  [[ -n "$migrations" ]] && printf '%s' "$migrations" || printf -- '- none\n'
  printf '\n### Owner steps after updating\n'
  # shellcheck disable=SC2016
  printf '1. Update the plugin with `/plugin`.\n2. Reload or restart the session.\n3. Run `/migrate` until `/migrate status` shows every unit `ok`.\n4. Read these notes.\n'
  [[ -z "$installs" ]] || printf '%s' "$installs"
  printf '\nBy hand: every deprecation this batch adds has a row (git log %s..HEAD).\n' "${last_tag:-<first commit>}"

  [[ -z "$due$early$leftover$unit_findings$bad_registry" ]] || findings=1
  return "$findings"
}

# Run only if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  if [[ "${1:-}" = "--report" ]]; then shift; rc_report "$@"; else rc_check "$@"; fi
fi
