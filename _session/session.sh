#!/usr/bin/env bash
# _session/session.sh — per-session registry for a profile that runs several Claude Code sessions at once
# (T20261211-599533; design T20261211-307689 section 1).
#
#   session.sh register [--session ID] [--pid N] [--cwd DIR]   add or refresh this session's record (SessionStart hook)
#   session.sh touch    [--session ID] [--pid N] [--cwd DIR]   heartbeat last_seen (UserPromptSubmit and Stop hooks)
#   session.sh whoami   [--session ID] [--cwd DIR] [--json|--field NAME]   resolve this session; exit 1 + no output = none
#   session.sh list     [--all] [--json]                      live sessions (--all adds dead ones)
#   session.sh is-primary [--session ID] [--cwd DIR]       exit 0 when this session owns profile-wide duties (the oldest live
#                                                          session, ties by session id), or when that cannot be decided; exit 1 otherwise
#   session.sh sweep    [--days N]                            drop dead records older than N days (default 7)
#   session.sh slot     [--session ID] [--cwd DIR] [--hook]   print this session's slot dir (<sessions>/<label>); exit 1 + no output = unresolved
#   session.sh ledger-file [--session ID] [--cwd DIR] [--hook] [--fail-open]   print the ledger path this caller must use
#   session.sh isolation status                           exit 0 when per-session isolation is on (flag file <sessions>/.isolation)
#   session.sh migrate-isolation --dry-run|--apply|--rollback   the one-time move of the profile ledger into per-session slots
#                                                          (classifier, review list, backup, flag written after the slots; see migrate-isolation.sh)
#
# Per-session isolation (T20261212-235218; design T20261212-144625 sections 1, 2, 8): the flag file <sessions>/.isolation is
# written last by the migration (sub-task 4). Flag absent = today's behavior, byte-identical, no slot folders. Flag on = each
# session owns <sessions>/<label>/ (created at register and on first ledger-file); the registry record carries `slot` (= label).
# ledger-file order: CCXP_LEDGER_FILE, then (flag off) <profile>/ccxp-ledger.json, then the resolved slot's ledger.json.
# Fail-safe (the cwd-repo fallback of whoami, exactly one live session on that repo, still applies): flag on and the caller unresolvable gets the legacy ledger only while no slot folder exists; with slots present it
# exits 3 with the live labels on stderr (never guesses), or with --fail-open (hooks, HUD) prints <sessions>/.none/ledger.json,
# a path that is never created by register, which reads as an empty ledger.
#
# Storage: <profile>/ccxp-sessions/<session_id>.json (mode 600, temp file + mv), one owner per file, so a heartbeat needs no
# lock; only label allocation (register) holds ccxp-sessions/.lock. CCXP_SESSIONS_DIR overrides the directory (tests).
# Live = pid alive and pid_start (ps lstart) matches, which guards pid reuse.
#
# register and touch are hook entry points and FAIL OPEN: no output, exit 0 on any error, no network, every wait bounded
# (stdin read 1 s, lock wait about 1 s). With --session they never read stdin; otherwise they read the hook JSON (session_id, cwd).
# whoami order: CCXP_SESSION env (id, alias or label), --session / hook session id, process ancestry to the claude pid,
# the cwd repo when exactly one live session has it, else none (unscoped, today's behavior).
#
# Sourceable (no side effects at source time); fail-open means no `set -e`.
set -uo pipefail

_SESSION_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lock.sh
. "$_SESSION_HERE/lock.sh"
# shellcheck source=profile-dir.sh
. "$_SESSION_HERE/profile-dir.sh"

SESSION_US=$'\x1f'

function session_dir() {
  if [[ -n "${CCXP_SESSIONS_DIR:-}" ]]; then printf '%s' "$CCXP_SESSIONS_DIR"; return 0; fi
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 1
  printf '%s/ccxp-sessions' "$CCXP_PROFILE_DIR"
}

function session_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }

function session_pid_alive() { [[ "${1:-}" =~ ^[0-9]+$ ]] && kill -0 "$1" 2>/dev/null; }

function session_pid_start() { ps -o lstart= -p "$1" 2>/dev/null | sed -e 's/^ *//' -e 's/ *$//' -e 's/  */ /g'; }

# live <pid> <recorded pid_start>: alive, and the start time still matches when one was recorded
function session_live() {
  local pid="$1" rec="${2:-}" now
  session_pid_alive "$pid" || return 1
  [[ -n "$rec" ]] || return 0
  now="$(session_pid_start "$pid")"
  [[ -z "$now" || "$now" == "$rec" ]]
}

# The claude process this hook or shell runs under: first ancestor named claude. Prints nothing when none is found.
function session_claude_pid() {
  if [[ -n "${CCXP_SESSION_PID:-}" ]]; then printf '%s' "$CCXP_SESSION_PID"; return 0; fi
  local p="$PPID" i=0 c
  while [[ "$i" -lt 8 && "$p" =~ ^[0-9]+$ && "$p" -gt 1 ]]; do
    c="$(ps -o comm= -p "$p" 2>/dev/null)"; c="${c##*/}"
    case "$c" in claude*) printf '%s' "$p"; return 0 ;; esac
    p="$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')"; i=$((i + 1))
  done
  return 0
}

# session_repo <cwd>: owner/name from origin, else the git toplevel basename, else the directory basename
function session_repo() {
  local cwd="$1" url top r
  url="$(git -C "$cwd" remote get-url origin 2>/dev/null)" || url=""
  if [[ -n "$url" ]]; then
    url="${url%/}"; url="${url%.git}"
    r="$(printf '%s' "$url" | sed -E 's#^.*[:/]([^/:]+/[^/:]+)$#\1#')"
    [[ "$r" == */* ]] && { printf '%s' "$r"; return 0; }
  fi
  top="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || top=""
  [[ -n "$top" ]] && { basename "$top"; return 0; }
  basename "$cwd"
}

function session_safe_id() { local s="${1//[^A-Za-z0-9._-]/_}"; [[ -n "$s" ]] && printf '%s' "${s#.}"; }

# session_slot_name <label>: the folder name for a label (safe characters, never empty, ".", ".." or hidden); exit 1 when none
function session_slot_name() {
  local n; n="$(session_safe_id "${1:-}")" || return 1
  while [[ "$n" == .* ]]; do n="${n#.}"; done
  [[ -n "$n" ]] || return 1
  printf '%s' "$n"
}

# session_isolation_on: the flag file exists
function session_isolation_on() { local d; d="$(session_dir)" || return 1; [[ -f "$d/.isolation" ]]; }

# Read hook JSON from stdin into HOOK_JSON (bounded: 1 s, and never from a terminal).
function session_read_hook() {
  HOOK_JSON=""
  [[ ! -t 0 ]] || return 0
  IFS= read -r -d '' -t 1 HOOK_JSON || true
  return 0
}

# session_records: one line per record: file US session US pid US pid_start US repo US label US cwd US last_seen_ts
function session_records() {
  local dir f
  dir="$(session_dir)" || return 0
  for f in "$dir"/*.json; do
    [[ -f "$f" ]] || continue
    jq -r --arg f "$f" --arg u "$SESSION_US" \
      'def c: tostring | gsub("[\\n\\r\\t\u001f]"; " "); [$f, (.session // "" | c), (.pid // 0 | c), (.pid_start // "" | c), (.repo // "" | c), (.label // "" | c), (.cwd // "" | c), (.last_seen_ts // 0 | c)] | join($u)' \
      "$f" 2>/dev/null
  done
}

function session_write() { # <file> <json>
  local f="$1" tmp
  tmp="$(umask 077; mktemp "$(dirname "$f")/.tmp.XXXXXX")" || return 1
  if printf '%s\n' "$2" > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$f"; then return 0; fi
  rm -f "$tmp"; return 1
}

# session_sweep [days]: remove dead records not seen for <days> days. Caller may hold the lock.
function session_sweep() {
  local days="${1:-7}" dir now f s pid ps repo label cwd ts n=0
  dir="$(session_dir)" || return 0
  now="$(date +%s)"
  while IFS="$SESSION_US" read -r f s pid ps repo label cwd ts; do
    [[ "$f" == "$dir"/*.json ]] || continue
    session_live "$pid" "$ps" && continue
    [[ "$ts" =~ ^[0-9]+$ ]] || ts=0
    if [[ $((now - ts)) -gt $((days * 86400)) ]]; then rm -f "$f" && n=$((n + 1)); fi
  done < <(session_records)
  printf '%s' "$n"
  return 0
}

function session_register() {
  local sid="${SESS_ID:-}" pid="${SESS_PID:-}" cwd="${SESS_CWD:-}" dir lock
  command -v jq >/dev/null 2>&1 || return 0
  dir="$(session_dir)" || return 0
  if [[ -z "$sid" ]]; then
    session_read_hook
    [[ -n "$HOOK_JSON" ]] && {
      [[ -n "$sid" ]] || sid="$(jq -r '.session_id // empty' <<<"$HOOK_JSON" 2>/dev/null)"
      [[ -n "$cwd" ]] || cwd="$(jq -r '.cwd // empty' <<<"$HOOK_JSON" 2>/dev/null)"
    }
  fi
  [[ -n "$cwd" ]] || cwd="$PWD"
  [[ -n "$pid" ]] || pid="$(session_claude_pid)"
  [[ -n "$pid" ]] || pid="$PPID"
  [[ "$pid" =~ ^[0-9]+$ ]] || return 0
  [[ -n "$sid" ]] || sid="pid-$pid"
  sid="$(session_safe_id "$sid")" || return 0
  [[ -n "$sid" ]] || return 0
  ( umask 077; mkdir -p "$dir" ) 2>/dev/null || return 0
  chmod 700 "$dir" 2>/dev/null || true
  lock="$dir/.lock"
  lock_acquire "$lock" 10 50 0.02 || return 0
  session_register_locked "$dir" "$sid" "$pid" "$cwd"
  lock_release "$lock"
  return 0
}

function session_register_locked() { # <dir> <sid> <pid> <cwd>
  local dir="$1" sid="$2" pid="$3" cwd="$4"
  local pstart repo name now ts mine_file="" mine_label="" mine_started="" mine_aliases='[]' mine_session=""
  local f s p ps r l c used="" label n aliases json slot
  pstart="$(session_pid_start "$pid")"
  repo="$(session_repo "$cwd")"; name="${repo##*/}"
  now="$(session_iso)"; ts="$(date +%s)"
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" ]] || continue
    if [[ "$s" == "$sid" ]] || { [[ "$p" == "$pid" ]] && session_live "$p" "$ps"; }; then
      mine_file="$f"; mine_label="$l"; mine_session="$s"
      mine_started="$(jq -r '.started_at // empty' "$f" 2>/dev/null)"
      mine_aliases="$(jq -c '.aliases // []' "$f" 2>/dev/null)" || mine_aliases='[]'
      continue
    fi
    session_live "$p" "$ps" && used="$used|$(session_slot_name "$l" || printf '%s' "$l")|"
  done < <(session_records)
  # collisions are checked on the slot (folder) name, so labels that sanitize alike ("we ird", "we_ird") never share a folder
  label="$mine_label"
  if [[ -z "$label" || "$used" == *"|$(session_slot_name "$label" || printf '%s' "$label")|"* ]]; then
    label="$name"; n=1
    while [[ "$used" == *"|$(session_slot_name "$label" || printf '%s' "$label")|"* ]]; do n=$((n + 1)); label="$name-$n"; done
  fi
  aliases="$(jq -cn --argjson a "$mine_aliases" --arg old "$mine_session" --arg sid "$sid" \
    '($a + (if $old != "" then [$old] else [] end)) | map(select(. != $sid)) | unique')" || aliases='[]'
  slot="$(session_slot_name "$label")" || slot=""
  json="$(jq -n --arg session "$sid" --arg label "$label" --arg slot "$slot" --arg repo "$repo" --arg cwd "$cwd" --argjson pid "$pid" \
    --arg ps "$pstart" --arg started "${mine_started:-$now}" --arg now "$now" --argjson ts "$ts" --argjson aliases "$aliases" \
    '{schema: 1, session: $session, label: $label, slot: $slot, repo: $repo, cwd: $cwd, pid: $pid, pid_start: $ps, started_at: $started,
      last_seen: $now, last_seen_ts: $ts, aliases: $aliases}')" || return 0
  session_write "$dir/$sid.json" "$json" || return 0
  [[ -n "$mine_file" && "$mine_file" != "$dir/$sid.json" ]] && rm -f "$mine_file"
  # flag on: the session's slot folder exists from its first register on (flag off: no new folders)
  [[ -n "$slot" && -f "$dir/.isolation" ]] && { ( umask 077; mkdir -p "$dir/$slot" ) 2>/dev/null; chmod 700 "$dir/$slot" 2>/dev/null; }
  session_sweep 7 >/dev/null
  return 0
}

function session_touch() {
  local sid="${SESS_ID:-}" pid="${SESS_PID:-}" dir f cur json
  command -v jq >/dev/null 2>&1 || return 0
  dir="$(session_dir)" || return 0
  if [[ -z "$sid" ]]; then
    session_read_hook
    [[ -n "$HOOK_JSON" ]] && sid="$(jq -r '.session_id // empty' <<<"$HOOK_JSON" 2>/dev/null)"
    [[ -z "${SESS_CWD:-}" && -n "$HOOK_JSON" ]] && SESS_CWD="$(jq -r '.cwd // empty' <<<"$HOOK_JSON" 2>/dev/null)"
  fi
  [[ -n "$pid" ]] || pid="$(session_claude_pid)"
  [[ -n "$sid" ]] || sid="pid-${pid:-$PPID}"
  sid="$(session_safe_id "$sid")" || return 0
  f="$dir/$sid.json"
  cur="$(jq -r '.pid // empty' "$f" 2>/dev/null)" || cur=""
  # no claude ancestor found: keep a known live record instead of re-registering under a short-lived shell pid
  [[ -n "$pid" ]] || { session_pid_alive "$cur" && pid="$cur"; }
  [[ -n "$pid" ]] || pid="$PPID"
  if [[ -f "$f" && "$cur" == "$pid" ]]; then
    json="$(jq --arg now "$(session_iso)" --argjson ts "$(date +%s)" '.last_seen = $now | .last_seen_ts = $ts' "$f" 2>/dev/null)" || return 0
    [[ -n "$json" ]] && session_write "$f" "$json"
    return 0
  fi
  # not registered yet (session started before the plugin update) or resumed under a new process: register
  SESS_ID="$sid" SESS_PID="$pid" session_register
  return 0
}

# session_find <key>: the record file whose session, alias or label equals <key>
function session_find() {
  local key="$1" dir f s p ps r l c
  dir="$(session_dir)" || return 1
  [[ -n "$key" ]] || return 1
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" ]] || continue
    if [[ "$s" == "$key" ]] || jq -e --arg k "$key" '(.aliases // []) | index($k) != null' "$f" >/dev/null 2>&1; then
      printf '%s' "$f"; return 0
    fi
  done < <(session_records)
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" ]] || continue
    [[ "$l" == "$key" ]] && session_live "$p" "$ps" && { printf '%s' "$f"; return 0; }
  done < <(session_records)
  return 1
}

# session_whoami: prints the record file of the resolved session; returns 1 when none
function session_whoami() {
  local sid="${SESS_ID:-}" cwd="${SESS_CWD:-$PWD}" f pid repo hit="" cnt=0 s p ps r l c
  command -v jq >/dev/null 2>&1 || return 1
  session_dir >/dev/null || return 1
  if [[ -n "${CCXP_SESSION:-}" ]] && f="$(session_find "$CCXP_SESSION")"; then printf '%s' "$f"; return 0; fi
  if [[ -n "$sid" ]] && f="$(session_find "$(session_safe_id "$sid")")"; then printf '%s' "$f"; return 0; fi
  pid="$(session_claude_pid)"
  if [[ -n "$pid" ]]; then
    while IFS="$SESSION_US" read -r f s p ps r l c _; do
      [[ -n "$f" && "$p" == "$pid" ]] && session_live "$p" "$ps" && { printf '%s' "$f"; return 0; }
    done < <(session_records)
  fi
  repo="$(session_repo "$cwd")"
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" && "$r" == "$repo" ]] && session_live "$p" "$ps" && { hit="$f"; cnt=$((cnt + 1)); }
  done < <(session_records)
  [[ "$cnt" -eq 1 ]] && { printf '%s' "$hit"; return 0; }
  return 1
}

# session_slot: prints the slot dir of the resolved session; returns 1 (no output) when unresolved. Pure read (session_ledger_file creates the folder).
function session_slot() {
  local dir f name
  dir="$(session_dir)" || return 1
  if [[ -n "${CCXP_LEDGER_FILE:-}" ]]; then printf '%s' "$(dirname "$CCXP_LEDGER_FILE")"; return 0; fi
  f="$(session_whoami)" || return 1
  name="$(session_slot_name "$(jq -r '.slot // .label // empty' "$f" 2>/dev/null)")" || return 1
  printf '%s/%s' "$dir" "$name"
}

# session_have_slots: some slot folder (a non-hidden directory) exists under the sessions dir
function session_have_slots() {
  local dir d; dir="$(session_dir)" || return 1
  for d in "$dir"/*/; do [[ -d "$d" ]] && return 0; done
  return 1
}

# session_ledger_file [--fail-open]: the ledger path for this caller (rules in the header)
function session_ledger_file() {
  local failopen="$1" dir legacy slot labels
  if [[ -n "${CCXP_LEDGER_FILE:-}" ]]; then printf '%s' "$CCXP_LEDGER_FILE"; return 0; fi
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || return 1
  legacy="$CCXP_PROFILE_DIR/ccxp-ledger.json"
  session_isolation_on || { printf '%s' "$legacy"; return 0; }
  dir="$(session_dir)" || return 1
  if slot="$(session_slot)"; then
    ( umask 077; mkdir -p "$slot" ) 2>/dev/null
    printf '%s/ledger.json' "$slot"; return 0
  fi
  session_have_slots || { printf '%s' "$legacy"; return 0; }
  if [[ "$failopen" == 1 ]]; then printf '%s/.none/ledger.json' "$dir"; return 0; fi
  labels="$(session_list | cut -f1 | paste -sd, -)"
  echo "session.sh: cannot resolve this session's slot (isolation is on); live sessions: ${labels:-none}. Set CCXP_SESSION=<label>." >&2
  return 3
}

function session_list() { # [--all] [--json]
  local all=0 json=0 f p ps out="[]" rec live
  while [[ $# -gt 0 ]]; do case "$1" in --all) all=1 ;; --json) json=1 ;; esac; shift; done
  command -v jq >/dev/null 2>&1 || return 0
  while IFS="$SESSION_US" read -r f _ p ps _ _ _ _; do
    [[ -n "$f" ]] || continue
    live=false; session_live "$p" "$ps" && live=true
    [[ "$all" == 1 || "$live" == true ]] || continue
    rec="$(jq -c --argjson live "$live" '. + {live: $live}' "$f" 2>/dev/null)" || continue
    out="$(jq -c --argjson r "$rec" '. + [$r]' <<<"$out")"
  done < <(session_records)
  out="$(jq -c 'sort_by(.started_at)' <<<"$out")"
  if [[ "$json" == 1 ]]; then printf '%s\n' "$out"
  else jq -r '.[] | [.label, .session, .repo, (.pid | tostring), .last_seen, (if .live then "live" else "dead" end)] | @tsv' <<<"$out"; fi
  return 0
}

# session_primary: exit 1 only when this session is resolved, live sessions exist and another one is the oldest
# (started_at, then session id). Everything else (no registry, unresolved caller, no live session) exits 0, so a profile-wide
# duty is never left with zero owners; exactly one resolved session passes while the registry is healthy.
function session_primary() {
  local f me first live
  f="$(session_whoami)" || return 0
  me="$(jq -r '.session // empty' "$f" 2>/dev/null)"
  [[ -n "$me" ]] || return 0
  live="$(session_list --json)" || return 0
  first="$(jq -r 'map(select(.live)) | sort_by([.started_at, .session]) | .[0].session // empty' <<<"$live" 2>/dev/null)"
  [[ -z "$first" || "$first" == "$me" ]] && return 0
  jq -e --arg me "$me" 'any(.[]; .live and .session == $me)' <<<"$live" >/dev/null 2>&1 || return 0
  return 1
}

function session_main() {
  local cmd="${1:-}"; shift || true
  SESS_ID=""; SESS_PID=""; SESS_CWD=""
  local fmt="" field="" days=7 rest=() hook=0 failopen=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --session) SESS_ID="${2:-}"; shift ;;
      --pid) SESS_PID="${2:-}"; shift ;;
      --cwd) SESS_CWD="${2:-}"; shift ;;
      --json) fmt=json; rest+=(--json) ;;
      --field) field="${2:-}"; shift ;;
      --days) days="${2:-7}"; shift ;;
      --hook) hook=1 ;;
      --fail-open) failopen=1 ;;
      *) rest+=("$1") ;;
    esac
    shift
  done
  case "$cmd" in
    register) ( session_register ) 2>/dev/null; return 0 ;;
    touch) ( session_touch ) 2>/dev/null; return 0 ;;
    whoami)
      local f
      f="$(session_whoami)" || return 1
      if [[ "$fmt" == json ]]; then cat "$f"
      else jq -r --arg k "${field:-label}" '.[$k] // empty | tostring' "$f"; fi ;;
    is-primary) session_primary ;;
    slot|ledger-file)
      if [[ "$hook" == 1 && -z "$SESS_ID" ]]; then
        session_read_hook
        [[ -n "$HOOK_JSON" ]] && SESS_ID="$(jq -r '.session_id // empty' <<<"$HOOK_JSON" 2>/dev/null)"
        [[ -z "$SESS_CWD" && -n "$HOOK_JSON" ]] && SESS_CWD="$(jq -r '.cwd // empty' <<<"$HOOK_JSON" 2>/dev/null)"
      fi
      if [[ "$cmd" == slot ]]; then session_slot; else session_ledger_file "$failopen"; fi ;;
    isolation)
      [[ "${rest[0]:-status}" == status ]] || { echo "usage: session.sh isolation status" >&2; return 2; }
      session_isolation_on ;;
    migrate-isolation) bash "$_SESSION_HERE/migrate-isolation.sh" "${rest[@]+"${rest[@]}"}" ;;
    list) session_list "${rest[@]+"${rest[@]}"}" ;;
    sweep)
      local dir; dir="$(session_dir)" || return 0
      [[ -d "$dir" ]] || return 0
      lock_acquire "$dir/.lock" 10 50 0.02 || return 0
      session_sweep "$days"; echo
      lock_release "$dir/.lock" ;;
    *) echo "usage: session.sh register|touch|whoami|is-primary|list|sweep|slot|ledger-file|isolation|migrate-isolation [options]" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  session_main "$@"
  exit $?
fi
