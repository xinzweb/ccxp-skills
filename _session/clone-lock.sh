#!/usr/bin/env bash
# _session/clone-lock.sh — the host-local per-clone agent lock (T20261019-187676).
#
# One lock per clone, keyed by the path-hash half of the claimant id
# (cc1-<machine-id>:<path-hash>), answering one question: "is the agent of
# clone K on this host alive?". The claim on `main` is unchanged; this only
# makes a same-host claim whose owner is dead (crash, kill, reboot) reclaimable
# at once, and refuses a second independent session in one clone.
#
# Lock = directory $LOCK_STATE_DIR/<key>/ (mkdir is the atomic arbiter) holding a
# `holder` file of key=value lines: v, pid, pid_start, boot_id, session_id,
# acquired_at. Identity of "mine" is pid + pid_start (so a new conversation in
# the same claude process is the same holder; a PID reused after a wrap differs
# by start time). A boot id that is unreadable on either side counts as unknown,
# never as changed. A live holder is never stolen; only clone_lock_force_unlock removes it.
#
# Host-local state only: on a home directory shared by several hosts the lock is
# unsupported (pid and boot id mean nothing across hosts).
#
# DELIBERATELY SIDE-EFFECT-FREE at source time (no `set`, no I/O), like
# claimant-id.sh. This file is the only place that knows the lock format.
#
# Env overrides (tests): LOCK_STATE_DIR, LOCK_SELF_PID, LOCK_SELF_SESSION,
# LOCK_BOOT_ID (may be empty = unknown), LOCK_NOW (epoch, crash grace),
# LOCK_NO_ANCESTOR=1 (do not search for a claude ancestor).

# CLAIMANT_STATE_DIR / CCXP_PROFILE_DIR come from claimant-id.sh, which every caller sources.

_cl_dir() {
  local d="${LOCK_STATE_DIR:-}"
  if [ -z "$d" ]; then
    local base="${CLAIMANT_STATE_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/state}}"
    [ -n "$base" ] && d="$base/locks"
  fi
  [ -n "$d" ] || return 1
  printf '%s' "$d"
}

_cl_valid_key() { [[ "${1:-}" =~ ^[0-9a-f]{16}$ ]]; }

_cl_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null; }

_cl_now() { printf '%s' "${LOCK_NOW:-$(date +%s)}"; }

_cl_pid_start() { LC_ALL=C ps -o lstart= -p "$1" 2>/dev/null | tr -s ' ' | sed -e 's/^ //' -e 's/ $//'; }

_cl_boot_id() {
  if [ "${LOCK_BOOT_ID+set}" = set ]; then printf '%s' "$LOCK_BOOT_ID"; return 0; fi
  local b=""
  if [ -r /proc/sys/kernel/random/boot_id ]; then
    b="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
  else
    b="$(sysctl -n kern.boottime 2>/dev/null | sed -n 's/.*sec = \([0-9][0-9]*\).*/\1/p')"
  fi
  printf '%s' "$b"
}

_cl_field() { # $1 holder file  $2 field
  sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n 1
}

# clone_lock_key_of <claimant id> → the clone key; rc 1 unless the current cc1- shape
clone_lock_key_of() {
  local id="${1:-}"
  if [[ "$id" =~ ^cc1-[0-9a-f]{8}:[0-9a-f]{16}$ ]]; then printf '%s' "${id#*:}"; return 0; fi
  return 1
}

# clone_lock_self → pid|start|boot|session; rc 2 when no pid can be found
clone_lock_self() {
  local pid="${LOCK_SELF_PID:-${CLAUDE_PID:-}}" p i=0 c
  if [ -z "$pid" ] && [ "${LOCK_NO_ANCESTOR:-}" != 1 ]; then
    p="$PPID"
    while [ "$i" -lt 8 ] && [[ "$p" =~ ^[0-9]+$ ]] && [ "$p" -gt 1 ]; do
      c="$(ps -o comm= -p "$p" 2>/dev/null)"; c="${c##*/}"
      case "$c" in claude*) pid="$p"; break ;; esac
      p="$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')"; i=$((i + 1))
    done
  fi
  [[ "$pid" =~ ^[0-9]+$ ]] || return 2
  printf '%s|%s|%s|%s' "$pid" "$(_cl_pid_start "$pid")" "$(_cl_boot_id)" "${LOCK_SELF_SESSION:-${CLAUDE_CODE_SESSION_ID:-}}"
}

# clone_lock_state <key> → none | mine | held | stale:dead | stale:rebooted | stale:incomplete
clone_lock_state() {
  local key="${1:-}" d
  _cl_valid_key "$key" || { printf 'none'; return 0; }
  d="$(_cl_dir)" || { printf 'none'; return 0; }
  _cl_state_of "$d/$key"
}

# _cl_state_of <lock dir> → the state words of clone_lock_state, for any directory
_cl_state_of() {
  local dir="$1" h mt hp hs hb spid sstart sboot self
  [ -d "$dir" ] || { printf 'none'; return 0; }
  h="$dir/holder"
  hp="$(_cl_field "$h" pid)"
  if [ ! -r "$h" ] || ! [[ "$hp" =~ ^[0-9]+$ ]]; then
    mt="$(_cl_mtime "$dir")"
    if [[ "$mt" =~ ^[0-9]+$ ]] && [ $(( $(_cl_now) - mt )) -gt 10 ]; then printf 'stale:incomplete'; else printf 'held'; fi
    return 0
  fi
  hs="$(_cl_field "$h" pid_start)"; hb="$(_cl_field "$h" boot_id)"
  if self="$(clone_lock_self 2>/dev/null)"; then
    IFS='|' read -r spid sstart sboot _ <<<"$self"
    if [ "$spid" = "$hp" ] && [ "$sstart" = "$hs" ]; then printf 'mine'; return 0; fi
  else
    sboot="$(_cl_boot_id)"
  fi
  # A boot id that differs means a reboot, unless the very process that took the lock is still
  # alive with the same start time: macOS adjusts kern.boottime when the clock is stepped, and no
  # process survives a reboot, so a live pid with a matching start time always wins.
  if [ -n "$hb" ] && [ -n "$sboot" ] && [ "$hb" != "$sboot" ]; then
    if kill -0 "$hp" 2>/dev/null && [ "$(_cl_pid_start "$hp")" = "$hs" ]; then printf 'held'; else printf 'stale:rebooted'; fi
    return 0
  fi
  if ! kill -0 "$hp" 2>/dev/null; then printf 'stale:dead'; return 0; fi
  if [ "$(_cl_pid_start "$hp")" != "$hs" ]; then printf 'stale:dead'; return 0; fi
  printf 'held'
}

clone_lock_is_stale() { case "$(clone_lock_state "$1")" in stale:*) return 0 ;; *) return 1 ;; esac; }

clone_lock_holder() {
  local d; d="$(_cl_dir)" || return 1
  [ -r "$d/${1:-}/holder" ] || return 1
  cat "$d/$1/holder"
}

_cl_write_holder() { # $1 dir  $2 pid $3 start $4 boot $5 session
  local tmp="$1/holder.tmp.$$"
  {
    printf 'v=1\npid=%s\npid_start=%s\nboot_id=%s\nsession_id=%s\nacquired_at=%s\n' \
      "$2" "$3" "$4" "$5" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } >"$tmp" 2>/dev/null && mv "$tmp" "$1/holder"
}

# clone_lock_acquire <key> → acquired | mine | took-over:dead | took-over:rebooted | held:<pid>:<session>
clone_lock_acquire() {
  local key="${1:-}" d self spid sstart sboot ssess st how hold moved g mt tries=0
  _cl_valid_key "$key" || return 1
  self="$(clone_lock_self)" || return 2
  IFS='|' read -r spid sstart sboot ssess <<<"$self"
  d="$(_cl_dir)" || return 1
  mkdir -p "$d" 2>/dev/null || return 1
  while [ "$tries" -lt 8 ]; do
    tries=$((tries + 1))
    if mkdir "$d/$key" 2>/dev/null; then
      _cl_write_holder "$d/$key" "$spid" "$sstart" "$sboot" "$ssess" || return 1
      printf '%s' "${how:-acquired}"; return 0
    fi
    st="$(clone_lock_state "$key")"
    case "$st" in
      mine) printf 'mine'; return 0 ;;
      held)
        hold="$d/$key/holder"
        printf 'held:%s:%s' "$(_cl_field "$hold" pid)" "$(_cl_field "$hold" session_id)"; return 3 ;;
      stale:*)
        # Takers are serialised by a short guard directory, and the state is judged again
        # under it, so no live lock is ever moved aside: while the guard is held nobody
        # else replaces a stale lock (mkdir of an existing one fails, release needs mine).
        g="$d/.takeover-$key"
        if ! mkdir "$g" 2>/dev/null; then
          mt="$(_cl_mtime "$g")"
          if [[ "$mt" =~ ^[0-9]+$ ]] && [ $(( $(_cl_now) - mt )) -gt 30 ]; then rm -rf "$g"; fi   # a crashed taker's guard
          sleep 0.1; continue
        fi
        st="$(clone_lock_state "$key")"
        case "$st" in
          stale:*)
            moved="$d/.stale-$key-$$-$RANDOM"
            if mv "$d/$key" "$moved" 2>/dev/null; then
              how="took-over:${st#stale:}"; [ "$how" = "took-over:incomplete" ] && how="took-over:dead"
              rm -rf "$moved" 2>/dev/null || true
            fi ;;
        esac
        rmdir "$g" 2>/dev/null || true ;;
      none) : ;;   # vanished between mkdir and state: retry
    esac
  done
  # Lost every round to concurrent takers: whoever holds it now is live.
  hold="$d/$key/holder"
  printf 'held:%s:%s' "$(_cl_field "$hold" pid)" "$(_cl_field "$hold" session_id)"; return 3
}

# clone_lock_release <key> → released | not-mine (rc 3 when another live holder has it)
clone_lock_release() {
  local key="${1:-}" d st
  d="$(_cl_dir)" || return 1
  st="$(clone_lock_state "$key")"
  case "$st" in
    mine) rm -rf "${d:?}/$key"; printf 'released'; return 0 ;;
    held) printf 'not-mine'; return 3 ;;
    *) printf 'not-mine'; return 0 ;;
  esac
}

# clone_lock_force_unlock <key> → the holder lines, then `unlocked` (human override)
clone_lock_force_unlock() {
  local key="${1:-}" d
  _cl_valid_key "$key" || return 1
  d="$(_cl_dir)" || return 1
  clone_lock_holder "$key" 2>/dev/null || true
  rm -rf "${d:?}/$key"
  printf 'unlocked\n'
}

# clone_lock_gc → delete leftover .stale-* directories
clone_lock_gc() {
  local d; d="$(_cl_dir)" || return 0
  [ -d "$d" ] || return 0
  rm -rf "$d"/.stale-* 2>/dev/null || true
  return 0
}
