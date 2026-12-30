#!/usr/bin/env bash
# _session/session.sh — per-session registry for a profile that runs several Claude Code sessions at once
# (T20261211-599533; design T20261211-307689 section 1).
#
#   session.sh register [--session ID] [--pid N] [--cwd DIR] [--anchor NAME]   add or refresh this session's record (SessionStart hook)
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
# Session anchor (T20261212-574891; design T20261212-346166 sections 1 and 5): a session is named, not guessed. The label is the
# anchor: CCXP_ANCHOR (or register --anchor), else the one already bound to this process/session, else the default (the start
# folder's repo name, else its basename; a hub is its own repo name), lowercased to the key. Names: lowercase letters, digits, -, at most 32; the
# anchor IS the slot folder name and the bus address slug (one name, T20261213-359208). An older record may keep a legacy name until renamed. One live session per anchor: a second asking for a held anchor is NOT bound
# (record `anchor` empty, label unanchored-<pid>, `anchor_status` refused) and register prints a warning naming the free
# anchors; a child process of the holder joins it (`child_of`). The record also carries `active_repo` (written by /repo switch).
#   session.sh active-repo [NAME|--clear]   print this session's active repo (written by /repo switch), or set it (the ONLY field that
#                              changes: anchor, label, slot, folder and bus address stay byte-identical); --clear or "" empties it
#   session.sh active-repo NAME PATH   also stores `active_repo_path` (the clone's absolute path; cleared with the name);
#                              `session.sh active-repo --path` prints it (T20261214-213302)
#   session.sh autopilot-bind <slug> <path> | --clear | (no arg: print "<slug><TAB><path>")   the autopilot binding: the ONLY
#                              field that changes is `autopilot_bind`; written by `/autopilot on` (autopilot-state.sh), cleared by `off`
#   session.sh anchor [NAME]   print this session's anchor, or rename it to a free NAME (moves the slot folder with the ledger
#                              lock held, keeps the old name in aliases; also binds an unanchored session)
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
# shellcheck source=../_gh/remote-url.sh
if [ -f "$_SESSION_HERE/../_gh/remote-url.sh" ]; then . "$_SESSION_HERE/../_gh/remote-url.sh"; fi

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
  if [[ -n "$url" ]] && r="$(remote-slug "$url")"; then printf '%s' "$r"; return 0; fi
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

# session_valid_anchor <name>: lowercase letters, digits, -, first a letter or digit, at most 32 characters. This is the bus-safe
# key, so ONE name is the anchor, the slot folder and the bus address slug (T20261213-359208); session_bus_slug of a valid anchor is itself.
function session_valid_anchor() { [[ "${1:-}" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]]; }

# session_bus_slug <name>: the bus address slug of a name (same rule as _bus/bus.sh bus_slugify)
function session_bus_slug() {
  local s; s="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | sed -e 's/[^a-z0-9-]/-/g' -e 's/^-*//' | cut -c1-32)"
  [[ -n "$s" ]] || s=session
  printf '%s' "$s"
}

# session_is_ancestor <pid> <of-pid>: <pid> is a process ancestor of <of-pid> (at most 8 levels)
function session_is_ancestor() {
  local anc="$1" p="${2:-}" i=0
  while [[ "$i" -lt 8 && "$p" =~ ^[0-9]+$ && "$p" -gt 1 ]]; do
    p="$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')"
    [[ "$p" == "$anc" ]] && return 0
    i=$((i + 1))
  done
  return 1
}

# session_anchor_holder <anchor> <exclude-file>: the record file of a live session (other than <exclude-file>) whose label has the
# same slot name or bus slug as <anchor>; exit 1 when it is free. Prints the file.
function session_anchor_holder() {
  local want="$1" skip="${2:-}" wslot wslug f s p ps r l c
  wslot="$(session_slot_name "$want" || printf '%s' "$want")"; wslug="$(session_bus_slug "$want")"
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" && "$f" != "$skip" ]] || continue
    session_live "$p" "$ps" || continue
    if [[ "$(session_slot_name "$l" || printf '%s' "$l")" == "$wslot" || "$(session_bus_slug "$l")" == "$wslug" ]]; then
      printf '%s' "$f"; return 0
    fi
  done < <(session_records)
  return 1
}

# session_free_anchors: known anchors (slot folders and dead records' labels) with no live holder, one per line, at most 8
function session_free_anchors() {
  local dir d n f s p ps r l c names=""
  dir="$(session_dir)" || return 0
  for d in "$dir"/*/; do [[ -d "$d" ]] && { n="$(basename "$d")"; names="$names"$'\n'"$n"; }; done
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" && -n "$l" && "$l" != unanchored-* ]] && names="$names"$'\n'"$l"
  done < <(session_records)
  printf '%s\n' "$names" | sed '/^$/d' | sort -u | while read -r n; do
    session_valid_anchor "$n" || continue
    session_anchor_holder "$n" >/dev/null && continue
    printf '%s\n' "$n"
  done | head -8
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
  local pstart repo name now ts mine_file="" mine_started="" mine_aliases='[]' mine_session="" mine_anchor="" mine_active="" mine_active_path="" mine_bind="null" mine_pidmatch=0
  local f s p ps r l c label aliases json slot want holder="" child_of="" status="bound" refused="" ctx_warn=""
  pstart="$(session_pid_start "$pid")"
  repo="$(session_repo "$cwd")"; name="${repo##*/}"
  now="$(session_iso)"; ts="$(date +%s)"
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" ]] || continue
    if [[ "$s" == "$sid" ]] || { [[ "$p" == "$pid" ]] && session_live "$p" "$ps"; }; then
      mine_file="$f"; mine_session="$s"
      { [[ "$p" == "$pid" ]] && session_live "$p" "$ps"; } && mine_pidmatch=1
      mine_started="$(jq -r '.started_at // empty' "$f" 2>/dev/null)"
      mine_aliases="$(jq -c '.aliases // []' "$f" 2>/dev/null)" || mine_aliases='[]'
      mine_anchor="$(jq -r '.anchor // empty' "$f" 2>/dev/null)"
      mine_active="$(jq -r '.active_repo // empty' "$f" 2>/dev/null)"
      mine_active_path="$(jq -r '.active_repo_path // empty' "$f" 2>/dev/null)"
      mine_bind="$(jq -c '.autopilot_bind // null' "$f" 2>/dev/null)" || mine_bind="null"
      child_of="$(jq -r '.child_of // empty' "$f" 2>/dev/null)"
    fi
  done < <(session_records)
  # the anchor: this same process keeps the one it is bound to (a rename must stick); a new process takes CCXP_ANCHOR, else the
  # bound one, else the default (the start folder's repo name)
  want=""
  if [[ -n "${SESS_ANCHOR:-}" ]] && session_valid_anchor "$SESS_ANCHOR"; then want="$SESS_ANCHOR"   # an explicit --anchor always wins
  elif [[ "$mine_pidmatch" == 1 && -n "$mine_anchor" ]]; then want="$mine_anchor"
  elif [[ -n "${SESS_ANCHOR:-${CCXP_ANCHOR:-}}" ]]; then
    if session_valid_anchor "${SESS_ANCHOR:-${CCXP_ANCHOR:-}}"; then want="${SESS_ANCHOR:-${CCXP_ANCHOR:-}}"
    else ctx_warn="ccxp session anchor: ignoring invalid CCXP_ANCHOR (lowercase letters, digits, - ; at most 32 characters; first a letter or digit)."; fi
  fi
  if [[ -z "$want" && -n "$mine_anchor" ]]; then want="$mine_anchor"; fi
  [[ -n "$want" ]] || { want="$(session_bus_slug "$name")"; [[ -n "$want" ]] || want=session; }   # the default is the repo name as a bus-safe key: anchor = slot = bus slug
  holder="$(session_anchor_holder "$want" "$mine_file")" || holder=""
  [[ -n "$holder" ]] || child_of=""   # a stale child_of from an earlier record never survives once nothing holds the anchor
  if [[ -n "$holder" ]]; then
    local hsid hpid
    hsid="$(jq -r '.session // empty' "$holder" 2>/dev/null)"; hpid="$(jq -r '.pid // empty' "$holder" 2>/dev/null)"
    if [[ "$hpid" =~ ^[0-9]+$ ]] && session_is_ancestor "$hpid" "$pid"; then
      child_of="$hsid"                                  # a nested claude of the holder joins it
    else
      refused="$want"; status=refused; label="unanchored-$pid"; want=""
      ctx_warn="ccxp session anchor: \"$refused\" is held by a live session (pid ${hpid:-?}); this session is UNANCHORED (its ledger is $label). Free anchors: $(session_free_anchors | paste -sd, - | sed 's/,/, /g' | sed 's/^$/none/'). Restart with CCXP_ANCHOR=<free anchor> ccx, or run: session.sh anchor <free name>."
    fi
  fi
  [[ -n "$want" ]] && label="$want"
  aliases="$(jq -cn --argjson a "$mine_aliases" --arg old "$mine_session" --arg sid "$sid" \
    '($a + (if $old != "" then [$old] else [] end)) | map(select(. != $sid)) | unique')" || aliases='[]'
  slot="$(session_slot_name "$label")" || slot=""
  json="$(jq -n --arg session "$sid" --arg label "$label" --arg slot "$slot" --arg repo "$repo" --arg cwd "$cwd" --argjson pid "$pid" \
    --arg ps "$pstart" --arg started "${mine_started:-$now}" --arg now "$now" --argjson ts "$ts" --argjson aliases "$aliases" \
    --arg anchor "$want" --arg astatus "$status" --arg refused "$refused" --arg active "$mine_active" --arg child "$child_of" \
    --arg activepath "$mine_active_path" --argjson bind "${mine_bind:-null}" \
    '{schema: 1, session: $session, label: $label, slot: $slot, anchor: $anchor, anchor_status: $astatus, active_repo: $active,
      repo: $repo, cwd: $cwd, pid: $pid, pid_start: $ps, started_at: $started, last_seen: $now, last_seen_ts: $ts, aliases: $aliases}
     + (if $refused != "" then {refused_anchor: $refused} else {} end) + (if $child != "" then {child_of: $child} else {} end)
     + (if $activepath != "" then {active_repo_path: $activepath} else {} end) + (if $bind != null then {autopilot_bind: $bind} else {} end)')" || return 0
  session_write "$dir/$sid.json" "$json" || return 0
  [[ -n "$mine_file" && "$mine_file" != "$dir/$sid.json" ]] && rm -f "$mine_file"
  # flag on: the session's slot folder exists from its first register on (flag off: no new folders)
  [[ -n "$slot" && -f "$dir/.isolation" ]] && { ( umask 077; mkdir -p "$dir/$slot" ) 2>/dev/null; chmod 700 "$dir/$slot" 2>/dev/null; }
  session_sweep 7 >/dev/null
  session_export_env "$label" "$status"
  [[ -z "$ctx_warn" ]] || printf '%s\n' "$ctx_warn"
  return 0
}

# session_export_env <label> <status>: SessionStart hooks (and only they) get CLAUDE_ENV_FILE; an `export` line appended there
# reaches every Bash command the agent runs (spike T20261212-574891). A bound session (own anchor or a holder's, as a child)
# exports CCXP_SESSION=<anchor>, so ledger.sh/session.sh resolve it first and the agent hand-off carries the anchor; a refused
# session clears the variable (it stays unanchored and resolves through the registry). Other hooks and the statusline do not see
# the variable and keep resolving via the registry. No CLAUDE_ENV_FILE, or one that cannot be appended to: nothing happens.
function session_export_env() {
  local label="$1" status="$2" f="${CLAUDE_ENV_FILE:-}"
  [[ -n "$f" && ! -d "$f" && -n "$label" ]] || return 0
  if [[ "$status" == bound ]]; then printf 'export CCXP_SESSION=%q\n' "$label" >> "$f" 2>/dev/null || true
  else printf 'unset CCXP_SESSION\n' >> "$f" 2>/dev/null || true; fi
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
    # under the registry lock (bounded wait, then skip this heartbeat) so a concurrent rename is never overwritten
    lock_acquire "$dir/.lock" 10 5 0.02 || return 0
    json="$(jq --arg now "$(session_iso)" --argjson ts "$(date +%s)" '.last_seen = $now | .last_seen_ts = $ts' "$f" 2>/dev/null)" || { lock_release "$dir/.lock"; return 0; }
    [[ -n "$json" && -f "$f" ]] && session_write "$f" "$json"
    lock_release "$dir/.lock"
    return 0
  fi
  # not registered yet (session started before the plugin update) or resumed under a new process: register
  SESS_ID="$sid" SESS_PID="$pid" session_register
  return 0
}

# session_find <key>: the record file whose session id equals <key>, else the live record with that label, else one whose aliases
# hold it (a renamed session's old name must not shadow a live session that has since taken that name as its label)
function session_find() {
  local key="$1" dir f s p ps r l c
  dir="$(session_dir)" || return 1
  [[ -n "$key" ]] || return 1
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" && "$s" == "$key" ]] && { printf '%s' "$f"; return 0; }
  done < <(session_records)
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" ]] || continue
    [[ "$l" == "$key" ]] && session_live "$p" "$ps" && { printf '%s' "$f"; return 0; }
  done < <(session_records)
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" ]] || continue
    jq -e --arg k "$key" '(.aliases // []) | index($k) != null' "$f" >/dev/null 2>&1 && { printf '%s' "$f"; return 0; }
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

# session_anchor [NAME]: print this session's anchor, or move it to NAME (a free, valid anchor). The slot folder moves with the ledger
# lock held; the old name joins aliases so CCXP_SESSION=<old name> keeps resolving. Exit 1 unresolved, 2 invalid, 3 held or folder clash.
function session_anchor() {
  local new="${1:-}" f dir old oslot nslot lock tmp json sid rc=0
  command -v jq >/dev/null 2>&1 || return 1
  dir="$(session_dir)" || return 1
  f="$(session_whoami)" || { echo "session.sh anchor: cannot resolve this session" >&2; return 1; }
  if [[ -z "$new" ]]; then jq -r '.anchor // empty' "$f"; return 0; fi
  session_valid_anchor "$new" || { echo "session.sh anchor: invalid name (lowercase letters, digits, - ; at most 32 characters; first a letter or digit)" >&2; return 2; }
  old="$(jq -r '.anchor // empty' "$f")"; sid="$(jq -r '.session // empty' "$f")"
  [[ "$old" == "$new" ]] && { printf '%s\n' "$new"; return 0; }
  [[ -z "$(jq -r '.child_of // empty' "$f")" ]] || { echo "session.sh anchor: this session joined another session's anchor (a nested claude); rename it from the parent session" >&2; return 3; }
  oslot="$(jq -r '.slot // .label // empty' "$f")"; nslot="$(session_slot_name "$new")" || return 2
  lock_acquire "$dir/.lock" 10 50 0.02 || { echo "session.sh anchor: could not lock the registry" >&2; return 1; }
  f="$(session_whoami)" || { lock_release "$dir/.lock"; echo "session.sh anchor: cannot resolve this session" >&2; return 1; }   # re-read under the lock
  if session_anchor_holder "$new" "$f" >/dev/null; then
    lock_release "$dir/.lock"
    echo "session.sh anchor: \"$new\" is held by a live session. Free anchors: $(session_free_anchors | paste -sd, - | sed 's/,/, /g')" >&2; return 3
  fi
  if [[ -n "$oslot" && "$oslot" != "$nslot" && -d "$dir/$oslot" ]]; then
    lock="$dir/$oslot/ledger.json.lock"
    if [[ -e "$dir/$nslot" && "$(printf '%s' "$oslot" | tr '[:upper:]' '[:lower:]')" != "$(printf '%s' "$nslot" | tr '[:upper:]' '[:lower:]')" ]]; then
      # adopt an existing (dead) anchor folder only when this session's own folder holds nothing
      if ! rmdir "$dir/$oslot" 2>/dev/null; then
        lock_release "$dir/.lock"
        echo "session.sh anchor: folder \"$nslot\" already exists and \"$oslot\" is not empty; pick another name or move the rows first (ledger.sh move)" >&2; return 3
      fi
    else
      lock_acquire "$lock" 60 100 0.1 || { lock_release "$dir/.lock"; echo "session.sh anchor: could not lock the ledger" >&2; return 1; }
      if [[ "$(printf '%s' "$oslot" | tr '[:upper:]' '[:lower:]')" == "$(printf '%s' "$nslot" | tr '[:upper:]' '[:lower:]')" ]]; then
        mv "$dir/$oslot" "$dir/.rename.$$" 2>/dev/null && mv "$dir/.rename.$$" "$dir/$nslot" 2>/dev/null || rc=1   # case-only change on a case-insensitive disk
      else mv "$dir/$oslot" "$dir/$nslot" 2>/dev/null || rc=1; fi
      rm -f "$dir/$nslot/ledger.json.lock"
      [[ "$rc" == 0 ]] || { lock_release "$dir/.lock"; echo "session.sh anchor: could not move the slot folder" >&2; return 1; }
    fi
  elif [[ -f "$dir/.isolation" ]]; then
    ( umask 077; mkdir -p "$dir/$nslot" ) 2>/dev/null
  fi
  json="$(jq --arg a "$new" --arg slot "$nslot" --arg now "$(session_iso)" --argjson ts "$(date +%s)" \
    '.aliases = (((.aliases // []) + [.label]) | map(select(. != $a and . != "")) | unique)
     | .anchor = $a | .anchor_status = "bound" | .label = $a | .slot = $slot | del(.refused_anchor) | .last_seen = $now | .last_seen_ts = $ts' "$f")" || { lock_release "$dir/.lock"; return 1; }
  session_write "$f" "$json" || rc=1
  # records of nested children share the holder's label and slot: follow the rename
  local cf
  for cf in "$dir"/*.json; do
    [[ -f "$cf" && "$cf" != "$f" ]] || continue
    jq -e --arg s "$sid" '.child_of == $s' "$cf" >/dev/null 2>&1 || continue
    session_write "$cf" "$(jq --arg a "$new" --arg slot "$nslot" '.anchor = $a | .label = $a | .slot = $slot' "$cf")" || true
  done
  lock_release "$dir/.lock"
  [[ "$rc" == 0 ]] && printf '%s\n' "$new"
  return "$rc"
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

# session_active_repo [NAME|--clear]: print the record's active_repo, or set it (T20261212-121402; design T20261212-346166 sections 1, 7).
# Writes ONLY `active_repo` of this session's own record, under the registry lock; the anchor never moves with /repo switch.
# Exit 1 unresolved or no jq, 2 invalid name. A name is a plain repo name (no path, at most 80 characters).
function session_active_repo() {
  local new="${1-}" newpath="${2-}" dir f json rc=0
  command -v jq >/dev/null 2>&1 || return 1
  dir="$(session_dir)" || return 1
  f="$(session_whoami)" || return 1
  if [[ $# -eq 0 ]]; then jq -r '.active_repo // empty' "$f"; return 0; fi
  if [[ "$new" == --path ]]; then jq -r '.active_repo_path // empty' "$f"; return 0; fi
  [[ "$new" == --clear ]] && new=""
  if [[ -n "$new" && ! "$new" =~ ^[A-Za-z0-9._-]{1,80}$ ]]; then echo "session.sh active-repo: invalid repo name" >&2; return 2; fi
  if [[ -z "$new" ]]; then newpath=""; fi
  if [[ -n "$newpath" && "$newpath" != /* ]]; then echo "session.sh active-repo: the path must be absolute" >&2; return 2; fi
  lock_acquire "$dir/.lock" 10 50 0.02 || return 1
  f="$(session_whoami)" || { lock_release "$dir/.lock"; return 1; }   # re-read under the lock
  json="$(jq --arg a "$new" --arg p "$newpath" '.active_repo = $a | .active_repo_path = $p' "$f")" || { lock_release "$dir/.lock"; return 1; }
  session_write "$f" "$json" || rc=1
  lock_release "$dir/.lock"
  return "$rc"
}

# session_autopilot_bind [<slug> <path> | --clear]: the autopilot binding of this session (T20261214-213302; d100000031, d100000034).
# No argument prints "<slug><TAB><path>" (nothing when unbound). Writes ONLY `autopilot_bind` of this session's own record, under
# the registry lock, like session_active_repo. Exit 1 unresolved or no jq, 2 invalid arguments.
function session_autopilot_bind() {
  local dir f json rc=0 slug="${1-}" path="${2-}"
  command -v jq >/dev/null 2>&1 || return 1
  dir="$(session_dir)" || return 1
  f="$(session_whoami)" || return 1
  if [[ $# -eq 0 ]]; then jq -r 'select(.autopilot_bind != null) | .autopilot_bind | [.slug, .path] | @tsv' "$f"; return 0; fi
  if [[ "$slug" == --clear ]]; then
    json=""
  else
    if [[ -z "$slug" || "$slug" == *$'\t'* || "$slug" == *$'\n'* || "$path" != /* || "$path" == *$'\t'* || "$path" == *$'\n'* ]]; then
      echo "usage: session.sh autopilot-bind <slug> <absolute path> | --clear" >&2; return 2
    fi
  fi
  lock_acquire "$dir/.lock" 10 50 0.02 || return 1
  f="$(session_whoami)" || { lock_release "$dir/.lock"; return 1; }   # re-read under the lock
  if [[ "$slug" == --clear ]]; then
    json="$(jq 'del(.autopilot_bind)' "$f")" || { lock_release "$dir/.lock"; return 1; }
  else
    json="$(jq --arg s "$slug" --arg p "$path" '.autopilot_bind = {slug: $s, path: $p}' "$f")" || { lock_release "$dir/.lock"; return 1; }
  fi
  session_write "$f" "$json" || rc=1
  lock_release "$dir/.lock"
  return "$rc"
}

# session_touch_hook: the Stop / UserPromptSubmit heartbeat as a hook. Always exit 0 (T20261220-279524): a signal (Claude Code ends a hook that
# overruns its timeout with TERM, then KILL) or our own deadline (SESSION_TOUCH_MAX, default 4 s, under the hook's 5 s) ends it quietly,
# never as a "hook failed". The work runs in the background (stdin kept for the hook JSON) so the shell can act on a signal at once.
function session_touch_hook() {
  local worker="" dog=""
  trap '[[ -n "$worker" ]] && kill "$worker" 2>/dev/null; [[ -n "$dog" ]] && kill "$dog" 2>/dev/null; exit 0' HUP INT QUIT TERM URG PIPE USR1 USR2
  ( session_touch ) 2>/dev/null <&0 & worker=$!
  ( sleep "${SESSION_TOUCH_MAX:-4}"; kill "$worker" 2>/dev/null ) >/dev/null 2>&1 </dev/null & dog=$!
  wait "$worker" 2>/dev/null
  kill "$dog" 2>/dev/null
  wait "$dog" 2>/dev/null
  return 0
}

function session_main() {
  local cmd="${1:-}"; shift || true
  SESS_ID=""; SESS_PID=""; SESS_CWD=""; SESS_ANCHOR=""
  local fmt="" field="" days=7 rest=() hook=0 failopen=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --session) SESS_ID="${2:-}"; shift ;;
      --pid) SESS_PID="${2:-}"; shift ;;
      --cwd) SESS_CWD="${2:-}"; shift ;;
      --json) fmt=json; rest+=(--json) ;;
      --field) field="${2:-}"; shift ;;
      --days) days="${2:-7}"; shift ;;
      --anchor) SESS_ANCHOR="${2:-}"; shift ;;
      --hook) hook=1 ;;
      --fail-open) failopen=1 ;;
      *) rest+=("$1") ;;
    esac
    shift
  done
  case "$cmd" in
    register) ( session_register ) 2>/dev/null; return 0 ;;
    touch) session_touch_hook; return 0 ;;
    whoami)
      local f
      f="$(session_whoami)" || return 1
      if [[ "$fmt" == json ]]; then cat "$f"
      else jq -r --arg k "${field:-label}" '.[$k] // empty | tostring' "$f"; fi ;;
    anchor) session_anchor "${rest[0]:-}" ;;
    active-repo) if [[ ${#rest[@]} -gt 1 ]]; then session_active_repo "${rest[0]}" "${rest[1]}"; elif [[ ${#rest[@]} -gt 0 ]]; then session_active_repo "${rest[0]}"; else session_active_repo; fi ;;
    autopilot-bind) session_autopilot_bind "${rest[@]+"${rest[@]}"}" ;;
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
    merge-slot) bash "$_SESSION_HERE/merge-slot.sh" "${rest[@]+"${rest[@]}"}" ;;
    list) session_list "${rest[@]+"${rest[@]}"}" ;;
    sweep)
      local dir; dir="$(session_dir)" || return 0
      [[ -d "$dir" ]] || return 0
      lock_acquire "$dir/.lock" 10 50 0.02 || return 0
      session_sweep "$days"; echo
      lock_release "$dir/.lock" ;;
    *) echo "usage: session.sh register|touch|whoami|anchor|active-repo|autopilot-bind|is-primary|list|sweep|slot|ledger-file|isolation|migrate-isolation|merge-slot [options]" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  session_main "$@"
  exit $?
fi
