#!/usr/bin/env bash
# secrets-check.sh — pre-PR secret-handling check on a branch's diff.
#
# Usage: secrets-check.sh [base-ref]      (default origin/main)
#
# Runs the repo's scripts/lint-secret-handling.sh --diff <base> when present.
# Otherwise runs a rough built-in grep set on all a push would publish: the lines
# added by EVERY commit in <base>..HEAD (a merge: its own changes) and the commit
# messages, plus the staged, unstaged and untracked text. It prints only
# `fallback: <rule>: <file>:<line> [(staged)|(commit <sha>)]` -- never the matched
# line or value, so nothing secret reaches a transcript. Reports only; never edits.
#
# Exit: 0 clean, 1 findings, 2 usage / not a git repo / base unresolved / a part
# could not be read (the names half included).
# Sourceable: defines functions only; runs only when executed directly.
set -euo pipefail

# A quoted value given to a secret-named key, in code or config. Judged match by match, so
# ordinary text stays quiet: the value needs a letter and a digit and may not be a reference.
function secrets-check-quoted() {
  local q="[\"'\`]" n match matches name val re label
  local key="(password|passwd|passphrase|pwd|secret|token|api[_-]?key|private[_-]?key|access[_-]?key)"
  # = : := => || ??, a type before the = (TS, Python, Rust, Go), or the next argument of a call
  local typed=":[[:space:]]*&?[A-Za-z_][]A-Za-z0-9_.|&<>[ ]*=|string[[:space:]]*="
  local assign="\\\\?[\"']?\\]?[[:space:]]*(=>|:=|=|:|\\|\\||\\?\\?|${typed})"
  local argument="\\\\?[\"'][[:space:]]*,"
  re="${key}(s|[_-]?key|[_-]?value)?([_-][A-Za-z0-9]+)*(${assign}|${argument})[[:space:]]*"
  re+="[bBrRuUfF@]{0,2}\\\\?${q}[^\"'\`[:space:]]{8,}${q}"
  # grep: 1 is no match; anything else means the text was not read
  matches="$(printf '%s\n' "$1" | grep -noiE -- "$re")" || [[ $? -eq 1 ]] || return 2
  # a key that holds a place or a label, not the secret itself
  label='[_-](file|path|name|env|var|url|uri|field|type|id|prefix|header|regex|pattern|rule|endpoint|expiry|expires'
  label+='|encoding|model|arn|ref|version|resource|ttl|template|address)([_-]|$)'
  local variable='^\$([{(]|[A-Za-z_][A-Za-z0-9_]*($|[/:.-]))' path='^/[a-z0-9._~-]+(/|$)'
  while IFS=: read -r n match; do
    [[ -n $n ]] || continue
    name=${match%%[!A-Za-z0-9_-]*}
    val=${match%?}
    val=${val%\\}
    val=${val##*[\"\'\`]}
    shopt -s nocasematch
    if [[ $name =~ $label ]]; then shopt -u nocasematch; continue; fi
    shopt -u nocasematch
    [[ $val =~ [0-9] && $val =~ [A-Za-z] ]] || continue
    [[ $val =~ $variable || $val =~ $path ]] && continue
    case $val in
      '<'* | '{'* | '~'* | .* | %* | *'://'* | *'${'* | *'{{'* | *'#{'* | *'...'*) continue ;;
      arn:* | projects/* | [A-Za-z]:\\* | YOUR_* | your_* | your-*) continue ;;
    esac
    echo "$n"
  done <<<"$matches"
}

# stdin: a -U0 diff (or `git log -p` with "COMMIT <sha>" lines). Prints one
# "<file> TAB <line> TAB <where> TAB <text>" row per added line; hunk lengths decide
# which rows are content, so an added line that itself starts with "+" is read.
function secrets-check-rows() {
  awk -v tag="${1:-}" '
    rem_add || rem_del {
      c = substr($0, 1, 1)
      if (c == "-" && rem_del) { rem_del--; next }
      if (c == "+" && rem_add) {
        rem_add--
        printf "%s\t%d\t%s\t%s\n", path, ln, tag, substr($0, 2)
        ln++
        next
      }
      if (c == "\\") next
      rem_add = rem_del = 0
    }
    /^COMMIT / { tag = " (commit " substr($2, 1, 8) ")"; next }
    /^\+\+\+ / {
      path = substr($0, 5)
      sub(/\t.*$/, "", path)
      gsub(/^"|"$/, "", path)
      sub(/^b\//, "", path)
      next
    }
    /^@@ -[0-9]/ {
      split($2, o, ",")
      rem_del = (o[2] == "" ? 1 : o[2] + 0)
      split(substr($3, 2), a, ",")
      ln = a[1] + 0
      rem_add = (a[2] == "" ? 1 : a[2] + 0)
    }
  '
}

# Rows of everything a push would publish, and of what is about to be committed.
# The first argument is the base; non-zero when any part could not be read.
function secrets-check-gather() {
  local base=$1 mb f c octopus merges=remerge
  local -x LC_ALL=C # bytes: BSD tr and awk stop at a byte that is no UTF-8
  local n=${GIT_CONFIG_COUNT:-0}
  local -x GIT_CONFIG_COUNT=$((n + 1)) "GIT_CONFIG_KEY_$n=core.quotepath" "GIT_CONFIG_VALUE_$n=false"
  # plain text whatever the git config says: colour or an external diff driver would leave no added line to read
  local -a opts=(-U0 --inter-hunk-context=0 --text --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/)
  # remerge needs git 2.36; an older one reads a merge against its first parent (more, not less)
  git log -0 --diff-merges=remerge >/dev/null 2>&1 || merges=first-parent
  mb="$(git merge-base "$base" HEAD)" || return 1
  git diff "${opts[@]}" "$mb" | tr -d '\000' | secrets-check-rows "" || return 1
  git diff --cached "${opts[@]}" "$mb" | tr -d '\000' | secrets-check-rows " (staged)" || return 1
  git log -p "--diff-merges=$merges" --format='COMMIT %H' "${opts[@]}" "$base..HEAD" \
    | tr -d '\000' | secrets-check-rows || return 1
  # an octopus merge has no remerge diff: compare it with its first parent
  octopus="$(git rev-list --min-parents=3 "$base..HEAD")" || return 1
  for c in $octopus; do
    git diff "${opts[@]}" "$c^1" "$c" | tr -d '\000' | secrets-check-rows " (commit ${c:0:8})" || return 1
  done
  git log --format='%x01%h%n%B' "$base..HEAD" | tr -d '\000' | awk '
    substr($0, 1, 1) == "\001" { sha = substr($0, 2); ln = 0; next }
    { printf "commit message\t%d\t (commit %s)\t%s\n", ++ln, sha, $0 }' || return 1
  git ls-files -o -z --exclude-standard >/dev/null || return 1
  # NUL-separated: a quoted name (any non-ASCII one by default) is no file and would be skipped
  while IFS= read -r -d '' f; do
    [[ -f "$f" ]] || continue
    tr -d '\000' <"$f" | f="$f" awk '{ printf "%s\t%d\t\t%s\n", ENVIRON["f"], NR, $0 }' \
      || { echo "secrets-check: cannot read an untracked file: $f" >&2; return 1; }
  done < <(git ls-files -o -z --exclude-standard)
}

# secrets-check-report <rule> <rows> <row numbers>: one line per file and text, at the
# first place it was found (working tree, then index, then commits).
function secrets-check-report() {
  local rule=$1 nums=$3 line
  [[ -n $nums ]] || return 0
  line="$(printf '%s\n' "$2" | nums="$nums" awk -F '\t' -v rule="$rule" '
    BEGIN { n = split(ENVIRON["nums"], a, "\n"); for (i = 1; i <= n; i++) want[a[i]] = 1 }
    NR in want {
      text = $0
      sub(/^[^\t]*\t[^\t]*\t[^\t]*\t/, "", text)
      if (!seen[$1 SUBSEP text]++) printf "fallback: %s: %s:%s%s\n", rule, $1, $2, $3
    }')" || return 2
  [[ -z $line ]] || { printf '%s\n' "$line"; found=1; }
}

function secrets-check-fallback() {
  local base=${1:-origin/main} rule re hits entry rows texts
  local -a rules=(
    "token-literal|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|glpat-[A-Za-z0-9_-]{20,}|xox[abprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|hooks\\.slack\\.com/services/"
    "cmdline-secret|--(token|password)[ =]+[^ -]|curl .*-u +[^ :]+:[^ ]+|docker login .*-p +[^ ]+"
    "token-literal|(TOKEN|SECRET|PASSWORD|API_?KEY)[A-Z_]*=[A-Za-z0-9+_-]{16,}"
  )
  local -x LC_ALL=C # bytes, not characters: a tool that stops at a byte that is no UTF-8 reads as no match
  rows="$(secrets-check-gather "$base")" \
    || { echo "secrets-check: could not read the diff; nothing was checked" >&2; return 2; }
  texts="$(printf '%s\n' "$rows" | cut -f4-)" || return 2
  for entry in "${rules[@]}"; do
    rule=${entry%%|*}
    re=${entry#*|}
    hits="$(printf '%s\n' "$texts" | grep -nE -- "$re")" || [[ $? -eq 1 ]] || return 2
    secrets-check-report "$rule" "$rows" "$(printf '%s\n' "$hits" | cut -d: -f1)" || return 2
  done
  hits="$(secrets-check-quoted "$texts")" || return 2
  secrets-check-report quoted-secret "$rows" "$hits" || return 2
}

# Names + PII half (d96): the private alias list lives OUTSIDE the repo
# (SENSITIVE_NAMES_DENYLIST_FILE, SENSITIVE_NAMES_DENYLIST or
# ~/.config/ccxp/sensitive-aliases); never printed. Fail-soft when unset.
function secrets-check-names() {
  local base=${1:-origin/main} eng
  eng="$(dirname "${BASH_SOURCE[0]}")/../../gcpr/scripts/sensitivity_check.py"
  [[ -f "$eng" ]] && command -v python3 >/dev/null 2>&1 \
    || { echo "secrets-check: no python3 or no name check engine; names were NOT checked" >&2; return 2; }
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
