#!/usr/bin/env bash
# memory-lint.sh — report-only lint of the context-budget caps and memory hygiene
# (T20261211-251553). Never edits or deletes anything.
#
# Usage:
#   memory-lint.sh [--memory-dir DIR] [--no-memory] [--repo-root DIR] [--today YYYY-MM-DD]
#
#   --memory-dir DIR  memory directory to lint (default: find-memory-dir.sh for the cwd)
#   --no-memory       skip the memory directory (CI lints only the repo files)
#   --repo-root DIR   also check DIR/.claude/CLAUDE.md (50 lines / 3 KB) and
#                     DIR/dev/guidelines.md (200 lines / 8 KB)
#   --today DATE      treat DATE as today for verify_by (default: the current date)
#
# Checks on a memory directory (*.md files):
#   CAP     all memory files together over 100 lines or 5 KB
#   MISSING a memory file (not MEMORY.md) without a `verify_by: YYYY-MM-DD` frontmatter line
#   BADDATE a verify_by value that is not YYYY-MM-DD
#   OVERDUE verify_by earlier than today
#   SECRET  credential-looking text (same patterns as hud/scripts/ledger.sh); only
#           file:line is printed, never the text
# Exit: 0 clean, 1 findings, 2 usage error.

memory-lint-main() {
  local mdir="" nomem=0 root="" today="" rc=0 here
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  while [ $# -gt 0 ]; do
    case "$1" in
      --memory-dir) mdir="${2:-}"; shift 2 || { echo "memory-lint: --memory-dir needs a value" >&2; return 2; } ;;
      --no-memory) nomem=1; shift ;;
      --repo-root) root="${2:-}"; shift 2 || { echo "memory-lint: --repo-root needs a value" >&2; return 2; } ;;
      --today) today="${2:-}"; shift 2 || { echo "memory-lint: --today needs a value" >&2; return 2; } ;;
      -h|--help) sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; return 0 ;;
      *) echo "memory-lint: unknown argument: $1" >&2; return 2 ;;
    esac
  done
  [ -n "$today" ] || today="$(date +%Y-%m-%d)"
  [[ "$today" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "memory-lint: --today must be YYYY-MM-DD" >&2; return 2; }

  local secret_re='gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(^|[^A-Za-z0-9_-])sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|xox[abpr]-[A-Za-z0-9-]{10,}|BEGIN [A-Z ]*PRIVATE KEY'

  if [ -n "$root" ]; then
    local pair f maxl maxb l b
    for pair in ".claude/CLAUDE.md:50:3072" "dev/guidelines.md:200:8192"; do
      IFS=: read -r f maxl maxb <<<"$pair"
      [ -f "$root/$f" ] || continue
      l=$(wc -l <"$root/$f" | tr -d ' '); b=$(wc -c <"$root/$f" | tr -d ' ')
      if [ "$l" -gt "$maxl" ] || [ "$b" -gt "$maxb" ]; then
        echo "CAP $f: $l lines / $b bytes (cap $maxl lines / $maxb bytes)"; rc=1
      fi
    done
  fi

  if [ "$nomem" -eq 0 ]; then
    if [ -z "$mdir" ]; then
      mdir="$(bash "$here/find-memory-dir.sh" 2>/dev/null)" || { echo "memory-lint: no memory directory; nothing to lint"; return $rc; }
    fi
    [ -d "$mdir" ] || { echo "memory-lint: not a directory: $mdir" >&2; return 2; }
    local files=() f tl=0 tb=0 l b v ln
    while IFS= read -r f; do files+=("$f"); done < <(find "$mdir" -maxdepth 1 -type f -name '*.md' | LC_ALL=C sort)
    for f in ${files[@]+"${files[@]}"}; do
      l=$(wc -l <"$f" | tr -d ' '); b=$(wc -c <"$f" | tr -d ' ')
      tl=$((tl + l)); tb=$((tb + b))
      if [ "$(basename "$f")" != "MEMORY.md" ]; then
        v=$(awk 'NR==1 && $0!="---" {exit} NR>1 && $0=="---" {exit} /^verify_by:/ {sub(/^verify_by:[ \t]*/,""); gsub(/["\047 \t\r]/,""); print; exit}' "$f")
        if [ -z "$v" ]; then
          echo "MISSING $(basename "$f"): no verify_by: YYYY-MM-DD frontmatter line"; rc=1
        elif ! [[ "$v" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]; then
          echo "BADDATE $(basename "$f"): verify_by is not YYYY-MM-DD"; rc=1
        elif [[ "$v" < "$today" ]]; then
          echo "OVERDUE $(basename "$f"): verify_by $v is before $today"; rc=1
        fi
      fi
      while IFS=: read -r ln _; do
        echo "SECRET $(basename "$f"):$ln: credential-looking text (not shown)"; rc=1
      done < <(grep -nE "$secret_re" "$f" 2>/dev/null)
    done
    if [ "$tl" -gt 100 ] || [ "$tb" -gt 5120 ]; then
      echo "CAP memory files total: $tl lines / $tb bytes (cap 100 lines / 5120 bytes)"; rc=1
    fi
  fi
  [ "$rc" -eq 0 ] && echo "memory-lint: ok"
  return $rc
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  memory-lint-main "$@"
fi
