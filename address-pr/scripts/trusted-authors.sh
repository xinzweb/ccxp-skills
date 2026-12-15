#!/usr/bin/env bash
# trusted-authors.sh — the per-repo list of extra trusted PR authors
# (T20261214-375954): logins, besides the gh user, whose PRs /address-pr may
# review and merge. Writes nothing.
#
#   check <login>                 exit 0 = trusted (stdout: the list's path)
#   untouched <pr> <file-count>   exit 0 = PR <pr> leaves the list alone
#
# Every other answer is exit 1, so a failure reads as "not trusted".
#
# The list is dev/address-pr-trusted-authors.txt: one login per line, as
# `gh pr view` reports it (an app is app/<slug>), matched exactly, ignoring case.
# Blank lines and lines starting with # are skipped. One malformed line rejects
# the whole list (stderr names it). It is read from the DEFAULT branch through the
# API, never from a PR head or the working tree, so a PR cannot add its own
# author; `untouched` additionally refuses a PR that changes the list, so a
# trusted author cannot widen trust for the next one.
#
# Env (tests): GH_SH overrides the gh wrapper (default _gh/gh.sh).

set -uo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"
LIST=dev/address-pr-trusted-authors.txt
LOGIN_RE='^([Aa][Pp][Pp]/)?[A-Za-z0-9][A-Za-z0-9_-]*$'

no() { echo "trusted-authors.sh: $1" >&2; exit 1; }

lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# sets REPO (owner/name) and BRANCH (the default branch)
repo_facts() {
  local json
  json="$(bash "$GH_SH" repo view --json nameWithOwner,defaultBranchRef 2>/dev/null)" || no "cannot read the repo"
  REPO="$(printf '%s' "$json" | jq -r '.nameWithOwner // empty' 2>/dev/null)" || REPO=""
  BRANCH="$(printf '%s' "$json" | jq -r '.defaultBranchRef.name // empty' 2>/dev/null)" || BRANCH=""
  [ -n "$REPO" ] && [ -n "$BRANCH" ] || no "cannot read the repo's name and default branch"
}

check() {
  local login="$1" content line n=0 want found=0 ref
  [[ "$login" != *$'\n'* && "$login" =~ $LOGIN_RE ]] || no "not a login: $login"
  repo_facts
  ref="$(jq -rn --arg b "$BRANCH" '$b | @uri')"
  content="$(bash "$GH_SH" api -H 'Accept: application/vnd.github.raw+json' \
    "repos/$REPO/contents/$LIST?ref=$ref" 2>/dev/null)" || no "no readable $LIST on $BRANCH"
  want="$(lower "$login")"
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [[ "$line" =~ ^[[:space:]]*(#.*)?$ ]] && continue
    [[ "$line" =~ $LOGIN_RE ]] || no "malformed line $n in $LIST: the whole list is ignored"
    if [ "$(lower "$line")" = "$want" ]; then found=1; fi
  done <<<"$content"
  [ "$found" = 1 ] || no "$login is not listed in $LIST"
  printf '%s\n' "$LIST"
}

untouched() {
  local pr="$1" count="$2" json
  [[ "$pr" =~ ^[0-9]+$ && "$count" =~ ^[0-9]+$ ]] || no "usage: untouched <pr> <file-count>"
  repo_facts
  json="$(bash "$GH_SH" api --paginate "repos/$REPO/pulls/$pr/files?per_page=100" 2>/dev/null)" \
    || no "cannot list the files of PR #$pr"
  # --paginate may emit one array per page; a short list (GitHub caps it) is refused.
  printf '%s' "$json" | jq -es --argjson n "$count" \
    'all(.[]; type == "array") and (add // [] | length == $n)' >/dev/null 2>&1 \
    || no "the file list of PR #$pr is incomplete or unreadable"
  printf '%s' "$json" | jq -es --arg list "$LIST" \
    'add // [] | all(.[]; .filename != $list and .previous_filename != $list)' >/dev/null 2>&1 \
    || no "PR #$pr changes $LIST: a trusted author may not change the list"
}

case "${1:-} $#" in
  "check 2") check "$2" ;;
  "untouched 3") untouched "$2" "$3" ;;
  *) no "usage: trusted-authors.sh check <login> | untouched <pr> <file-count>" ;;
esac
