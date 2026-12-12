#!/usr/bin/env bash
# pin.sh — edit the `## Pins` section of a hub repo's dev/HUB.md through a PR (T20261212-183657).
#
#   pin.sh pin   <ref> [--before <ref>] [--note <text>]   add a pin, or move/re-note an existing one
#   pin.sh top   <ref>                                    pin <ref> at rank 1
#   pin.sh unpin <ref>
#     <ref>  <repo>:T<id>  (repo = member name or owner/repo), or a bare T<id> = the cwd repo's name
#   options: --hub-repo <owner/repo>  --clone-url <url>  --base <branch>  --dry-run
#
# Hub repo, first hit wins: --hub-repo, env CCXP_HUB_REPO, `git config ccxp.hubRepo` of the cwd repo,
# the cwd repo itself when its origin default branch carries dev/HUB.md. The hub is cloned fresh into a
# temp dir (never the cwd repo or a member), edited there, pushed on a pin/* branch and opened as a PR
# with _gh/land.sh; the temp clone is removed on exit.
# Env: PIN_GIT (git command for the clone, default _gh/git.sh), LAND_GIT / LAND_GH (see land.sh).
# Exit: 0 PR opened (URL on stdout) | 2 usage / no hub / no HUB.md | 3 nothing to change |
#       4 repo is not a hub member | 5 --before target not pinned | other: land.sh's.
# bash 3.2 safe. Sourceable; the CLI runs only under the guard at the bottom.
set -euo pipefail

PIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PIN_ROOT="$(cd "$PIN_DIR/../.." && pwd)"
# shellcheck source=../../todo/scripts/todo-hub.sh
source "$PIN_ROOT/todo/scripts/todo-hub.sh"

PIN_PPAT='^[-*][[:space:]]+([A-Za-z0-9_./-]+):(T[0-9]+-[0-9]+)([[:space:]]+(—|--|-)[[:space:]]+(.*))?[[:space:]]*$'

function pin-err() { printf 'pin: %s\n' "$*" >&2; }

# pin-key <repo-part> <id> — case-folded repo name plus id, the identity of a pin.
function pin-key() { printf '%s|%s' "$(printf '%s' "${1##*/}" | tr '[:upper:]' '[:lower:]')" "$2"; }

# pin-slug-of-url <url> — owner/repo of a git remote URL, empty when it has no owner/repo tail.
function pin-slug-of-url() {
  local u="${1%/}"; u="${u%.git}"
  [[ "$u" =~ [:/]([^/:]+/[^/:]+)$ ]] && printf '%s' "${BASH_REMATCH[1]}"
  return 0
}

# pin-parse-ref <ref> — prints "<repo> <id>"; bare T<id> takes the cwd repo's name. rc 2 when malformed.
function pin-parse-ref() {
  local ref="$1" url slug
  if [[ "$ref" =~ ^([A-Za-z0-9_./-]+):(T[0-9]+-[0-9]+)$ ]]; then
    printf '%s %s' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
  elif [[ "$ref" =~ ^T[0-9]+-[0-9]+$ ]]; then
    url="$(git remote get-url origin 2>/dev/null || true)"; slug="$(pin-slug-of-url "$url")"
    [ -n "$slug" ] || { pin-err "bare $ref needs the cwd repo to have an origin remote; use <repo>:$ref"; return 2; }
    printf '%s %s' "${slug##*/}" "$ref"
  else
    pin-err "not a task reference (expected <repo>:T<yyyymmdd>-<nnnnnn> or T<id>): $ref"; return 2
  fi
}

# pin-hub-slug <flag-value> — owner/repo of the hub. rc 2 when none resolves.
function pin-hub-slug() {
  local s="${1:-${CCXP_HUB_REPO:-}}" ref url
  [ -n "$s" ] || s="$(git config --get ccxp.hubRepo 2>/dev/null || true)"
  if [ -z "$s" ]; then
    for ref in origin/main origin/master; do
      if git cat-file -e "$ref:dev/HUB.md" 2>/dev/null; then
        url="$(git remote get-url origin 2>/dev/null || true)"; s="$(pin-slug-of-url "$url")"; break
      fi
    done
  fi
  [ -n "$s" ] || { pin-err "no hub repo: pass --hub-repo <owner/repo>, set CCXP_HUB_REPO, or git config ccxp.hubRepo"; return 2; }
  printf '%s' "$s"
}

# pin-edit <in> <out> <verb> <repo> <id> <before-repo> <before-id> <note> — rewrites the Pins section.
# rc 0 written | 3 unpin of an absent pin | 5 --before target not pinned.
function pin-edit() {
  local in="$1" out="$2" verb="$3" repo="$4" id="$5" brepo="$6" bid="$7" note="$8"
  local -a lines=() pidx=() pkey=() pline=() pnote=()
  local crlf=0 l n i h=-1 fence="" marker x=-1 tkey bkey ins=-1 newline orepo="$repo" k j
  grep -q $'\r' "$in" && crlf=1
  while IFS= read -r l || [ -n "$l" ]; do lines+=("${l%$'\r'}"); done <"$in"
  n=${#lines[@]}
  for ((i = 0; i < n; i++)); do
    l="${lines[i]}"; marker="${l#"${l%%[![:space:]]*}"}"; marker="${marker:0:3}"
    case "$marker" in '```'|'~~~') if [ -z "$fence" ]; then fence="$marker"; elif [ "$fence" = "$marker" ]; then fence=""; fi; continue ;; esac
    [ -z "$fence" ] || continue
    if [ "$h" -lt 0 ]; then
      if [[ "$l" =~ ^##[[:space:]]+[Pp][Ii][Nn][Ss][[:space:]]*$ ]]; then h=$i; fi
    elif [[ "$l" =~ ^#+[[:space:]] ]]; then break
    elif [[ "$l" =~ $PIN_PPAT ]]; then
      pidx+=("$i"); pkey+=("$(pin-key "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}")"); pline+=("${BASH_REMATCH[1]}"); pnote+=("${BASH_REMATCH[5]:-}")
    fi
  done
  tkey="$(pin-key "$repo" "$id")"; bkey=""; [ -z "$bid" ] || bkey="$(pin-key "$brepo" "$bid")"
  for ((k = 0; k < ${#pidx[@]}; k++)); do [ "${pkey[k]}" = "$tkey" ] && { x="${pidx[k]}"; [ -n "$note" ] || note="${pnote[k]}"; orepo="${pline[k]}"; break; }; done
  if [ "$verb" = unpin ]; then
    [ "$x" -ge 0 ] || return 3
    for ((i = 0; i < n; i++)); do
      [ "$i" -ne "$x" ] || continue
      # the removed bullet sat between two blank lines: keep one of them
      if [ "$i" -eq $((x + 1)) ] && [ -z "${lines[i]}" ] && [ "$x" -gt 0 ] && [ -z "${lines[x-1]}" ]; then continue; fi
      printf '%s\n' "${lines[i]}"
    done >"$out"
    if [ "$crlf" -eq 1 ]; then sed 's/$/\r/' "$out" >"$out.crlf" && mv "$out.crlf" "$out"; fi
    return 0
  fi
  newline="- ${orepo}:${id}"; [ -z "$note" ] || newline="$newline — $note"
  # target slot: before --before / before the first pin (top) / after the last pin; indices are of the original lines
  if [ -n "$bkey" ]; then
    for ((k = 0; k < ${#pidx[@]}; k++)); do [ "${pkey[k]}" = "$bkey" ] && [ "${pidx[k]}" -ne "$x" ] && { ins="${pidx[k]}"; break; }; done
    [ "$ins" -ge 0 ] || { pin-err "--before target is not pinned: $brepo:$bid"; return 5; }
  elif [ "$verb" = top ]; then
    for ((k = 0; k < ${#pidx[@]}; k++)); do [ "${pidx[k]}" -ne "$x" ] && { ins="${pidx[k]}"; break; }; done
  fi
  if [ "$ins" -lt 0 ]; then
    for ((k = 0; k < ${#pidx[@]}; k++)); do [ "${pidx[k]}" -ne "$x" ] && ins=$((pidx[k] + 1)); done
  fi
  {
    if [ "$h" -lt 0 ]; then
      for ((i = 0; i < n; i++)); do printf '%s\n' "${lines[i]}"; done
      if [ "$n" -gt 0 ] && [ -n "${lines[n-1]}" ]; then printf '\n'; fi
      printf '## Pins\n\n%s\n' "$newline"
    elif [ "$ins" -lt 0 ]; then
      # no other pin: bullet right under the heading, a blank line either side
      for ((i = 0; i <= h; i++)); do printf '%s\n' "${lines[i]}"; done
      printf '\n%s\n' "$newline"
      j=$((h + 1))
      while [ "$j" -lt "$n" ] && { [ -z "${lines[j]}" ] || [ "$j" -eq "$x" ]; }; do j=$((j + 1)); done
      if [ "$j" -lt "$n" ]; then printf '\n'; fi
      for ((i = j; i < n; i++)); do [ "$i" -eq "$x" ] || printf '%s\n' "${lines[i]}"; done
    else
      for ((i = 0; i < n; i++)); do
        [ "$i" -ne "$ins" ] || printf '%s\n' "$newline"
        [ "$i" -eq "$x" ] || printf '%s\n' "${lines[i]}"
      done
      [ "$ins" -lt "$n" ] || printf '%s\n' "$newline"
    fi
  } >"$out"
  if [ "$crlf" -eq 1 ]; then sed 's/$/\r/' "$out" >"$out.crlf" && mv "$out.crlf" "$out"; fi
}

# pin-section <file> — the Pins section as written, for --dry-run.
function pin-section() { awk '/^##[ \t]+[Pp][Ii][Nn][Ss][ \t]*$/ {p=1} p && /^#/ && !/^##[ \t]+[Pp][Ii][Nn][Ss]/ {exit} p' "$1"; }

function pin-main() {
  local verb="${1:-}" ref="" before="" note="" hub_repo="" url="" base="" dry=0 rc=0
  [ $# -gt 0 ] && shift
  case "$verb" in
    pin|top|unpin) ;;
    *) pin-err "usage: pin.sh pin|top|unpin <repo>:T<id> [--before <ref>] [--note <text>] [--hub-repo <o/r>] [--clone-url <url>] [--base <br>] [--dry-run]"; return 2 ;;
  esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --before|--note|--hub-repo|--clone-url|--base)
        [ $# -ge 2 ] || { pin-err "$1 needs a value"; return 2; }
        case "$1" in --before) before="$2" ;; --note) note="$2" ;; --hub-repo) hub_repo="$2" ;; --clone-url) url="$2" ;; --base) base="$2" ;; esac
        shift ;;
      --dry-run) dry=1 ;;
      -*) pin-err "unknown option: $1"; return 2 ;;
      *) [ -z "$ref" ] || { pin-err "one task reference only (got: $ref and $1)"; return 2; }; ref="$1" ;;
    esac
    shift
  done
  [ -n "$ref" ] || { pin-err "missing task reference"; return 2; }
  case "$note" in *$'\n'*|*$'\r'*) pin-err "--note must be a single line"; return 2 ;; esac
  [ "$verb" = pin ] || [ -z "$before$note" ] || { pin-err "--before and --note belong to the pin verb"; return 2; }
  local repo id brepo="" bid="" parsed slug scratch clone git_cmd member ok=0 f
  parsed="$(pin-parse-ref "$ref")" || return 2; repo="${parsed% *}"; id="${parsed#* }"
  if [ -n "$before" ]; then parsed="$(pin-parse-ref "$before")" || return 2; brepo="${parsed% *}"; bid="${parsed#* }"; fi
  [ -z "$before" ] || [ "$(pin-key "$brepo" "$bid")" != "$(pin-key "$repo" "$id")" ] || { pin-err "--before names the task being pinned"; return 2; }
  slug="$(pin-hub-slug "$hub_repo")" || return 2
  [ -n "$url" ] || url="git@github.com:$slug.git"
  scratch="$(mktemp -d "${TMPDIR:-/tmp}/pin-hub.XXXXXX")"
  # shellcheck disable=SC2064  # expand now: $scratch is local and gone when the EXIT trap fires
  trap "rm -rf '$scratch'" EXIT
  clone="$scratch/hub"
  git_cmd="${PIN_GIT:-bash $PIN_ROOT/_gh/git.sh}"
  # shellcheck disable=SC2086  # PIN_GIT is a command line, split on purpose
  $git_cmd clone -q --depth 1 -- "$url" "$clone" >&2 || { pin-err "cannot clone the hub ($slug)"; return 2; }
  [ -f "$clone/dev/HUB.md" ] || { pin-err "no dev/HUB.md in $slug"; return 2; }
  if [ -z "$(git -C "$clone" config user.email || true)" ]; then
    git -C "$clone" config user.email "pin-helper@users.noreply.github.com"; git -C "$clone" config user.name "pin-helper"
  fi
  if [ "$verb" != unpin ]; then
    while IFS=$'\t' read -r _ member _; do
      [ -n "$member" ] || continue
      if [ "$(printf '%s' "$member" | tr '[:upper:]' '[:lower:]')" = "$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')" ] \
        || [ "$(printf '%s' "${member##*/}" | tr '[:upper:]' '[:lower:]')" = "$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')" ]; then ok=1; fi
    done < <(hub-parse "$clone/dev/HUB.md" | awk -F'\t' '$1 == "M"')
    [ "$ok" -eq 1 ] || { pin-err "$repo is not a member of $slug (dev/HUB.md ## Members)"; return 4; }
  fi
  f="$scratch/HUB.new"
  pin-edit "$clone/dev/HUB.md" "$f" "$verb" "$repo" "$id" "$brepo" "$bid" "$note" || rc=$?
  if [ "$rc" -eq 3 ]; then pin-err "nothing to change: $repo:$id is not pinned"; return 3; fi
  [ "$rc" -eq 0 ] || return "$rc"
  if cmp -s "$f" "$clone/dev/HUB.md"; then pin-err "nothing to change: $verb $repo:$id is already in place"; return 3; fi
  cp "$f" "$clone/dev/HUB.md"
  local title="chore(hub): $verb $repo:$id"
  if [ "$dry" -eq 1 ]; then printf 'PR title: %s\n\n' "$title"; pin-section "$clone/dev/HUB.md"; return 0; fi
  pin-warn-not-open "$clone" "$id"
  [ -n "$base" ] || base="$(git -C "$clone" rev-parse --abbrev-ref HEAD)"
  local branch slugpart
  slugpart="$(printf '%s-%s' "$repo" "$id" | tr -c 'A-Za-z0-9._-' '-')"
  branch="pin/$verb-$slugpart-$(date +%Y%m%d-%H%M%S)"
  (cd "$clone" && bash "$PIN_ROOT/_gh/land.sh" --branch "$branch" --base "$base" --message "$title" --title "$title" \
    --body "Pin change for the hub ranking (\`dev/HUB.md\`, \`## Pins\`): $verb \`$repo:$id\`${note:+ — $note}. Opened by the /pin helper; review the one-line diff." -- dev/HUB.md)
}

# pin-warn-not-open <clone> <id> — best effort: warn when the local registry shows the task is not open.
function pin-warn-not-open() {
  local clone="$1" id="$2" w
  w="$(bash "$PIN_ROOT/todo/scripts/todo-hub.sh" --hub "$clone" --worktree --json 2>/dev/null \
    | jq -r --arg id "$id" '.warnings[]? | select(contains($id) and contains("not an open task"))' 2>/dev/null || true)"
  [ -z "$w" ] || printf 'pin: warning: %s\n' "$w" >&2
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  pin-main "$@"
fi
