#!/usr/bin/env bash
# secrets-check.sh — pre-PR secret-handling check on a branch's diff.
#
# Usage: secrets-check.sh [base-ref]      (default origin/main)
#
# Runs the repo's scripts/lint-secret-handling.sh --diff <base> when present.
# Otherwise runs a rough built-in grep set on the ADDED lines of the merge-base
# diff, including staged, unstaged and untracked files
# and prints only `fallback: <rule>: diff line <n>` -- never the matched line or
# value, so nothing secret reaches a transcript. Reports only; never edits.
#
# Exit: 0 clean, 1 findings, 2 usage / not a git repo / base unresolved.
# Sourceable: defines functions only; runs only when executed directly.
set -euo pipefail

function secrets-check-fallback() {
  local base=${1:-origin/main} rule re n=0 hits
  local -a rules=(
    "token-literal|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[abprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|hooks\\.slack\\.com/services/"
    "cmdline-secret|--(token|password)[ =]+[^ -]|curl .*-u +[^ :]+:[^ ]+|docker login .*-p +[^ ]+"
    "token-literal|(TOKEN|SECRET|PASSWORD|API_?KEY)[A-Z_]*=[A-Za-z0-9+_-]{16,}"
  )
  local diff raw add
  local mb f
  local -x LC_ALL=C # bytes, not characters: a tool that stops at a byte that is no UTF-8 reads as no match
  # committed + staged + unstaged tracked changes against the merge-base, plus untracked files.
  # Plain text whatever the git config says: colour or an external diff driver would leave no added line to read.
  mb="$(git merge-base "$base" HEAD)" && raw="$(git diff --no-color --no-ext-diff --no-textconv "$mb" -U0)" \
    && git ls-files -o -z --exclude-standard >/dev/null || { echo "secrets-check: could not read the diff; nothing was checked" >&2; return 2; }
  diff="$(printf '%s\n' "$raw" | grep -E '^\+[^+]|^\+$' || true)"
  # NUL-separated: a quoted name (any non-ASCII one by default) is no file and would be skipped
  while IFS= read -r -d '' f; do
    [[ -f "$f" ]] || continue
    add="$(LC_ALL=C sed 's/^/+/' "$f")" ||{ echo "secrets-check: cannot read an untracked file; nothing was checked: $f" >&2; return 2; }
    diff+=$'\n'"$add"
  done < <(git ls-files -o -z --exclude-standard)
  local entry
  for entry in "${rules[@]}"; do
    rule=${entry%%|*}
    re=${entry#*|}
    hits="$(printf '%s\n' "$diff" | grep -nE -- "$re" | cut -d: -f1 || true)"
    for n in $hits; do
      echo "fallback: ${rule}: added-line index ${n}"
      found=1
    done
  done
}

# Names + PII half (d96): the private alias list lives OUTSIDE the repo
# (SENSITIVE_NAMES_DENYLIST_FILE, SENSITIVE_NAMES_DENYLIST or
# ~/.config/ccxp/sensitive-aliases); never printed. Fail-soft when unset.
function secrets-check-names() {
  local base=${1:-origin/main} eng
  eng="$(dirname "${BASH_SOURCE[0]}")/../../gcpr/scripts/sensitivity_check.py"
  [[ -f "$eng" ]] && command -v python3 >/dev/null 2>&1 || return 0
  python3 "$eng" --pii --base-ref "$base"
}

function secrets-check() {
  local base=${1:-origin/main} root found=0
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "secrets-check: not a git repo" >&2; return 2; }
  git rev-parse --verify --quiet "${base}^{commit}" >/dev/null || { echo "secrets-check: base ref '${base}' does not resolve" >&2; return 2; }
  cd "$root"
  if [[ -f scripts/lint-secret-handling.sh ]]; then
    if [[ -n "$(git status --porcelain)" ]]; then
      echo "secrets-check: warning: uncommitted changes are not covered by the repo lint's --diff (it reads ${base}...HEAD); commit first" >&2
    fi
    local rc=0 nrc=0
    bash scripts/lint-secret-handling.sh --diff "$base" || rc=$?
    secrets-check-names "$base" || nrc=$?
    (( rc )) && return "$rc"
    return "$nrc"
  fi
  echo "secrets-check: no scripts/lint-secret-handling.sh here; using the rough built-in fallback" >&2
  secrets-check-fallback "$base" || return 2
  local nrc=0
  secrets-check-names "$base" || nrc=$?
  if (( found )); then
    echo "secrets-check: findings (values withheld); fix by moving the secret to stdin, --token-file or op run" >&2
    return 1
  fi
  (( nrc )) && return "$nrc"
  echo "secrets-check: clean (fallback grep set)"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  secrets-check "$@"
fi
