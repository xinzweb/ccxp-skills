#!/usr/bin/env bash
# _session/lint_probe.sh — does the TARGET repo's task lint accept a frontmatter key?
# (T20261216-857937). The claim step writes tooling keys (claimed_role, claimed_session,
# claimed_takeover_from); a consumer that pins an older lint_tasks.py rejects an unknown
# key, which turns its claim PR red. Ask before writing.
#
#   lint_probe_allows <task-file> <key>
#     0  write the key: the lint allows it, or no lint was found (as before this probe)
#     1  skip the key: the lint rejects it, or was found but cannot be loaded
#        (one stderr line names the source)
#
# Where the lint comes from, first match wins:
#   1. a vendored lint_tasks.py in the task file's repo;
#   2. the `<owner>/<repo>/actions/lint-tasks@<ref>` named in .github/workflows/*.yml,
#      its repo-conventions/scripts/lint_tasks.py read at that ref (`gh api`;
#      LINT_PROBE_GIT_DIR=<local git repo> reads it with `git show` instead: tests, offline).
# The ALLOWED set is read with `ast` (python3 -I): the lint is never executed.

_lp_log() { printf '%s\n' "$*" >&2; }

# Prints the path of a readable copy of the target lint on stdout and a label on fd 3,
# or nothing when the repo has no lint. Returns 2 when a lint is named but cannot be read.
_lp_find() {
  local root="$1" tmp="$2" f uses slug ref body
  f="$(find "$root" -maxdepth 6 -name lint_tasks.py -not -path '*/.git/*' -not -path '*/node_modules/*' 2>/dev/null | sort | head -1)"
  if [ -n "$f" ]; then printf '%s' "$f"; printf 'vendored %s' "${f#"$root"/}" >&3; return 0; fi
  [ -d "$root/.github/workflows" ] || return 0
  uses="$(cat "$root"/.github/workflows/*.y*ml 2>/dev/null \
    | grep -oE '[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/actions/lint-tasks@[^[:space:]"'"'"']+' | head -1)"
  [ -n "$uses" ] || return 0
  slug="${uses%%/actions/*}"; ref="${uses##*@}"
  printf '%s@%s' "$slug" "$ref" >&3
  if [ -n "${LINT_PROBE_GIT_DIR:-}" ]; then
    git -C "$LINT_PROBE_GIT_DIR" show "$ref:repo-conventions/scripts/lint_tasks.py" >"$tmp" 2>/dev/null || return 2
  else
    command -v gh >/dev/null 2>&1 || return 2
    body="$(gh api -H 'Accept: application/vnd.github.raw' "repos/$slug/contents/repo-conventions/scripts/lint_tasks.py?ref=$ref" 2>/dev/null)" || return 2
    printf '%s\n' "$body" >"$tmp"
  fi
  [ -s "$tmp" ] || return 2
  printf '%s' "$tmp"
}

lint_probe_allows() {
  local file="${1:-}" key="${2:-}" root tmp src label rc
  [ -n "$file" ] && [ -n "$key" ] || { _lp_log "usage: lint_probe_allows <task-file> <key>"; return 0; }
  root="$(git -C "$(dirname "$file")" rev-parse --show-toplevel 2>/dev/null)" || return 0
  tmp="$(mktemp "${TMPDIR:-/tmp}/lint-probe.XXXXXX")" || return 0
  label="$(mktemp "${TMPDIR:-/tmp}/lint-probe-label.XXXXXX")" || { rm -f "$tmp"; return 0; }
  src="$(_lp_find "$root" "$tmp" 3>"$label")"; rc=$?
  local what; what="$(cat "$label" 2>/dev/null)"; rm -f "$label"
  if [ "$rc" -eq 2 ]; then
    _lp_log "task_claim: skipping $key: the task lint ($what) could not be read, so it is not known to allow it"
    rm -f "$tmp"; return 1
  fi
  [ -n "$src" ] || { rm -f "$tmp"; return 0; }
  python3 -I - "$src" "$key" <<'PY'
import ast, sys
path, key = sys.argv[1], sys.argv[2]
try:
    tree = ast.parse(open(path, encoding="utf-8").read())
except Exception:
    sys.exit(3)
keys, found = set(), False
for n in ast.walk(tree):
    if isinstance(n, ast.Assign):
        names = {t.id for t in n.targets if isinstance(t, ast.Name)}
        if names & {"ALLOWED", "REQUIRED"}:
            found = found or "ALLOWED" in names
            keys |= {c.value for c in ast.walk(n.value) if isinstance(c, ast.Constant) and isinstance(c.value, str)}
sys.exit(0 if found and key in keys else (1 if found else 3))
PY
  rc=$?
  rm -f "$tmp"
  case "$rc" in
    0) return 0 ;;
    1) _lp_log "task_claim: skipping $key: the task lint of this repo ($what) does not allow it; bump the pinned lint to add it"; return 1 ;;
    *) _lp_log "task_claim: skipping $key: the task lint ($what) could not be loaded"; return 1 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then lint_probe_allows "$@"; fi
