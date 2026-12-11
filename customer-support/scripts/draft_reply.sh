#!/usr/bin/env bash
# draft_reply.sh — private customer-reply draft, deny-list lint, sha256
# approval check for `/customer-support run` (T20261211-367967; design:
# dev/docs/customer-support-run-design.md "Consent checkpoints").
# This script NEVER posts anything: it writes a private file and decides,
# from a hash, whether the file is the text a human approved.
#
# Usage:
#   draft_reply.sh draft <issue-ref> <text-file>   lint, then write the draft
#                                                  (dir 700, file 600), print path
#   draft_reply.sh lint <file>                     lint only (exit 1 = findings)
#   draft_reply.sh approve <file>                  write <file>.sha256 (the approver's step;
#                                                  run by the orchestrator only after a human OKs)
#   draft_reply.sh check <file>                    exit 0 only if the file hash
#                                                  equals the approved hash
#
# Lint fails on (only the long-token check ignores URL contents; the rest scan all text):
#   - task ids            T\d{8}-\d{6}
#   - internal paths      /Users/, /home/, /tmp/, ~/, dev/TODO|JOURNAL|PARKING|docs|EPICS|HUB
#   - markers             cs-delivered/cs-autoclose marker names and HTML comments (<!--), so a posted draft can never forge cs-delivered
#   - long tokens         32+ chars of [A-Za-z0-9_+/=-] (secrets, hashes)
#   - deny-list terms     customer org/person names, internal repo names.
#     The list is NEVER committed: it comes from CS_DENYLIST_FILE (default
#     ${XDG_CONFIG_HOME:-~/.config}/customer-support/denylist.txt; one
#     case-insensitive fixed string per line, '#' comments) and/or CS_DENY_TERMS
#     (newline- or comma-separated). With neither, a warning is printed and only
#     the built-in patterns run; CS_DENYLIST_REQUIRED=1 makes that an error.
# Drafts live in CS_DRAFT_DIR (default
#   ${XDG_STATE_HOME:-~/.local/state}/customer-support/drafts).
# Exit: 0 ok, 1 lint findings / hash mismatch / no approval, 2 usage.
set -euo pipefail

# cs-draft-terms — print the configured deny-list terms, one per line.
# An explicitly set CS_DENYLIST_FILE that does not exist is an error (typo).
cs-draft-terms() {
  local f="${CS_DENYLIST_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/customer-support/denylist.txt}" raw=""
  if [[ -n "${CS_DENYLIST_FILE:-}" && ! -f "$f" ]]; then
    echo "error: CS_DENYLIST_FILE is set but not a file: $f" >&2
    return 1
  fi
  if [[ -f "$f" ]]; then
    raw="$(cat "$f")" || { echo "error: cannot read deny-list: $f" >&2; return 1; }
  fi
  [[ -n "${CS_DENY_TERMS:-}" ]] && raw+=$'\n'"$(printf '%s' "${CS_DENY_TERMS}" | tr ',' '\n')"
  local cleaned
  cleaned="$(printf '%s\n' "$raw" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')" \
    || { echo "error: cannot parse deny-list" >&2; return 1; }
  printf '%s\n' "$cleaned" | grep -v -e '^$' -e '^#' || true
}

# cs-draft-lint <file> — findings on stdout (masked), exit 1 if any, 2 if the
# file cannot be read. Only the long-token check ignores URL contents; every
# other check scans the full text (whitespace collapsed, so wrapped names match).
cs-draft-lint() {
  local file="${1:?file required}" raw flat nourl bad=0 terms term
  [[ -f "$file" && -r "$file" ]] || { echo "error: cannot read file: $file" >&2; return 2; }
  raw="$(cat "$file")" || { echo "error: cannot read file: $file" >&2; return 2; }
  if [[ -z "$raw" && -s "$file" ]]; then
    echo "error: file is unreadable text: $file" >&2; return 2
  fi
  flat="$(printf '%s' "$raw" | tr -s '[:space:]' ' ')" || return 2
  nourl="$(printf '%s' "$raw" | sed -E 's#https?://[^[:space:])>"]+#<url>#g')" \
    || { echo "error: cannot scan file: $file" >&2; return 2; }

  if grep -Eiq 't[0-9]{8}-[0-9]{6}' <<<"$flat"; then
    echo "lint: task id found (T<date>-<n>)"; bad=1
  fi
  if grep -Eiq '(/Users/|/home/|/private/|/tmp/|~/|dev/(TODO|JOURNAL|PARKING|docs|EPICS|HUB))' <<<"$flat"; then
    echo "lint: internal path found"; bad=1
  fi
  if grep -Eiq '(^|[^a-z0-9-])cs-(delivered|autoclose)|<!--' <<<"$flat"; then
    echo "lint: hidden marker or HTML comment found (a draft must never carry a cs-* marker)"; bad=1
  fi
  if grep -Eq '[A-Za-z0-9_+/=-]{32,}' <<<"$nourl"; then
    echo "lint: long token (32+ chars) outside a URL"; bad=1
  fi

  terms="$(cs-draft-terms)" || return 1
  if [[ -z "$terms" ]]; then
    if [[ "${CS_DENYLIST_REQUIRED:-0}" == 1 ]]; then
      echo "error: no deny-list configured (CS_DENYLIST_FILE / CS_DENY_TERMS) and CS_DENYLIST_REQUIRED=1" >&2
      return 1
    fi
    echo "warning: no deny-list configured; customer/internal names are NOT checked" >&2
  else
    while IFS= read -r term; do
      term="$(printf '%s' "$term" | tr -s '[:space:]' ' ')"
      if grep -Fqi -- "$term" <<<"$flat"; then
        echo "lint: deny-list term found (entry masked: ${term:0:1}***)"; bad=1
      fi
    done <<<"$terms"
  fi
  return "$bad"
}

cs-draft-hash-stdin() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1
  else shasum -a 256 | cut -d' ' -f1; fi
}

cs-draft-hash() { # <file> -> hex sha256
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# cs-draft-write <issue-ref> <text-file> — copy, lint the copy (so the linted
# bytes are the stored bytes), then publish the draft.
cs-draft-write() {
  local ref="${1:?issue-ref required}" src="${2:?text-file required}"
  local dir="${CS_DRAFT_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/customer-support/drafts}" slug out tmp
  [[ -f "$src" ]] || { echo "error: no such file: $src" >&2; return 2; }
  slug="$(printf '%s' "$ref" | tr -c 'A-Za-z0-9._-' '_')-$(printf '%s' "$ref" | cs-draft-hash-stdin | cut -c1-8)"
  mkdir -p "$dir"; chmod 700 "$dir"
  out="${dir}/${slug}.md"; tmp="${out}.tmp.$$"
  (umask 077; cp "$src" "$tmp"); chmod 600 "$tmp"
  if ! cs-draft-lint "$tmp"; then
    rm -f "$tmp"; echo "error: lint failed; draft not written" >&2; return 1
  fi
  mv -f "$tmp" "$out"
  rm -f "${out}.sha256"   # a re-draft invalidates any earlier approval
  echo "$out"
}

cs-draft-approve() {
  local file="${1:?file required}"
  [[ -f "$file" ]] || { echo "error: no such file: $file" >&2; return 2; }
  cs-draft-lint "$file" >/dev/null || { echo "error: lint failed; not approving" >&2; return 1; }
  (umask 077; cs-draft-hash "$file" >"${file}.sha256"); chmod 600 "${file}.sha256"
  echo "${file}.sha256"
}

cs-draft-check() {
  local file="${1:?file required}" want got
  [[ -f "$file" ]] || { echo "error: no such file: $file" >&2; return 2; }
  [[ -f "${file}.sha256" ]] || { echo "error: not approved (no ${file}.sha256)" >&2; return 1; }
  want="$(tr -d '[:space:]' <"${file}.sha256")"; got="$(cs-draft-hash "$file")"
  [[ "$want" == "$got" ]] || { echo "error: file changed since approval (hash mismatch)" >&2; return 1; }
  cs-draft-lint "$file" >/dev/null || { echo "error: lint failed at post time" >&2; return 1; }
  echo "approved"
}

cs-draft-reply() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    draft) cs-draft-write "$@" ;;
    lint) cs-draft-lint "$@" ;;
    approve) cs-draft-approve "$@" ;;
    check) cs-draft-check "$@" ;;
    *) echo "usage: draft_reply.sh draft <issue-ref> <text-file> | lint|approve|check <file>" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  cs-draft-reply "$@"
fi
