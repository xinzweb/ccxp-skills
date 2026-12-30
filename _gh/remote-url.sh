#!/usr/bin/env bash
# _gh/remote-url.sh — the one reader of a git remote URL (T20261230-324379). Sourceable in bash and zsh; no side effects.
#
#   remote-slug <url>         the last two path segments, "owner/repo": the repo's name on any host, local paths too
#   remote-path <url>         the whole path after the host, subgroups kept; nothing for a local path
#   remote-host <url>         the host as written (an ssh alias stays the alias); nothing for a local path
#   remote-is-github <url>    0 when the remote is GitHub: github.com by name or, for an ssh remote, by the
#                             host name `ssh -G` gives for it (an SSH host alias)
#   remote-github-slug <url>  "owner/repo" of a GitHub remote only, else 1; use it before writing any github.com link
# Run directly: bash remote-url.sh slug|path|host|is-github|github-slug <url>
#
# Forms: https, http, git://, ssh://, scp ([user@]host:path) and local paths, with or without .git and
# trailing slashes. `ssh -G` only reads the ssh config: no network. CCXP_SSH names the ssh program (tests).

# remote--split <url>: sets _RU_KIND (url|ssh|local), _RU_HOST and _RU_PATH.
function remote--split() {
  local u="${1:-}" rest auth
  _RU_KIND=local _RU_HOST="" _RU_PATH=""
  u="${u%$'\n'}"; u="${u%$'\r'}"
  while [ "${u%/}" != "$u" ]; do u="${u%/}"; done
  u="${u%.git}"
  while [ "${u%/}" != "$u" ]; do u="${u%/}"; done
  case "$u" in
    file://*) _RU_PATH="${u#file://}"; return 0 ;;
    *://*)
      case "$u" in ssh://*|git+ssh://*|ssh+git://*) _RU_KIND=ssh ;; *) _RU_KIND=url ;; esac
      rest="${u#*://}"
      auth="${rest%%/*}"
      if [ "$auth" = "$rest" ]; then rest=""; else rest="${rest#*/}"; fi
      ;;
    *:*)
      auth="${u%%:*}"
      case "$auth" in */*) _RU_PATH="$u"; return 0 ;; esac   # a local path that holds a ':'
      _RU_KIND=ssh
      rest="${u#*:}"
      ;;
    *) _RU_PATH="$u"; return 0 ;;
  esac
  auth="${auth##*@}"
  _RU_HOST="${auth%%:*}"
  while [ "${rest#/}" != "$rest" ]; do rest="${rest#/}"; done
  _RU_PATH="$rest"
}

function remote-slug() {
  local repo rest owner
  remote--split "${1:-}"
  repo="${_RU_PATH##*/}"; rest="${_RU_PATH%/*}"
  [ "$rest" != "$_RU_PATH" ] || return 1
  owner="${rest##*/}"
  [ -n "$owner" ] && [ -n "$repo" ] || return 1
  printf '%s/%s\n' "$owner" "$repo"
}

function remote-path() {
  remote--split "${1:-}"
  [ "$_RU_KIND" != local ] && [ -n "$_RU_PATH" ] || return 1
  printf '%s\n' "$_RU_PATH"
}

function remote-host() {
  remote--split "${1:-}"
  [ -n "$_RU_HOST" ] || return 1
  printf '%s\n' "$_RU_HOST"
}

function remote-is-github() {
  local name real
  remote--split "${1:-}"
  [ -n "$_RU_HOST" ] || return 1
  name="$(printf '%s' "$_RU_HOST" | tr '[:upper:]' '[:lower:]')"
  case "$name" in github.com|www.github.com|ssh.github.com) return 0 ;; esac
  [ "$_RU_KIND" = ssh ] || return 1
  # never hand ssh a word it could read as an option or as more than a host name
  case "$_RU_HOST" in -*|*[!A-Za-z0-9._-]*) return 1 ;; esac
  real="$("${CCXP_SSH:-ssh}" -G "$_RU_HOST" </dev/null 2>/dev/null | awk '$1 == "hostname" { print $2; exit }' | tr '[:upper:]' '[:lower:]')"
  case "$real" in github.com|ssh.github.com) return 0 ;; esac
  return 1
}

function remote-github-slug() {
  remote-is-github "${1:-}" || return 1
  case "$_RU_PATH" in
    */*/*) return 1 ;;
    ?*/?*) printf '%s\n' "$_RU_PATH" ;;
    *) return 1 ;;
  esac
}

# Run only if executed (never true when sourced: zsh has no BASH_SOURCE).
if [ "${BASH_SOURCE[0]:-}" = "${0}" ]; then
  case "${1:-}" in
    slug|path|host|is-github|github-slug) "remote-$1" "${2:-}" ;;
    *) echo "usage: remote-url.sh slug|path|host|is-github|github-slug <url>" >&2; exit 2 ;;
  esac
fi
