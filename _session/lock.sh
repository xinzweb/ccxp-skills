#!/usr/bin/env bash
# _session/lock.sh — exclusive lock files for bash scripts (T20261120-258991). Sourceable, no side effects.
#
# lock_try <lock>            create the lock atomically; 0 = we hold it. Bash's own noclobber redirection
#                            opens it O_CREAT|O_EXCL. Never use `mkdir` as the test-and-set: uutils mkdir
#                            (the ubuntu-latest runner's coreutils) lets several concurrent callers win.
# lock_age <path>            seconds since <path> was modified; 0 when it is gone
# lock_break_stale <lock> <max-age>
#                            remove the lock when older than <max-age> seconds; breakers serialize on <lock>.brk
#                            and re-check the age while holding it, so a lock a peer just re-took is left alone
#                            (only a holder that outlives <max-age> and releases inside that re-check window can lose it)
# lock_acquire <lock> <max-age> <tries> <pause>
#                            lock_try, breaking a stale lock, retrying every <pause> seconds until a wall-clock deadline of
#                            <tries> x <pause> seconds (rounded up; a slow sleep or process start cannot shorten the wait).
#                            CCXP_LOCK_WAIT_SCALE=<n> multiplies the deadline and <max-age> (CI sets it: loaded runners
#                            stretch every critical section; see tests/lock.bats)
# lock_release <lock>        remove the lock if it is still ours (it holds our pid)
# A legacy directory lock (older versions used mkdir) is treated like any lock: held, and removed once stale.

lock_try() { ( set -o noclobber; printf '%s' "$$" > "$1" ) 2>/dev/null; }

lock_age() {
  local m; m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || m=""
  [ -n "$m" ] || { echo 0; return 0; }
  echo $(( $(date +%s) - m ))
}

lock_remove() { rm -f "$1/pid" "$1" 2>/dev/null; rmdir "$1" 2>/dev/null || true; }

lock_break_stale() {
  local lock="$1" max="$2" brk="$1.brk"
  if ! lock_try "$brk"; then
    [ "$(lock_age "$brk")" -gt "$max" ] && lock_remove "$brk"   # a crashed breaker's marker
    return 0
  fi
  [ "$(lock_age "$lock")" -gt "$max" ] && lock_remove "$lock"
  lock_remove "$brk"
  return 0
}

lock_acquire() {
  local lock="$1" max="$2" tries="$3" pause="$4" scale="${CCXP_LOCK_WAIT_SCALE:-1}" budget deadline
  [[ "$scale" =~ ^[1-9][0-9]*$ ]] || scale=1
  max=$(( max * scale ))
  budget="$(awk -v t="$tries" -v p="$pause" -v s="$scale" 'BEGIN { b = t * p * s; printf "%d", (b == int(b)) ? b : int(b) + 1 }')"
  deadline=$(( $(date +%s) + budget ))
  mkdir -p "$(dirname "$lock")" 2>/dev/null || return 1
  until lock_try "$lock"; do
    [ "$(lock_age "$lock")" -gt "$max" ] && lock_break_stale "$lock" "$max"
    [ "$(date +%s)" -le "$deadline" ] || return 1
    sleep "$pause"
  done
}

lock_release() { [ "$(cat "$1" 2>/dev/null)" = "$$" ] && lock_remove "$1"; return 0; }
