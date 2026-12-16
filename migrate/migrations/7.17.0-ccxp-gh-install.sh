#!/usr/bin/env bash
# migrate/migrations/7.17.0-ccxp-gh-install.sh — migration unit: install the ccxp-gh binary (T20261215-201828; design
# T20261215-206625 D5). Since 7.15.0 `_gh/gh.sh` and `_gh/git.sh` forward to that binary and run plain gh/git without it, so a
# missing install is a supported state and the unit is declinable. Run as `bash <this file> <cmd>`; contract: migrate/SKILL.md.
#
#   title | detect | dry-run | questions | answer install <install|skip> | apply | verify | rollback
#
# Rules:
#   - due = no recorded decline, and the binary is missing, does not run, or reports a version other than the repo stamp
#     (_gh/go/VERSION, kept equal to `const version` in _gh/go/main.go by tests/migrate_ccxp_gh.bats); read from the machine,
#     never from an applied record;
#   - `answer install skip` records the decline: detect goes quiet and the forwarders keep using plain gh/git; `answer install
#     install` records the go-ahead; both live in <profile>/ccxp-gh-install.answer (one word);
#   - apply: no answer -> exit 3; skip -> nothing; install -> back a stale binary up (<bin>.before-install), then run
#     _gh/go/install.sh --dest <bin>. Without a Go toolchain it fails with a clear message, installs nothing and clears the
#     go-ahead so the question is open again (the owner can answer skip). A failing build keeps the old binary and the answer;
#   - rollback sets the installed binary (or link) aside as <bin>.rolled-back-<utc> (nothing deleted), drops a recorded
#     go-ahead so the owner is asked again, and keeps a recorded decline.
# Paths: CCXP_GH_BIN (default ~/.local/bin/ccxp-gh, the one the forwarders read), the profile from $CLAUDE_CONFIG_DIR.
# Test hooks: CCXP_GH_INSTALLER (the installer script), CCXP_GH_GO (the Go command checked before apply),
# CCXP_GH_STAMP_FILE (the stamp). The real installer is never run by detect, dry-run, questions, answer, verify or rollback.
set -uo pipefail

_GI_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_GI_ROOT="$(cd "$_GI_HERE/../.." && pwd)"
# shellcheck source=/dev/null
[ -r "$_GI_ROOT/_session/profile-dir.sh" ] && . "$_GI_ROOT/_session/profile-dir.sh"

function gi_bin() { printf '%s' "${CCXP_GH_BIN:-${HOME:-/nonexistent}/.local/bin/ccxp-gh}"; }
function gi_installer() { printf '%s' "${CCXP_GH_INSTALLER:-$_GI_ROOT/_gh/go/install.sh}"; }
function gi_answer_file() { [[ -n "${CCXP_PROFILE_DIR:-}" ]] && printf '%s' "${CCXP_PROFILE_DIR%/}/ccxp-gh-install.answer"; }

# gi_stamp: the version the repo's source reports, empty + failure when unreadable
function gi_stamp() {
  local f v; f="${CCXP_GH_STAMP_FILE:-$_GI_ROOT/_gh/go/VERSION}"
  [[ -r "$f" ]] || return 1
  v="$(tr -d '[:space:]' < "$f")"
  [[ -n "$v" ]] || return 1
  printf '%s' "$v"
}

# gi_installed: the version the installed binary reports; failure when missing, not runnable or not ccxp-gh
function gi_installed() {
  local bin out; bin="$(gi_bin)"
  [[ -x "$bin" ]] || return 1
  out="$("$bin" version 2>/dev/null)" || return 1
  [[ "$out" == "ccxp-gh "* ]] || return 1
  printf '%s' "${out#ccxp-gh }"
}

# gi_answer: install | skip | empty
function gi_answer() {
  local f a; f="$(gi_answer_file)" || return 0
  [[ -r "$f" ]] || return 0
  a="$(head -n 1 "$f" | tr -d '[:space:]')"
  case "$a" in install|skip) printf '%s' "$a" ;; esac
}

function gi_set_answer() {
  local f; f="$(gi_answer_file)" || { echo "no profile directory to record the answer in" >&2; return 1; }
  mkdir -p "$(dirname "$f")" || return 1
  ( umask 077; printf '%s\n' "$1" > "$f.tmp.$$" ) && chmod 600 "$f.tmp.$$" && mv "$f.tmp.$$" "$f"
}

function gi_clear_install_answer() {
  local f; f="$(gi_answer_file)" || return 0
  [[ "$(gi_answer)" == install ]] && mv "$f" "$f.rolled-back" 2>/dev/null
  return 0
}

# gi_current: success when the installed binary reports the repo stamp
function gi_current() { local s i; s="$(gi_stamp)" || return 1; i="$(gi_installed)" || return 1; [[ "$i" == "$s" ]]; }

function gi_detect() {
  gi_stamp >/dev/null || return 2
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 2
  [[ "$(gi_answer)" == skip ]] && return 1
  gi_current && return 1
  return 0
}

function gi_questions() {
  gi_detect || return 0
  [[ -z "$(gi_answer)" ]] || return 0
  printf 'install\tInstall the ccxp-gh binary (a Go build into %s) so gh and git pick the right account per repo, or skip and keep plain gh/git? Answer install or skip\n' "$(gi_bin)"
}

function gi_answer_cmd() {
  local key="${1:-}" val; val="$(printf '%s' "${2:-}" | tr '[:upper:]' '[:lower:]')"
  [[ "$key" == install && ( "$val" == install || "$val" == skip ) ]] || { echo "usage: answer install <install|skip>" >&2; return 2; }
  gi_set_answer "$val"
}

function gi_dry_run() {
  local bin s i a; bin="$(gi_bin)"; s="$(gi_stamp)" || { echo "no version stamp; nothing to do"; return 0; }
  i="$(gi_installed)" || i="not installed"; a="$(gi_answer)"
  echo "ccxp-gh at $bin: $i (repo stamp: $s); answer: ${a:-none}"
  if [[ "$a" == skip ]]; then echo "declined: apply would do nothing and the forwarders keep using plain gh/git"
  elif gi_current; then echo "up to date: apply would do nothing"
  else
    [[ -e "$bin" || -L "$bin" ]] && echo "apply would first copy $bin to $bin.before-install"
    echo "apply would run: bash $(gi_installer) --dest $bin (needs a Go toolchain)"
    [[ -n "$a" ]] || echo "open question: install or skip (see questions)"
  fi
}

# gi_unique <base>: base, or base.N when taken
function gi_unique() { local b="$1" n=1 p="$1"; while [[ -e "$p" || -L "$p" ]]; do n=$((n + 1)); p="$b.$n"; done; printf '%s' "$p"; }

function gi_apply() {
  local bin a go rc bak; bin="$(gi_bin)"
  gi_stamp >/dev/null || { echo "no version stamp (_gh/go/VERSION); cannot tell what to install" >&2; return 1; }
  a="$(gi_answer)"
  [[ "$a" == skip ]] && { echo "declined: ccxp-gh is not installed, gh and git stay plain"; return 0; }
  gi_current && { echo "ccxp-gh is already installed at the repo version"; return 0; }
  [[ "$a" == install ]] || { echo "open question: install or skip (migrate.sh questions)" >&2; return 3; }
  go="${CCXP_GH_GO:-go}"
  if ! command -v "$go" >/dev/null 2>&1; then
    gi_clear_install_answer
    echo "cannot install ccxp-gh: no Go toolchain found ('$go'). Install Go and answer install again, or answer skip to keep plain gh/git" >&2
    return 1
  fi
  if [[ -e "$bin" || -L "$bin" ]]; then
    bak="$(gi_unique "$bin.before-install")"
    cp -pP "$bin" "$bak" || { echo "backup of $bin failed; nothing changed" >&2; return 1; }
    echo "backed up $bin to $bak"
  fi
  bash "$(gi_installer)" --dest "$bin"; rc=$?
  [[ "$rc" -eq 0 ]] || { echo "the installer failed (exit $rc); any previous binary is untouched" >&2; return 1; }
  return 0
}

function gi_verify() {
  local s i; s="$(gi_stamp)" || { echo "no version stamp" >&2; return 1; }
  [[ "$(gi_answer)" == skip ]] && { echo "declined by the owner: plain gh/git"; return 0; }
  i="$(gi_installed)" || { echo "ccxp-gh is missing or does not run at $(gi_bin)"; return 1; }
  [[ "$i" == "$s" ]] || { echo "ccxp-gh reports version $i, the repo stamp is $s"; return 1; }
  echo "ccxp-gh $i is installed at $(gi_bin)"
}

function gi_rollback() {
  local bin to ts; bin="$(gi_bin)"
  if [[ -e "$bin" || -L "$bin" ]]; then
    ts="$(date -u +%Y%m%dT%H%M%SZ)"
    to="$(gi_unique "$bin.rolled-back-$ts")"
    mv "$bin" "$to" || { echo "could not set $bin aside" >&2; return 1; }
    echo "set $bin aside as $to (nothing deleted); the gh.sh and git.sh forwarders run plain gh/git again. gh/git links made with install.sh --link-dir now dangle: remove them yourself"
    ls "$bin".before-install* >/dev/null 2>&1 && echo "an earlier binary was backed up as $bin.before-install*: move it back by hand to use it"
  else
    echo "nothing installed at $bin"
  fi
  gi_clear_install_answer
  return 0
}

function gi_main() {
  local cmd="${1:-}"; shift || true
  case "$cmd" in
    title) echo "ccxp-gh binary install (optional)" ;;
    detect) gi_detect ;;
    dry-run) gi_dry_run ;;
    questions) gi_questions ;;
    answer) gi_answer_cmd "$@" ;;
    apply) gi_apply ;;
    verify) gi_verify ;;
    rollback) gi_rollback ;;
    *) echo "usage: $(basename "$0") title|detect|dry-run|questions|answer install <install|skip>|apply|verify|rollback" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  gi_main "$@"
  exit $?
fi
