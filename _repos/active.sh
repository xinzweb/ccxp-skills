#!/usr/bin/env bash
# active.sh — the active-repo pointer behind `/repo switch` (T20261209-117117) and the one resolver of the repo a session
# acts on (`active-resolve`, T20261214-213302; readers, snapshots and worktrees on top of it, T20261214-100864).
#
#   active.sh get | set <path> | clear | file | resolve | work-root <id> <slug> [--repo <path|name>] | snapshot <repo>
#
# `/repo switch` never changes the working directory. It writes one absolute path to a per-profile state file (the legacy
# pointer, still shown by `/repo active`) and the session's own record (`active_repo`, `active_repo_path`); the readers
# (HUD, /task list|next, /task stage|top|bottom, /autopilot, the ccxp-agent dispatcher) follow the RECORD through
# `active-resolve`, read the other repo at its `origin/<default>` (`active-snapshot`) and write only in a worktree of it
# (`active-work-root`). Nothing here cd's, checks out, fetches or writes into the other repo's working tree; the writes are
# the pointer file (mode 600, temp + mv), the session record, a snapshot cache dir under $TMPDIR and, on request, a worktree.
#
# The switch also sets `active_repo` (the repo folder name; empty on clear) in the session's registry record, nothing else in it.
#
# File: ${CCXP_ACTIVE_REPO_FILE:-<profile dir>/state/ccxp-active-repo}
# (profile dir: _session/profile-dir.sh). No profile dir and no override = no
# pointer: every reader falls back to the cwd repo. Sourceable; bash 3.2 safe.
#
# active-get exit: 0 valid pointer (path on stdout) | 1 none | 3 stale (the
# folder is gone or is no longer a repo with dev/TODO; message on stderr,
# nothing on stdout, so readers fall back to cwd).

# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../_session/profile-dir.sh"
# shellcheck source=../_gh/remote-url.sh
if [ -f "$(dirname "${BASH_SOURCE[0]}")/../_gh/remote-url.sh" ]; then . "$(dirname "${BASH_SOURCE[0]}")/../_gh/remote-url.sh"; fi

# active-record <name> — mirror the switch into this session's registry record (`active_repo`, T20261212-121402): the HUD chip
# reads it. Best effort and silent: no registry, no resolvable session or no jq changes nothing and never fails a switch.
# Only that one field of the record is written; the anchor, folder and bus address stay as they are.
function active-record() {
  local s; s="$(dirname "${BASH_SOURCE[0]}")/../_session/session.sh"
  [ -r "$s" ] || return 0
  # the registry accepts [A-Za-z0-9._-] only: a folder name with a space or other characters is stored with each such run replaced by "-"
  local n="$1" p="${2:-}"
  n="$(printf '%s' "$n" | LC_ALL=C tr -c 'A-Za-z0-9._\n-' '-' | cut -c1-80)"
  # the clone's absolute path goes with the name (active_repo_path, T20261214-213302); a clear stores neither
  if [ -n "$n" ] && [ -n "$p" ]; then bash "$s" active-repo "$n" "$p" >/dev/null 2>&1 || true
  else bash "$s" active-repo "$n" >/dev/null 2>&1 || true; fi
}

# active-sanitize <folder-name> — the name as the session record stores it (same rule as active-record).
function active-sanitize() { printf '%s' "$1" | LC_ALL=C tr -c 'A-Za-z0-9._\n-' '-' | cut -c1-80; }

# active-resolve — the repo this SESSION acts on (T20261214-213302; d100000031): `/autopilot on` binds it, `/task` and `/drive`
# follow it. Record first, never the profile pointer file (another session's switch must not move this one):
#   1. the session record's active_repo_path, when it is still a repo with dev/TODO
#   2. else its active_repo folder name, matched EXACTLY (after the record's own sanitising) against the registry
#      (CLAUDE_CONFIG_DIR/ccxp-repos.json); several or no match is a reason, never a guess
#   3. else the cwd repo (no record, no registry, no jq all land here)
# Prints the absolute path; a reason for a stored name that could not be used goes to stderr. Exit 1 only when there is no
# cwd repo either. Sourced callers set CCXP_ACTIVE_SESSION_OFF=1 to skip the record (tests of unrelated code).
# DRIVE_NO_ACTIVE=1 or CCXP_NO_ACTIVE=1 (T20261217-350760) switch the record off the same way, for every caller: a job in its own
# clone sets it and the cwd repo is the answer, whatever `/repo switch` left in the session.
function active-pointer-off() { [ "${DRIVE_NO_ACTIVE:-}" = 1 ] || [ "${CCXP_NO_ACTIVE:-}" = 1 ]; }

function active-resolve() {
  local s name p reg hits n top
  s="$(dirname "${BASH_SOURCE[0]}")/../_session/session.sh"
  if [ -z "${CCXP_ACTIVE_SESSION_OFF:-}" ] && ! active-pointer-off && [ -r "$s" ] && command -v jq >/dev/null 2>&1; then
    p="$(bash "$s" active-repo --path 2>/dev/null || true)"
    if [ -n "$p" ] && [ -d "$p/dev/TODO" ] && [ -e "$p/.git" ]; then printf '%s\n' "$p"; return 0; fi
    name="$(bash "$s" active-repo 2>/dev/null || true)"
    if [ -n "$name" ]; then
      reg="${CCXP_PROFILE_DIR:-}/ccxp-repos.json"
      hits=""
      if [ -n "${CCXP_PROFILE_DIR:-}" ] && [ -f "$reg" ]; then
        while IFS= read -r p; do
          [ -n "$p" ] || continue
          [ "$(active-sanitize "$(basename "$p")")" = "$name" ] && [ -d "$p/dev/TODO" ] && [ -e "$p/.git" ] && hits="$hits$p"$'\n'
        done < <(jq -r '.repos[]?.path' "$reg" 2>/dev/null)
      fi
      n="$(printf '%s' "$hits" | grep -c . || true)"
      if [ "$n" = 1 ]; then printf '%s' "$hits" | head -1; return 0; fi
      if [ "$n" = 0 ]; then printf 'repo: the active repo "%s" is not a registered repo with dev/TODO any more; using the cwd repo\n' "$name" >&2
      else printf 'repo: the active repo name "%s" matches %s registered repos; using the cwd repo\n' "$name" "$n" >&2; fi
    fi
  fi
  top="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$top" ] || return 1
  printf '%s\n' "$top"
}

function active-file() {
  if [ -n "${CCXP_ACTIVE_REPO_FILE:-}" ]; then printf '%s\n' "$CCXP_ACTIVE_REPO_FILE"; return 0; fi
  [ -n "${CCXP_PROFILE_DIR:-}" ] || return 1
  printf '%s/state/ccxp-active-repo\n' "$CCXP_PROFILE_DIR"
}

function active-get() {
  local f p
  f="$(active-file)" || return 1
  [ -f "$f" ] || return 1
  IFS= read -r p <"$f" || true
  [ -n "$p" ] || return 1
  if [ -d "$p/dev/TODO" ] && [ -e "$p/.git" ]; then printf '%s\n' "$p"; return 0; fi
  printf 'repo: the active repo pointer is stale (%s); ignoring it, run /repo switch\n' "$p" >&2
  return 3
}

# active-set <path> — path must be a git repo with dev/TODO/; stored physical.
function active-set() {
  local want="${1:-}" abs f dir tmp
  [ -n "$want" ] || { printf 'repo: active-set needs a path\n' >&2; return 2; }
  abs="$(CDPATH='' cd -P -- "$want" 2>/dev/null && pwd -P)" || { printf 'repo: not a folder: %s\n' "$want" >&2; return 4; }
  if [ ! -d "$abs/dev/TODO" ] || [ ! -e "$abs/.git" ]; then
    printf 'repo: %s is not a repo with dev/TODO/\n' "$abs" >&2
    return 5
  fi
  f="$(active-file)" || { printf 'repo: no profile dir; cannot store the active repo\n' >&2; return 6; }
  dir="${f%/*}"
  mkdir -p "$dir" || return 6
  tmp="$(umask 077 && mktemp "$dir/.active-repo.XXXXXX")" || return 6
  printf '%s\n' "$abs" >"$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$f" || return $?
  active-record "${abs##*/}" "$abs"
}

function active-clear() {
  local f
  f="$(active-file)" || { active-record ""; return 0; }
  [ -e "$f" ] && rm -f "$f"
  active-record ""
}

# active-origin-slug <repo> — lower-cased "<host>|<owner/name>" of the clone's origin URL (user and a trailing .git dropped);
# empty when there is no origin or it is a local path.
function active-origin-slug() {
  local u host; u="$(git -C "$1" remote get-url origin 2>/dev/null || true)"
  host="$(remote-host "$u")" || return 0
  printf '%s|%s' "$host" "$(remote-path "$u")" | tr '[:upper:]' '[:lower:]'
}

# active-same-origin <slugA> <slugB> — 0 when both name one repo: same owner/name, and the same host or one side an ssh alias
# (a host without a dot, e.g. github-work), which cannot be resolved here.
function active-same-origin() {
  local ha="${1%%|*}" pa="${1#*|}" hb="${2%%|*}" pb="${2#*|}"
  [ -n "$1" ] && [ -n "$2" ] && [ "$pa" = "$pb" ] || return 1
  [ "$ha" = "$hb" ] && return 0
  case "$ha" in *.*) ;; *) return 0 ;; esac
  case "$hb" in *.*) ;; *) return 0 ;; esac
  return 1
}

# active-differs-from-cwd <path> — 0 when <path> is not the repo of $PWD. The same repo counts as here: a linked worktree of it
# (same git common dir) and another clone of it (same origin), so a session working in a worktree, an ephemeral clone or the
# autopilot's dispatch clone of its own active repo is "here".
function active-differs-from-cwd() {
  local top want ca cb sa sb
  top="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)"
  top="$(CDPATH='' cd -P -- "$top" 2>/dev/null && pwd -P)" || top=""
  want="$(CDPATH='' cd -P -- "$1" 2>/dev/null && pwd -P)" || want="$1"
  [ "$top" != "$want" ] || return 1
  [ -n "$top" ] || return 0
  ca="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  cb="$(git -C "$want" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  [ -n "$ca" ] && [ "$ca" = "$cb" ] && return 1
  sa="$(active-origin-slug "$top")"; sb="$(active-origin-slug "$want")"
  active-same-origin "$sa" "$sb" && return 1
  return 0
}

# active-queue-dir — what a backlog reader uses as its repo root: the repo this SESSION acts on (active-resolve: record first,
# never the profile pointer file; T20261214-100864) when it is not the cwd's repo, else ".". Never fails. A reason for a stored
# name that could not be used goes to stderr (from active-resolve).
function active-queue-dir() {
  local p
  p="$(active-resolve)" || { printf '.\n'; return 0; }
  if active-differs-from-cwd "$p"; then printf '%s\n' "$p"; else printf '.\n'; fi
}

# active-default-ref <repo> — the clone's remote default branch ref (origin/HEAD, else origin/main|master); rc 1 when none.
function active-default-ref() {
  local d="$1" c head
  head="$(git -C "$d" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || true)"
  for c in "$head" origin/main origin/master; do
    [ -n "$c" ] || continue
    if git -C "$d" rev-parse --verify -q "${c}^{commit}" >/dev/null 2>&1; then printf '%s\n' "$c"; return 0; fi
  done
  return 1
}

# active-snapshot <repo> — a directory holding <repo>'s dev/TODO (and dev/PARKING) as of its origin/<default> (`git archive`;
# the working tree is never read, so another session's uncommitted edits stay invisible). Keyed by repo and commit, so it is
# extracted once per commit and reused (dev/EPICS too, when present); the note file `.ccxp-snapshot-of` says where it came from. Prints the directory; rc 1
# when the repo has no origin/<default> ref (callers then read the working tree and say so). Nothing is fetched or written
# in the repo.
function active-snapshot() {
  local repo="$1" ref sha base key dir tmp
  ref="$(active-default-ref "$repo")" || return 1
  sha="$(git -C "$repo" rev-parse "${ref}^{commit}" 2>/dev/null)" || return 1
  base="${CCXP_SNAPSHOT_DIR:-${TMPDIR:-/tmp}/ccxp-active-snap-$(id -u)}"
  mkdir -p "$base" 2>/dev/null || return 1
  # only a cache directory this user owns is trusted (a shared /tmp could hold one planted by someone else)
  [ -O "$base" ] && [ ! -L "$base" ] || return 1
  chmod 700 "$base" 2>/dev/null || true
  key="$(printf '%s' "$repo" | cksum | awk '{printf "%08x", $1}')-${sha:0:12}"
  dir="$base/$key"
  if [ -d "$dir/dev/TODO" ]; then printf '%s\n' "$dir"; return 0; fi
  # snapshots older than a week are dropped, so the cache does not grow without bound; only directories carrying our own note
  # file are touched, never anything else a CCXP_SNAPSHOT_DIR override happens to hold
  local old
  while IFS= read -r old; do
    [ -n "$old" ] && [ -d "${old%/.ccxp-snapshot-of}/dev/TODO" ] && rm -rf "${old%/.ccxp-snapshot-of}"
  done < <(find "$base" -mindepth 2 -maxdepth 2 -name .ccxp-snapshot-of -mtime +7 2>/dev/null)
  tmp="$(mktemp -d "$base/.tmp.XXXXXX")" || return 1
  # the archive is taken at the commit the key names, never at a ref that may have moved since
  if { git -C "$repo" archive "$sha" dev/TODO dev/PARKING 2>/dev/null || git -C "$repo" archive "$sha" dev/TODO 2>/dev/null; } | tar -x -C "$tmp" 2>/dev/null \
     && [ -d "$tmp/dev/TODO" ]; then
    # the epic files ride along when the repo has them (`/task one` reads membership); best effort, never a failure
    git -C "$repo" archive "$sha" dev/EPICS 2>/dev/null | tar -x -C "$tmp" 2>/dev/null || true
    printf '%s (%s %s)\n' "$repo" "$ref" "${sha:0:12}" > "$tmp/.ccxp-snapshot-of"
    if [ -d "$dir" ]; then rm -rf "$tmp"; else mv "$tmp" "$dir" || { rm -rf "$tmp"; [ -d "$dir/dev/TODO" ] || return 1; }; fi
    printf '%s\n' "$dir"; return 0
  fi
  rm -rf "$tmp"
  return 1
}

# active-snapshot-label <dir> — what to print for a backlog root: the snapshot's source (repo, ref and commit), else the dir.
function active-snapshot-label() {
  if [ -r "$1/.ccxp-snapshot-of" ]; then head -1 "$1/.ccxp-snapshot-of"; else printf '%s\n' "$1"; fi
}

# active-explicit-repo <path|registry name> — the repo a caller named with --repo, as its git toplevel (repo-resolve, any git
# work tree: an ephemeral clone is not in the registry). Resolver failures keep their exit code; ambiguity lists the candidates.
function active-explicit-repo() {
  local out rc=0 lib; lib="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/repos.sh"
  # a fresh bash with its own $0: sourcing repos.sh (which sources this file) must not trip this file's run-directly guard
  out="$(bash -c 'source "$1" >/dev/null 2>&1 || exit 1; repo-resolve --repo "$2" --any' _ "$lib" "$1")" || rc=$?
  if [ "$rc" = 3 ]; then printf 'repo: "%s" is ambiguous; pass a path. Candidates (path, name, slug):\n%s\n' "$1" "$out" >&2; return 3; fi
  [ "$rc" = 0 ] && [ -n "$out" ] || { printf 'repo: cannot resolve --repo %s\n' "$1" >&2; return "$(( rc == 0 ? 1 : rc ))"; }
  printf '%s\n' "$out"
}

# active-same-checkout <dir> — 0 when <dir> is the cwd's own checkout or a linked worktree of it (same git common dir). Unlike
# active-differs-from-cwd it never counts another CLONE of the same origin as here: a caller that names a repo with --repo means that clone.
function active-same-checkout() {
  local ca cb
  ca="$(git -C "$PWD" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  cb="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  [ -n "$ca" ] && [ "$ca" = "$cb" ]
}

# active-is-linked-worktree <dir> — 0 when <dir> is a linked worktree (own git dir under <common>/worktrees), not a main checkout.
function active-is-linked-worktree() {
  local gd cd
  gd="$(git -C "$1" rev-parse --path-format=absolute --git-dir 2>/dev/null)" || return 1
  cd="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  [ "$gd" != "$cd" ]
}

# active-repo-label <repo> — "<path> (<owner/name>)" for a message.
function active-repo-label() {
  local slug; slug="$(active-origin-slug "$1")"; slug="${slug#*|}"
  printf '%s%s' "$1" "${slug:+ ($slug)}"
}

# active-refuse <active repo> <cwd repo> — the refusal of a write that would land in another repo than the one the caller stands in.
function active-refuse() {
  printf 'active-work-root: refusing to write: this session'"'"'s active repo (/repo switch) is %s, but the working directory is in %s.\n' \
    "$(active-repo-label "$1")" "$(active-repo-label "$2")" >&2
  printf '  to act on the working directory'"'"'s repo: pass --repo %s (or set CCXP_NO_ACTIVE=1, or /repo switch -)\n' "$2" >&2
  printf '  to act on the active repo (in a worktree of it): pass --repo %s\n' "$1" >&2
}

# active-work-root <id> <slug> [--repo <path|name>] — where a MUTATING verb works (T20261214-100864): "." when the repo acted on
# is the cwd repo (or a worktree of it), else (never in another live session's working tree) its own worktree of that repo,
# acquired through _worktree/self-isolate.sh (branch t<id>-<slug> off a freshly fetched origin/<default>; a branch that already
# exists is resumed, so callers put what makes a run new in the slug). Prints the path; the creation note goes to stderr. A failed
# acquire is an error, never a fallback to the cwd repo. There is no opt-out: another repo's working tree is never written.
# Which repo (T20261217-350760): an explicit --repo wins and nothing else is read; else the session's repo (active-resolve; the env
# opt-out of active-pointer-off makes it the cwd repo). When the cwd is inside a git repo and the session's repo is ANOTHER one, the
# write is refused (exit 7, nothing created): a job in its own clone must never write into whatever `/repo switch` left active.
# Outside any git repo the session's repo applies as before.
function active-work-root() {
  local id="" slug="" want="" p here top rc=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo) [ $# -ge 2 ] && [ -n "$2" ] || { printf 'active-work-root: --repo needs a value\n' >&2; return 2; }; want="$2"; shift 2 ;;
      --repo=?*) want="${1#--repo=}"; shift ;;
      --repo=) printf 'active-work-root: --repo needs a value\n' >&2; return 2 ;;
      *) if [ -z "$id" ]; then id="$1"; elif [ -z "$slug" ]; then slug="$1"; else id=""; break; fi; shift ;;
    esac
  done
  [ -n "$id" ] && [ -n "$slug" ] || { printf 'active-work-root: usage: <id> <slug> [--repo <path|name>]\n' >&2; return 2; }
  if [ -n "$want" ]; then
    p="$(active-explicit-repo "$want")" || return $?
    # a worktree the caller already holds (e.g. an earlier work-root, with files not on origin yet) is used as it is
    if active-same-checkout "$p"; then printf '.\n'; return 0; fi
    if active-is-linked-worktree "$p"; then printf '%s\n' "$p"; return 0; fi
  else
    p="$(active-resolve)" || { printf '.\n'; return 0; }
    active-differs-from-cwd "$p" || { printf '.\n'; return 0; }
    top="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null || true)"
    if [ -n "$top" ]; then active-refuse "$p" "$top"; return 7; fi
  fi
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/_worktree/self-isolate.sh"
  [ -r "$here" ] || { printf 'active-work-root: _worktree/self-isolate.sh not found\n' >&2; return 1; }
  ( cd "$p" && bash "$here" acquire "$id" "$slug" ) || rc=$?
  return "$rc"
}

function active-main() {
  case "${1:-}" in
    get) shift; active-get "$@" ;;
    set) shift; active-set "$@" ;;
    clear) active-clear ;;
    file) active-file ;;
    resolve) active-resolve ;;
    work-root) shift; active-work-root "$@" ;;
    snapshot) shift; active-snapshot "$@" ;;
    *) printf 'usage: active.sh get | set <path> | clear | file | resolve | work-root <id> <slug> [--repo <path|name>] | snapshot <repo>\n' >&2; return 2 ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -euo pipefail
  active-main "$@"
fi
