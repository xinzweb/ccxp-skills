#!/usr/bin/env bash
# refresh.sh <T<id>|PR#|issue#> [--since <ref|date>] [--repo-root DIR] [--max-changes N]
#
# Read-only report: what changed in the repo since the item was last touched,
# which repo paths cited in the item now look stale, and the skill catalog
# (for the model's suggestion pass). Never writes to the item.
set -uo pipefail

USAGE="usage: refresh.sh <T<id>|PR#|issue#> [--since <ref|date>] [--repo-root DIR] [--max-changes N]"

REFRESH_SKILLS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

function refresh-die() { echo "refresh: $*" >&2; exit "${2:-2}"; }

# Text and last-touched timestamp for a PR or issue number via gh (PR first).
function refresh-gh-item() {
  local n="$1" json kind=pr
  command -v gh >/dev/null 2>&1 || refresh-die "gh not found; cannot read #$n" 3
  json="$(gh pr view "$n" --json body,comments,updatedAt 2>/dev/null)" || {
    kind=issue
    json="$(gh issue view "$n" --json body,comments,updatedAt 2>/dev/null)" \
      || refresh-die "#$n is neither a PR nor an issue (or gh failed)" 3
  }
  REFRESH_KIND="$kind"
  REFRESH_TS="$(jq -r '.updatedAt' <<<"$json")"
  REFRESH_TEXT="$(jq -r '.body, (.comments[]?.body)' <<<"$json")"
}

# Baseline commit: --since ref, else commit at or before a timestamp.
function refresh-baseline-from() {
  local spec="$1" c
  if c="$(git rev-parse --verify -q "${spec}^{commit}" 2>/dev/null)"; then
    printf '%s' "$c"; return
  fi
  # a date must parse as one; a typo must not silently become HEAD
  [ -n "$(date -d "$spec" +%s 2>/dev/null || date -j -f %Y-%m-%d "${spec%%[T ]*}" +%s 2>/dev/null)" ] \
    || { echo "refresh: --since: not a commit or a date: $spec" >&2; return 2; }
  c="$(git rev-list -1 --before="$spec" HEAD 2>/dev/null)"
  [ -n "$c" ] || c="$(git rev-list --max-parents=0 HEAD | tail -1)"
  printf '%s' "$c"
}

# Cited repo paths (optionally with :line) found in the text, one per line.
function refresh-citations() {
  sed -E 's#[a-z]+://[^[:space:])>]*##g' <<<"$1" \
    | grep -oE '[A-Za-z0-9_.][A-Za-z0-9_./-]*\.[A-Za-z0-9]+(:[0-9]+([,-][0-9]+)*)?' \
    | sort -u
}

function refresh-main() {
  local id="" since="" root="." maxc=30
  while [ $# -gt 0 ]; do
    case "$1" in
      --since) since="${2:-}"; [ -n "$since" ] || refresh-die "$USAGE"; shift 2 ;;
      --repo-root) root="${2:-}"; [ -n "$root" ] || refresh-die "$USAGE"; shift 2 ;;
      --max-changes) maxc="${2:-}"; shift 2 ;;
      -h|--help) echo "$USAGE"; return 0 ;;
      -*) refresh-die "$USAGE" ;;
      *) [ -z "$id" ] || refresh-die "$USAGE"; id="$1"; shift ;;
    esac
  done
  [ -n "$id" ] || refresh-die "$USAGE"
  cd "$root" 2>/dev/null || refresh-die "bad --repo-root: $root"
  git rev-parse --git-dir >/dev/null 2>&1 || refresh-die "not a git repo: $root" 3
  [[ "$maxc" =~ ^[0-9]+$ ]] || refresh-die "$USAGE"

  local text="" ts="" kind="" selffile="" base note=""
  id="${id#\#}"
  if [[ "$id" =~ ^T[0-9]{8}-[0-9]+$ ]]; then
    kind=task
    selffile="$(ls dev/TODO/"$id"-*.md dev/JOURNAL/*-"$id"-*.md 2>/dev/null | head -1)"
    [ -n "$selffile" ] || refresh-die "no task file for $id under dev/TODO or dev/JOURNAL" 3
    text="$(cat "$selffile")"
    base="$(git log -1 --format=%H -- "$selffile" 2>/dev/null)"
    [ -n "$base" ] || { base="$(git rev-parse HEAD)"; note=" (task file has no commits yet: baseline is HEAD)"; }
  elif [[ "$id" =~ ^[0-9]+$ ]]; then
    refresh-gh-item "$id"; kind="$REFRESH_KIND"; text="$REFRESH_TEXT"; ts="$REFRESH_TS"
    base="$(refresh-baseline-from "$ts")" || exit $?
  else
    refresh-die "$USAGE"
  fi
  [ -z "$since" ] || { base="$(refresh-baseline-from "$since")" || exit $?; note=" (from --since $since)"; }
  [ -n "$base" ] || refresh-die "could not resolve a baseline commit" 3

  echo "## SINCE"
  echo "item: $id ($kind)${selffile:+ file=$selffile}"
  echo "baseline: $(git log -1 --format='%h %ci %s' "$base")$note"
  echo "head: $(git log -1 --format='%h %ci %s' HEAD)"

  echo
  echo "## CHANGES"
  local total files
  total="$(git rev-list --count "$base"..HEAD)"
  files="$(git diff --name-only "$base" HEAD | wc -l | tr -d ' ')"
  echo "$total commits, $files files changed since baseline"
  git log --oneline "$base"..HEAD | head -n "$maxc"
  [ "$total" -le "$maxc" ] || echo "... $((total - maxc)) more (raise --max-changes)"

  echo
  echo "## STALE"
  local c path line status n=0 hint
  while IFS= read -r c; do
    [ -n "$c" ] || continue
    path="${c%%:*}"; line=""
    [ "$path" = "$c" ] || line="${c#*:}"
    [ "$path" = "$selffile" ] && continue
    if [ -e "$path" ]; then
      git diff --quiet "$base" HEAD -- "$path" 2>/dev/null && continue
      if [ -n "$line" ]; then status="drifted"; else status="changed"; fi
    elif git cat-file -e "$base:$path" 2>/dev/null; then
      status="gone"
    else
      continue   # never a repo path at the baseline: not a citation
    fi
    hint=""
    if [ "$status" = "gone" ]; then
      hint="$(git log --diff-filter=R --name-status --format= "$base"..HEAD 2>/dev/null \
        | awk -F'\t' -v p="$path" '$1 ~ /^R/ && $2 == p {print $3; exit}')"
      [ -z "$hint" ] || hint=" (renamed to $hint)"
    fi
    echo "$status  $c$hint"
    n=$((n+1))
  done < <(refresh-citations "$text")
  [ "$n" -gt 0 ] || echo "none"

  echo
  echo "## SKILLS"
  local f name desc
  for f in "$REFRESH_SKILLS_ROOT"/*/SKILL.md; do
    [ -e "$f" ] || continue
    name="$(sed -n 's/^name:[[:space:]]*//p' "$f" | head -1)"
    desc="$(sed -n 's/^description:[[:space:]]*//p' "$f" | head -1 | cut -c1-110)"
    [ -z "$name" ] || echo "$name: $desc"
  done
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  refresh-main "$@"
fi
