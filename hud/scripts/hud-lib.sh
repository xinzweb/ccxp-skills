#!/usr/bin/env bash
# Shared bash data layer for the ccxp-hud mod (sourced by hud-data.sh): the task
# claimed by THIS clone, branch, autopilot state, job ledger and last-input time.
# It was the statusLine command's library; the statusLine itself (the
# statusline-setup skill) is retired in favour of the ccxp-hud band.
#
# Repo root, TODO dir, and clone-id are all derived from the SESSION cwd, so the
# same data works across every clone/session regardless of which folder Claude
# was launched in.
#
# The clone-id is NOT reimplemented here. It used to be (`$(hostname):$root`),
# coupled to task_claim.sh by nothing but a comment, which meant a format change
# there left this silently matching nothing — and `sl-claimed-task-label` prints
# nothing on a miss, so a stale copy renders exactly like "no task claimed"
# (T20260911-698434). It now sources the single definition instead.
#
# _session/_lib.sh is deliberately NOT sourced: it runs `set -uo pipefail` and
# loads <profile>/.env at source time, and this runs on every HUD poll.
# claimant-id.sh is side-effect-free for exactly this caller.

_SL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Active profile dir (CCXP_PROFILE_DIR); side-effect-free, see _session/profile-dir.sh.
# shellcheck source=/dev/null
[ -r "$_SL_DIR/../../_session/profile-dir.sh" ] && . "$_SL_DIR/../../_session/profile-dir.sh"

# Last-user-input timestamp dir: last-input-hook.sh's UserPromptSubmit hook
# touches <dir>/<session_id> on every prompt, and only that file's mtime is
# read (sl-last-input-epoch, for the hud `lastat` field). The files hold no
# prompt text. Mirrors claimant-id.sh's CLAIMANT_STATE_DIR override
# convention so BATS can isolate reads under $BATS_TEST_TMPDIR.
LAST_INPUT_STATE_DIR="${LAST_INPUT_STATE_DIR:-${CCXP_PROFILE_DIR:+$CCXP_PROFILE_DIR/state/last-input}}"

for _sl_cand in "$_SL_DIR/../../_session/claimant-id.sh"; do
  # shellcheck source=/dev/null
  [ -r "$_sl_cand" ] && { . "$_sl_cand"; break; }
done
unset _sl_cand

# Resolve the repo root from a session cwd (fall back to cwd if not a git repo).
sl-repo-root() {
  local cwd="$1"
  git -C "$cwd" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$cwd"
}

sl-clone-id() {
  # Must equal `_tc_claimant_id` for this clone or the HUD silently shows no
  # task; tests/hud_lib.bats pins that equality directly.
  local repo_root="$1"
  if declare -F claimant_id >/dev/null 2>&1; then
    claimant_id "$repo_root"
  else
    # Lib not found (unusual install layout). Emit nothing rather than a
    # wrong-format guess: a guess would match no task anyway, and this must
    # never fail.
    printf ''
  fi
}

# Current git branch for repo_root, or empty (detached HEAD / not a repo).
# symbolic-ref (not `branch --show-current`) so this also works pre-first-commit,
# when HEAD is an unborn symbolic ref with no commit behind it yet.
sl-branch-name() {
  local repo_root="$1"
  git -C "$repo_root" symbolic-ref --short HEAD 2>/dev/null || true
}

# --- Repo identity for the HUD `repo` cell (repo_slug, head, dirty, gh_account) -------------
# All of it is derived from the SESSION cwd the mod passes in, never from this
# process's inherited environment (the launch directory's direnv env is stale
# after `/cd`). No network. Read-only, except the tiny per-root gh-account
# cache below.

# Run "$@" with a wall-clock limit of $1 seconds; non-zero when it timed out.
# macOS ships no `timeout`, so fall back to a background watchdog.
sl-run-timeout() {
  local secs="$1"; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$secs" "$@"; return; fi
  if command -v gtimeout >/dev/null 2>&1; then gtimeout "$secs" "$@"; return; fi
  local pid watcher rc=0
  "$@" & pid=$!
  # The watchdog must not hold the caller's stdout open (a $(...) would wait for it).
  ( sleep "$secs"; kill "$pid" 2>/dev/null ) >/dev/null 2>&1 &
  watcher=$!
  wait "$pid" 2>/dev/null || rc=$?
  kill "$watcher" 2>/dev/null || true
  return "$rc"
}

# Short commit id when HEAD is detached, else nothing.
sl-detached-head() {
  local repo_root="$1"
  git -C "$repo_root" symbolic-ref -q HEAD >/dev/null 2>&1 && return 0
  git -C "$repo_root" rev-parse --short HEAD 2>/dev/null || true
}

# owner/name from remote.origin.url (https, ssh, scp-style and ssh-alias hosts
# all end in owner/name[.git]); with no remote, the basename of the main
# worktree (so a linked worktree still names its repo, not its own folder).
sl-repo-slug() {
  local repo_root="$1" url name rest owner common
  url=$(git -C "$repo_root" config --get remote.origin.url 2>/dev/null) || url=""
  url="${url%/}"; url="${url%.git}"
  if [ -n "$url" ]; then
    name="${url##*[/:]}"
    rest="${url%"$name"}"; rest="${rest%[/:]}"
    owner="${rest##*[/:]}"
    case "$owner" in ''|*@*) owner="" ;; esac
    if [ -n "$name" ]; then
      if [ -n "$owner" ]; then printf '%s/%s' "$owner" "$name"; else printf '%s' "$name"; fi
      return 0
    fi
  fi
  common=$(git -C "$repo_root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || common=""
  case "$common" in
    */.git) basename "$(dirname "$common")" ;;
    *) basename "$repo_root" ;;
  esac
}

# Count of changed TRACKED files (capped at 99); nothing when git is slow or
# fails (the HUD then shows no marker). Untracked files are not scanned (slow
# on big trees) and optional locks are off so this never writes to the repo.
sl-dirty-count() {
  local repo_root="$1" out
  out=$(GIT_OPTIONAL_LOCKS=0 sl-run-timeout 2 git -C "$repo_root" status --porcelain --untracked-files=no 2>/dev/null) || return 0
  if [ -z "$out" ]; then printf '0'; return 0; fi
  out=$(printf '%s\n' "$out" | grep -c .) || out=0
  [ "$out" -gt 99 ] && out=99
  printf '%s' "$out"
}

# GH_CONFIG_DIR a shell started in $1 would have: the rule lives in _repos/gh-config.sh (shared with the
# soft switch gate, agent-pairing/scripts/repo-account.sh); these keep the HUD's names.
# shellcheck source=/dev/null
[ -r "$_SL_DIR/../../_repos/gh-config.sh" ] && . "$_SL_DIR/../../_repos/gh-config.sh"
# The autopilot's data lives in <profile>/ccxp-autopilot/<owner>--<repo>/ (autopilot/scripts/ap-data.sh), not in any clone
# (T20261214-220182): sl-ap-data-dir <repo-root> prints that directory, or nothing when it cannot be told.
# shellcheck source=/dev/null
[ -r "$_SL_DIR/../../autopilot/scripts/ap-data.sh" ] && . "$_SL_DIR/../../autopilot/scripts/ap-data.sh"
# hud-data() resolves it once for the repo it shows (HUD_AP_DATA_DIR_ROOT / HUD_AP_DATA_DIR, plain variables): the lookup spawns git.
sl-ap-data-dir() {
  if [ -n "${HUD_AP_DATA_DIR:-}" ] && [ "${HUD_AP_DATA_DIR_ROOT:-}" = "$1" ]; then printf '%s' "$HUD_AP_DATA_DIR"; return 0; fi
  ap-data-dir "$1" 2>/dev/null || true
}
sl-gh-config-dir-from-envrc() { gh-config-dir-from-envrc "$@"; }
sl-gh-config-dir() { gh-config-dir "$@"; }

# Account name (the `user:` line only; never the token) from <dir>/hosts.yml,
# preferring the github.com host.
sl-gh-hosts-user() {
  local f="$1/hosts.yml" u
  [ -r "$f" ] || return 0
  u=$(awk '/^github\.com:/ {g=1; next} /^[^[:space:]#]/ {g=0} g && $1=="user:" {print $2; exit}' "$f" 2>/dev/null)
  [ -n "$u" ] || u=$(awk '$1=="user:" {print $2; exit}' "$f" 2>/dev/null)
  u="${u%\"}"; u="${u#\"}"; u="${u%\'}"; u="${u#\'}"
  printf '%s' "$u"
}

# gh account for a shell in repo_root $1, cached per root for
# CCXP_HUD_CACHE_TTL seconds (default 60; 0 disables) so the 15 s poll stays
# cheap. Cache: $CCXP_HUD_CACHE_DIR (default <profile>/state/hud-cache), one
# tiny file per root; failures to write are ignored.
sl-gh-account() {
  local root="$1" ttl="${CCXP_HUD_CACHE_TTL:-60}" cdir="${CCXP_HUD_CACHE_DIR:-${CCXP_PROFILE_DIR:-}/state/hud-cache}"
  local key f now stamp croot cacct dir acct
  [[ "$ttl" =~ ^[0-9]+$ ]] || ttl=60
  now=$(date +%s)
  key=$(printf '%s' "$root" | cksum | awk '{print $1}')
  f="$cdir/gh-account-$key"
  if [ "$ttl" -gt 0 ] && [ -r "$f" ]; then
    IFS=$'\t' read -r stamp croot cacct < "$f" || true
    if [[ "$stamp" =~ ^[0-9]+$ ]] && [ "$croot" = "$root" ] && [ $(( now - stamp )) -lt "$ttl" ] && [ $(( now - stamp )) -ge 0 ]; then
      printf '%s' "$cacct"
      return 0
    fi
  fi
  dir=$(sl-gh-config-dir "$root")
  [ -n "$dir" ] || dir="${XDG_CONFIG_HOME:-${HOME}/.config}/gh"
  acct=$(sl-gh-hosts-user "$dir")
  if [ "$ttl" -gt 0 ]; then
    { mkdir -p "$cdir" && printf '%s\t%s\t%s\n' "$now" "$root" "$acct" > "$f.$$" && mv "$f.$$" "$f"; } 2>/dev/null || rm -f "$f.$$" 2>/dev/null || true
  fi
  printf '%s' "$acct"
}

# Find the task file whose frontmatter `claimed_by:` matches this clone-id and
# print "<task-id>: <title>" (or just "<task-id>" if no title), else nothing.
sl-claimed-task-label() {
  local todo_dir="$1" clone_id="$2"
  [ -d "$todo_dir" ] || return 0

  # Escape regex-special chars in the id (realistically just '.') and anchor
  # the tail so a longer sibling path can't match as a prefix.
  local esc_id="${clone_id//\\/\\\\}"
  esc_id="${esc_id//./\\.}"
  local claimed_file
  claimed_file=$(grep -rlE "^claimed_by:[[:space:]]+${esc_id}([[:space:]]|$)" "$todo_dir" 2>/dev/null | head -1)
  [ -n "$claimed_file" ] || return 0

  # Task ID from the filename (e.g. T20260427-242654).
  local task_id task_title
  task_id=$(basename "$claimed_file" .md | grep -oE 'T[0-9]+-[0-9]+')
  # Title from the first "# T<id>: Title" / "# T<id> Title" heading — strip the
  # leading "# T<id>" + optional ": "/" " so we don't double the ID below.
  task_title=$(grep -m1 '^# T' "$claimed_file" 2>/dev/null | sed -E 's/^# T[0-9]+-[0-9]+:? +//; s/^# //')

  if [ -n "$task_id" ] && [ -n "$task_title" ]; then
    printf '%s: %s' "$task_id" "$task_title"
  elif [ -n "$task_id" ]; then
    printf '%s' "$task_id"
  fi
}

# Dependency chain of the task this clone claimed (epic E3): one JSON object
# {"ids":[task, dep, ..., first open leaf],"depth":N,"capped","cycle"}, or nothing when the task has no
# open dependency (the HUD then shows no chain). Read-only; wraps `todo-deps.sh chain --json`, whose first
# complete path is shown (the first leaf-ending path, else the first path). Never fails.
sl-task-chain-json() {
  local root="$1" id="$2" td out
  td="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../todo/scripts" 2>/dev/null && pwd)/todo-deps.sh"
  [ -r "$td" ] || return 0
  [ -d "$root/dev/TODO" ] || return 0
  out=$(bash "$td" chain "$id" --json --dir "$root/dev/TODO" 2>/dev/null) || return 0
  [ -n "$out" ] || return 0
  printf '%s' "$out" | jq -c '
    ((.paths | map(select(.end == "leaf"))[0]) // .paths[0]) as $p
    | select($p != null and ($p.nodes | length) > 1)
    | {ids: ($p.nodes | map(.id)), depth: (($p.nodes | length) - 1), capped: .depth_capped, cycle: .cycle}' 2>/dev/null || true
}

# $1 ISO-8601 UTC -> epoch seconds, or empty. GNU date then BSD date — same
# two-line fallback shape as ccxp/scripts/epic-status.sh's _epic_iso_to_epoch.
# Empty input -> empty: GNU `date -d ""` means "today 00:00", which would turn a
# missing timestamp into a time-of-day-dependent bogus epoch.
sl-iso-to-epoch() {
  local iso="$1" e
  [ -n "$iso" ] || { printf ''; return 0; }
  e="$(date -u -d "$iso" +%s 2>/dev/null)" && { printf '%s' "$e"; return 0; }
  e="$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$iso" +%s 2>/dev/null)" && { printf '%s' "$e"; return 0; }
  printf ''
}

# $1 repo_root -> one record (fields joined by the ASCII unit separator, 0x1f,
# so an empty field survives `read`):
#   <status> <prefix> <elapsed_hr> <requested_hr> <stuck> <cycle> <last_outcome>
#   <last_task_id> <stuck_reason> <stop_reason> <merged_count> <next_wake_epoch>
#   <busy> <current_task> <busy_slots> <busy_routine>
# (busy_slots: how many parallel cycles are running (max_dop > 1: the state file's `slots` with a
# fresh mark); 1 for a single busy cycle, empty when none; busy_routine: of those, the cycles not marked
# `urgent` (they alone count against the routine limit), equal to busy_slots without a `slots` object; next_wake_epoch: next_wake_at as epoch seconds, empty when absent or unparseable;
# busy: 1 while a cycle is marked running (busy_since set and under 3 h old, else
# empty); current_task: the task id that cycle drives, only when busy, else empty)
# when /autopilot's state.json in its data directory (schema 2) has status "on" or
# "paused", else nothing (off, a legacy pre-redesign file, missing or malformed:
# the band then shows AP off). prefix: [p] paused (clock frozen at paused_at),
# [b] on but backing off (last_outcome == "stuck"), [i] on and idle, capped or probed
# (last_outcome idle|capped|probed; a probe stopped before its claim: nothing is running), [r] on and working. requested_hr is always 0
# (there is no duration any more) and stop_reason is empty; both keep the
# record shape stable for hud-data.sh. Never fails the prompt: any
# missing/malformed field degrades to printing nothing (same convention as every
# other sl- helper). The ONE place the state file is parsed; hud-data.sh (--json)
# renders from this record.
sl-autopilot-fields() {
  local repo_root="$1" state_file line dd
  dd=$(sl-ap-data-dir "$repo_root"); [ -n "$dd" ] || return 0
  state_file="$dd/state.json"
  [ -f "$state_file" ] || return 0

  # One jq call for all fields (not several separate ones) — avoids a TOCTOU
  # gap where /autopilot could rewrite the file between separate reads.
  line=$(jq -r 'select(.schema == 2) | [.status, .started_at, .stuck_count, .cycle_count, .last_outcome, .paused_at, (.last_task | if type == "object" then .id else . end), .last_stuck_reason, .merged_count, .next_wake_at, .busy_since, .current_task,
      (if (.slots | type) == "object" then ([.slots | to_entries[] | select((.value | type) == "object" and ((.value.since | strings | (try fromdateiso8601 catch null)) as $e | $e != null and $e <= now and (now - $e) < 10800))] | length) else "" end),
      (if (.slots | type) == "object" then ([.slots | to_entries[] | select((.value | type) == "object" and .value.urgent != true and ((.value.since | strings | (try fromdateiso8601 catch null)) as $e | $e != null and $e <= now and (now - $e) < 10800))] | length) else "" end)] | map(. // "" | tostring) | join("\u001f")' \
    "$state_file" 2>/dev/null) || return 0
  [ -n "$line" ] || return 0

  local ap_status started_at stuck_count cycle_count last_outcome paused_at last_task stuck_reason merged_count next_wake_at busy_since current_task slots_n routine_n
  IFS=$'\x1f' read -r ap_status started_at stuck_count cycle_count last_outcome paused_at last_task stuck_reason merged_count next_wake_at busy_since current_task slots_n routine_n <<<"$line"
  case "$ap_status" in on|paused) ;; *) return 0 ;; esac

  # stuck_count/cycle_count must be non-negative integers — a missing,
  # negative, or non-numeric value degrades to nothing rather than a
  # garbled segment.
  [[ "$stuck_count" =~ ^[0-9]+$ ]] || return 0
  [[ "$cycle_count" =~ ^[0-9]+$ ]] || return 0
  [[ "$merged_count" =~ ^[0-9]+$ ]] || merged_count=0

  local started_epoch now_epoch
  started_epoch=$(sl-iso-to-epoch "$started_at")
  [ -n "$started_epoch" ] || return 0
  now_epoch=$(date +%s)
  [ "$started_epoch" -le "$now_epoch" ] || return 0

  local prefix elapsed_secs
  if [ "$ap_status" = "paused" ]; then
    # Pausing stops the clock: elapsed is frozen at paused_at, not live.
    local paused_epoch
    paused_epoch=$(sl-iso-to-epoch "$paused_at")
    [ -n "$paused_epoch" ] && [ "$paused_epoch" -ge "$started_epoch" ] || return 0
    prefix='[p]'
    elapsed_secs=$(( paused_epoch - started_epoch ))
  else
    case "$last_outcome" in
      stuck) prefix='[b]' ;;
      idle|capped|probed) prefix='[i]' ;;
      *) prefix='[r]' ;;
    esac
    elapsed_secs=$(( now_epoch - started_epoch ))
  fi

  local elapsed_hr sep=$'\x1f'
  elapsed_hr=$(awk -v s="$elapsed_secs" 'BEGIN{printf "%.0f", s/3600}')

  local next_wake_epoch=""
  [ -z "$next_wake_at" ] || next_wake_epoch=$(sl-iso-to-epoch "$next_wake_at")

  # A busy mark older than 3 h is a crashed cycle (same rule as autopilot-state.sh): not busy.
  local busy="" busy_epoch
  if [ -n "$busy_since" ]; then
    busy_epoch=$(sl-iso-to-epoch "$busy_since")
    if [ -n "$busy_epoch" ] && [ "$busy_epoch" -le "$now_epoch" ] && [ $(( now_epoch - busy_epoch )) -lt 10800 ]; then busy=1; fi
  fi
  # A state with a `slots` object (parallel cycles) is authoritative: busy when any slot mark is fresh.
  local busy_slots=""
  if [[ "$slots_n" =~ ^[0-9]+$ ]]; then
    busy=""; [ "$slots_n" -gt 0 ] && { busy=1; busy_slots="$slots_n"; }
  elif [ -n "$busy" ]; then busy_slots=1; fi
  [[ "$current_task" =~ ^T[0-9]{8}-[0-9]{6}$ ]] && [ -n "$busy" ] || current_task=""
  # Cycles in routine slots (not marked --urgent): the ones that count against the routine limit. No `slots` object: all of them.
  local busy_routine="$busy_slots"
  if [[ "$routine_n" =~ ^[0-9]+$ ]] && [[ "$slots_n" =~ ^[0-9]+$ ]]; then busy_routine="$routine_n"; fi

  printf '%s' "${ap_status}${sep}${prefix}${sep}${elapsed_hr}${sep}0${sep}${stuck_count}${sep}${cycle_count}${sep}${last_outcome}${sep}${last_task}${sep}${stuck_reason}${sep}${sep}${merged_count}${sep}${next_wake_epoch}${sep}${busy}${sep}${current_task}${sep}${busy_slots}${sep}${busy_routine:-0}"
}

# $1 repo_root -> compact JSON of the autopilot's rolling-24h and lifetime progress
# {has_history, approx, merged_24h, cycles_24h, avg_merged_24h, trend (up|down|flat)}, or
# nothing when there is nothing to show (no counters and no history) or anything
# fails. The math lives in `autopilot-state.sh stats` (one jq pass, no network,
# read-only); this only points it at the repo's files. Never fails the prompt.
sl-autopilot-stats() {
  local repo_root="$1" script="$_SL_DIR/../../autopilot/scripts/autopilot-state.sh" out dd
  [ -f "$script" ] || return 0
  dd=$(sl-ap-data-dir "$repo_root"); [ -n "$dd" ] || return 0
  out=$(AUTOPILOT_STATE_FILE="$dd/state.json" AUTOPILOT_HISTORY_FILE="$dd/history.jsonl" \
    bash "$script" stats --json 2>/dev/null) || return 0
  printf '%s' "$out" | jq -c 'select(type == "object" and (.has_history or ((.lifetime_cycles // 0) > 0)))
    | {has_history, approx, merged_24h, cycles_24h, avg_merged_24h, trend}' 2>/dev/null || true
}

# $1 repo_root -> compact JSON of the autopilot's EFFECTIVE parallelism settings
# {max_dop, reserved_slots (a number or null), source, file (the config file exists)}, or nothing when the
# autopilot is not on/paused (`$2` empty) and there is no config file, or anything fails. The effective
# values (default, range, clamp) come from `autopilot-state.sh config-show --json` (read-only, no network):
# nothing is re-derived here. `reserved_slots` is null when that script does not report the key (an older
# plugin copy), so the HUD shows max_dop alone then. config-show costs ~150 ms (a dozen jq calls), so the
# answer is cached per repo (CCXP_HUD_CACHE_DIR, as sl-gh-account) and reused while the config file and the
# autopilot script are byte-for-byte unchanged (a cksum of each, so a same-second rewrite or a plugin upgrade
# is seen) and the entry is younger than CCXP_HUD_CACHE_TTL x 10 seconds (default 600; 0 disables).
# Opt-in quota steering (T20261124-140678): when the config's quota_steer is on, the live effective value
# (`effective-dop --json`, a cache read, never cached here: the quota moves) is merged in as
# `quota: {state, effective}` while it lowers max_dop or pauses dispatch; absent otherwise.
# Never fails the prompt.
_sl-ap-quota() {
  local line="$1" repo_root="$2" script="$_SL_DIR/../../autopilot/scripts/autopilot-state.sh" cf q dd
  dd=$(sl-ap-data-dir "$repo_root"); cf="${dd:-/nonexistent}/config.json"
  if ! printf '%s' "$line" | jq -e '.steer == true' >/dev/null 2>&1; then printf '%s' "$line" | jq -c 'del(.steer)' 2>/dev/null || printf '%s' "$line"; return 0; fi
  q=$(AUTOPILOT_CONFIG_FILE="$cf" AUTOPILOT_REPO_ROOT="$repo_root" bash "$script" effective-dop --json 2>/dev/null \
    | jq -c 'select(.state == "reduced" or .state == "floor") | {state, effective: .effective_max_dop}' 2>/dev/null) || q=""
  printf '%s' "$line" | jq -c --argjson q "${q:-null}" 'del(.steer) + (if $q == null then {} else {quota: $q} end)' 2>/dev/null || printf '%s' "$line"
}
sl-autopilot-config() {
  local repo_root="$1" rec="${2:-}" script="$_SL_DIR/../../autopilot/scripts/autopilot-state.sh" cf out
  local ttl="${CCXP_HUD_CACHE_TTL:-60}" cdir="${CCXP_HUD_CACHE_DIR:-${CCXP_PROFILE_DIR:-}/state/hud-cache}"
  local key f now stamp croot csig line sig="none" dd
  dd=$(sl-ap-data-dir "$repo_root"); cf="${dd:-/nonexistent}/config.json"
  [ -n "$rec" ] || [ -f "$cf" ] || return 0
  [ -f "$script" ] || return 0
  [[ "$ttl" =~ ^[0-9]+$ ]] || ttl=60
  ttl=$(( ttl * 10 ))
  sig="$(if [ -f "$cf" ]; then cksum < "$cf"; else echo none; fi | tr ' ' '-')/$(cksum < "$script" | tr ' ' '-')"
  now=$(date +%s)
  key=$(printf '%s' "$repo_root" | cksum | awk '{print $1}')
  f="$cdir/ap-config-$key"
  if [ "$ttl" -gt 0 ] && [ -r "$f" ]; then
    IFS=$'\t' read -r stamp croot csig line < "$f" || true
    if [[ "$stamp" =~ ^[0-9]+$ ]] && [ "$croot" = "$repo_root" ] && [ "$csig" = "$sig" ] && [ -n "$line" ] && [ $(( now - stamp )) -lt "$ttl" ] && [ $(( now - stamp )) -ge 0 ] \
      && printf '%s' "$line" | jq -e 'type == "object" and (.max_dop | type) == "number"' >/dev/null 2>&1; then
      _sl-ap-quota "$line" "$repo_root"
      return 0
    fi
  fi
  out=$(AUTOPILOT_CONFIG_FILE="$cf" AUTOPILOT_REPO_ROOT="$repo_root" bash "$script" config-show --json 2>/dev/null) || return 0
  out=$(printf '%s' "$out" | jq -c --argjson f "$([ -f "$cf" ] && echo true || echo false)" \
    'select(type == "object") | .settings as $s | select(($s.max_dop.value | type) == "number")
     | {max_dop: $s.max_dop.value, reserved_slots: (if ($s.reserved_slots.value | type) == "number" then $s.reserved_slots.value else null end),
        source: ($s.max_dop.source // "default"), file: $f, steer: (($s.quota_steer.value // 0) == 1)}' 2>/dev/null) || return 0
  [ -n "$out" ] || return 0
  if [ "$ttl" -gt 0 ]; then
    { mkdir -p "$cdir" && printf '%s\t%s\t%s\t%s\n' "$now" "$repo_root" "$sig" "$out" > "$f.$$" && mv "$f.$$" "$f"; } 2>/dev/null || rm -f "$f.$$" 2>/dev/null || true
  fi
  _sl-ap-quota "$out" "$repo_root"
}

# Job ledger (written by ledger.sh). Same default path convention as the other
# state files: CLAUDE_CONFIG_DIR, else ~/.claude. CCXP_LEDGER_FILE overrides.
# Per-session isolation (T20261212-303878; design T20261212-144625 section 2): when <sessions>/.isolation exists the statusline
# shows ONLY this session's slot. It reads the registry record <sessions>/<session_id>.json (or the record listing the id in
# `aliases`) directly, no process spawn, takes `slot`, and uses <sessions>/<slot>/ledger.json. Fail-safe: an unresolvable
# session gets an empty ledger (<sessions>/.none/ledger.json never exists), never another session's rows, unless no slot
# folder exists at all (then the legacy ledger, like `session.sh ledger-file`). Flag absent: unchanged.
sl-sessions-dir() { printf '%s' "${CCXP_SESSIONS_DIR:-${CCXP_PROFILE_DIR:+${CCXP_PROFILE_DIR%/}/ccxp-sessions}}"; }

sl-isolated() { local d; d=$(sl-sessions-dir); [ -n "$d" ] && [ -f "$d/.isolation" ]; }

# $1 = session id -> the slot dir of that session; nothing and status 1 when isolation is off or the session is unknown.
sl-slot-dir() {
  local sid="${1:-}" d f n
  sl-isolated && [ -n "$sid" ] || return 1
  d=$(sl-sessions-dir)
  n=$(printf '%s' "$sid" | tr -c 'A-Za-z0-9._-' '_'); n="${n#.}"
  f="$d/$n.json"
  if [ ! -f "$f" ]; then
    f=$(jq -r --arg s "$sid" 'select((.aliases // []) | index($s)) | input_filename' "$d"/*.json 2>/dev/null | head -n 1)
    [ -n "$f" ] && [ -f "$f" ] || return 1
  fi
  n=$(jq -r '.slot // .label // empty' "$f" 2>/dev/null | tr -c 'A-Za-z0-9._\n-' '_' | head -n 1)
  while [ "${n#.}" != "$n" ]; do n="${n#.}"; done
  [ -n "$n" ] || return 1
  printf '%s/%s' "$d" "$n"
}

# $1 = optional session id (hook JSON session_id)
sl-ledger-file() {
  local sid="${1:-}" slot d x
  if [ -n "${CCXP_LEDGER_FILE:-}" ]; then printf '%s' "$CCXP_LEDGER_FILE"; return 0; fi
  if sl-isolated; then
    if slot=$(sl-slot-dir "$sid"); then printf '%s/ledger.json' "$slot"; return 0; fi
    d=$(sl-sessions-dir)
    for x in "$d"/*/; do [ -d "$x" ] && { printf '%s/.none/ledger.json' "$d"; return 0; }; done
  fi
  printf '%s' "${CCXP_PROFILE_DIR:-}/ccxp-ledger.json"
}

# -> one normalized compact JSON object, or nothing when the ledger is
# missing/unreadable/not an object (callers hide the section or show a dash).
# `stats` ({finished_24h, avg_finished_day, window_days, trend}: tasks finished in the rolling last 24 h and the
# rolling 28-day average per day, from the dev/JOURNAL of the repo in $3, see journal-stats.sh) is read-only; absent when
# that repo has no journal task entry or the call fails. $3 = the repo the HUD describes (the active repo, else the cwd clone).
sl-ledger-json() {
  local f stats script="$_SL_DIR/journal-stats.sh" sess="${1:-}" repo="${3:-}"; f=$(sl-ledger-file "${2:-}")
  [ -f "$f" ] || return 0
  [ -n "$sess" ] || sess=null
  stats=""
  [ -f "$script" ] && [ -n "$repo" ] && stats=$(bash "$script" --json --repo "$repo" 2>/dev/null | jq -c '{finished_24h, avg_finished_day, window_days, trend}' 2>/dev/null) || stats=""
  # `md`: the absolute path of this session's ledger.md (the same file ledger.sh renders next to the json), never relative or `~`.
  local abs="$f"; case "$abs" in /*) ;; *) abs="$PWD/$abs" ;; esac
  jq -c --arg md "${abs%.json}.md" --argjson st "${stats:-null}" --argjson me "$sess" "$SL_JQ_MINE"'select(type == "object") | {
      md: $md,
      updated_at: (.updated_at | strings // ""),
      next_job: (.next_job | numbers // 0),
      lifetime_jobs: (.lifetime_jobs | numbers // 0),
      parked: [(if (.parked | type) == "array" then .parked else [(.parked_ids // [])[]] end)[]
               | (if type == "string" then {id: .} elif type == "object" then . else {} end)
               | select(.id | strings) | {id}],
      running: [(.running // [])[] | select(type == "object") | select(sl_mine($me))
                | {job: (.job | numbers // 0), title: (.title | strings // ""), flags: (.flags | strings // "")}],
      threads: ((.threads | if type == "array" then . else [] end) as $t
                | {waiting: ([$t[] | select(type == "object" and .state == "waiting-on-you")] | length),
                   open: ([$t[] | select(type == "object" and .state == "open")] | length),
                   parked: ([$t[] | select(type == "object" and .state == "parked")] | length)})}
    + (if $st then {stats: $st} else {} end)
    + (if $me then {running_total: ([(.running // [])[] | select(type == "object") | select(((.flags | strings // "") | split(",") | index("autopilot")) == null)] | length)} else {} end)' "$f" 2>/dev/null || true
}

# A running row belongs in this session's view (T20261211-369114): no resolved session ($me null) keeps every row, as before;
# otherwise rows of this session, legacy rows with no session, and rows of a dead session on this repo (or with no repo) stay;
# rows of another LIVE session are hidden. Same ownership rule as ledger.sh reconcile.
SL_JQ_MINE='def sl_mine($me):
  if $me == null then true else
    (.session | strings // "") as $s
    | if $s == "" then true
      elif ($me.ids | index($s)) != null then true
      elif ([$me.live_ids[]] | index($s)) != null then false
      else ((.repo | strings // "") == "" or (.repo | strings // "") == $me.repo) end
  end;
'

# The anchor chip text (T20261212-121402; design T20261212-346166 section 7): `anchor · repo` when the session's active repo
# (set by `/repo switch`) differs from its anchor, the anchor alone otherwise, `unanchored` for a record whose anchor was refused.
# $1 = session id. One registry file read (the record <sessions>/<id>.json, or the record listing the id in `aliases`) and one jq;
# no session.sh spawn. Nothing (status 0) when there is no registry, no id or no record, so an unregistered session shows no chip.
sl-anchor-chip() {
  local sid="${1:-}" d n f
  [ -n "$sid" ] || return 0
  d=$(sl-sessions-dir); [ -n "$d" ] && [ -d "$d" ] || return 0
  n=$(printf '%s' "$sid" | tr -c 'A-Za-z0-9._-' '_'); n="${n#.}"
  f="$d/$n.json"
  if [ ! -f "$f" ]; then
    f=$(jq -r --arg s "$sid" 'select((.aliases // []) | index($s)) | input_filename' "$d"/*.json 2>/dev/null | head -n 1)
    [ -n "$f" ] && [ -f "$f" ] || return 0
  fi
  jq -r '(.anchor // "") as $a | (.active_repo // "") as $r
    | if .anchor_status == "refused" then "unanchored" elif $a == "" then empty
      elif $r != "" and $r != $a then "\($a) · \($r)" else $a end' "$f" 2>/dev/null || true
}

# sl-active-record <session id> — "<active_repo_path><TAB><active_repo>" of this session's record, one file read (T20261214-100864);
# nothing when there is no record, no id or neither field is set.
sl-active-record() {
  local sid="${1:-}" d n f
  [ -n "$sid" ] || return 0
  d=$(sl-sessions-dir); [ -n "$d" ] && [ -d "$d" ] || return 0
  n=$(printf '%s' "$sid" | tr -c 'A-Za-z0-9._-' '_'); n="${n#.}"
  f="$d/$n.json"
  if [ ! -f "$f" ]; then
    f=$(jq -r --arg s "$sid" 'select((.aliases // []) | index($s)) | input_filename' "$d"/*.json 2>/dev/null | head -n 1)
    [ -n "$f" ] && [ -f "$f" ] || return 0
  fi
  jq -r '[(.active_repo_path // ""), (.active_repo // "")] | select(.[0] != "" or .[1] != "") | @tsv' "$f" 2>/dev/null || true
}

# The session registry as this session sees it, for the chip and the per-session jobs count (T20261211-369114).
# $1 = this session's id (hook JSON session_id). One compact object {label, repo, ids, live_ids, others, other_labels} when the registry
# lists TWO OR MORE live sessions and one of them is this one; nothing in every other case (no registry, no id, one live session,
# unknown caller, unreadable or slow registry), so the HUD is unchanged. `running_total` (ledger) counts the profile's running rows without the autopilot flag, like the WORKING count. One bounded call (2 s) of `_session/session.sh list`.
# The registry applies only when CCXP_SESSIONS_DIR is set or the ledger sits directly in the profile dir (same rule as ledger.sh).
sl-session-json() {
  local sid="${1:-}" dir="${CCXP_SESSIONS_DIR:-}" script="$_SL_DIR/../../_session/session.sh" live
  [ -n "$sid" ] && [ -r "$script" ] || return 0
  sl-isolated && return 0   # one ledger per session: no registry-based row filter, no chip (the HUD never shows other sessions)
  if [ -z "$dir" ]; then
    [ -n "${CCXP_PROFILE_DIR:-}" ] && [ "$(dirname "$(sl-ledger-file)")" = "${CCXP_PROFILE_DIR%/}" ] || return 0
    dir="${CCXP_PROFILE_DIR%/}/ccxp-sessions"
  fi
  [ -d "$dir" ] || return 0
  live=$(sl-run-timeout 2 env CCXP_SESSIONS_DIR="$dir" bash "$script" list --json 2>/dev/null) || return 0
  [ -n "$live" ] || return 0
  printf '%s' "$live" | jq -c --arg sid "$sid" '
    if type != "array" then empty else
      [.[] | select(type == "object") | {label: (.label | strings // ""), repo: (.repo | strings // ""),
         ids: ([(.session | strings // "")] + [(.aliases // [])[] | strings] | map(select(. != "")))}] as $l
      | ($l | map(select(.ids | index($sid) != null)) | first) as $me
      | select($me != null and ($l | length) >= 2)
      | {label: $me.label, repo: $me.repo, ids: $me.ids, live_ids: [$l[].ids[]], others: (($l | length) - 1),
         other_labels: [$l[] | select((.ids | index($sid)) == null) | .label | select(. != "")]}
    end' 2>/dev/null || true
}

# --- Queue source: the repo's default branch instead of this clone's working tree (T20261104-420419) ---
# `queue.source = "default-branch"` reads dev/TODO and dev/EPICS from origin/<default> with git object
# reads only (no checkout, nothing written in the working tree), so a clone that is far behind origin
# still shows what origin has. The fetch that keeps origin/<default> fresh is cached, detached and rate
# limited, like the CI and version lookups. Test hooks: HUD_QUEUE_STATE_DIR (stamp dir),
# HUD_QUEUE_FETCH_SYNC=1 (fetch in the foreground), HUD_QUEUE_FETCH_TTL (seconds between fetches).
HUD_QUEUE_FETCH_TTL="${HUD_QUEUE_FETCH_TTL:-120}"
HUD_QUEUE_FETCH_TIMEOUT=15
HUD_QUEUE_BRANCH_RE='^[A-Za-z0-9][A-Za-z0-9._/-]{0,100}$'

# $1 repo root -> the default branch name (from refs/remotes/origin/HEAD, else origin/main, else
# origin/master when that remote-tracking ref exists), or nothing. No network, no gh.
sl-default-branch() {
  local root="$1" ref b=""
  if ref=$(git -C "$root" symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null) && [ -n "$ref" ]; then
    # origin/HEAD is authoritative: an unusable name or a missing target means "unknown" (marked
    # working-tree fallback), never a guess at main/master.
    b="${ref#refs/remotes/origin/}"
    [[ "$b" =~ $HUD_QUEUE_BRANCH_RE ]] && git -C "$root" rev-parse --verify -q "refs/remotes/origin/$b" >/dev/null 2>&1 && printf '%s' "$b"
    return 0
  fi
  local cand
  for cand in main master; do
    if git -C "$root" rev-parse --verify -q "refs/remotes/origin/$cand" >/dev/null 2>&1; then printf '%s' "$cand"; return 0; fi
  done
  return 0
}

# $1 repo root $2 branch -> 0 when dev/TODO/queue.md exists in the working tree or in the local
# refs/remotes/origin/<branch> tree (no network). A queue that exists only on origin, in neither,
# is picked up once something fetches it (documented limit).
_sl-queue-anywhere() {
  [ -f "$1/dev/TODO/queue.md" ] || git -C "$1" cat-file -e "refs/remotes/origin/$2:dev/TODO/queue.md" 2>/dev/null
}

# $1 repo root $2 branch -> at most one detached `git fetch origin <branch>` per HUD_QUEUE_FETCH_TTL
# (stamped BEFORE the attempt, so an offline remote is not retried every poll). Never blocks, never
# prompts for credentials, silent on failure, no garbage collection, nothing in the working tree.
sl-queue-fetch() {
  local root="$1" branch="$2" dir stamp now last=0 key
  git -C "$root" remote get-url origin >/dev/null 2>&1 || return 0
  dir="${HUD_QUEUE_STATE_DIR:-${CCXP_PROFILE_DIR:-}/state/hud-queue}"
  mkdir -p "$dir" 2>/dev/null || return 0
  key=$(printf '%s' "$root" | cksum | cut -d' ' -f1)
  stamp="$dir/fetch-$key"
  now=$(date +%s)
  if [ -f "$stamp" ]; then
    last=$(stat -c %Y "$stamp" 2>/dev/null || stat -f %m "$stamp" 2>/dev/null) || last=0
    [[ "$last" =~ ^[0-9]+$ ]] || last=0
    [ "$last" -le "$now" ] || last=0 # a future stamp (clock skew) must not stop fetching
  fi
  [ $((now - last)) -ge "$HUD_QUEUE_FETCH_TTL" ] || return 0
  : > "$stamp" 2>/dev/null || return 0
  if [ "${HUD_QUEUE_FETCH_SYNC:-}" = 1 ]; then
    _sl-queue-fetch-run "$root" "$branch"
  else
    ( _sl-queue-fetch-run "$root" "$branch" ) </dev/null >/dev/null 2>&1 &
    disown 2>/dev/null || true
  fi
  return 0
}

# git >= 2.29 can fetch without overwriting .git/FETCH_HEAD (so a user's `git fetch x; git merge FETCH_HEAD` is never disturbed).
_sl-git-has-no-fetch-head() {
  local v; v=$(git --version 2>/dev/null | sed -E 's/^[^0-9]*([0-9]+)\.([0-9]+).*/\1 \2/')
  set -- $v
  [ -n "${1:-}" ] && { [ "$1" -gt 2 ] || { [ "$1" -eq 2 ] && [ "${2:-0}" -ge 29 ]; }; }
}

_sl-queue-fetch-run() {
  local nofh=()
  _sl-git-has-no-fetch-head && nofh=(--no-write-fetch-head)
  GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true GCM_INTERACTIVE=never GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-$(git config --get core.sshCommand 2>/dev/null || echo ssh)} -o BatchMode=yes -o ConnectTimeout=5" \
    sl-run-timeout "$HUD_QUEUE_FETCH_TIMEOUT" git -C "$1" -c gc.auto=0 -c maintenance.auto=false fetch --quiet --no-tags --no-recurse-submodules "${nofh[@]}" origin "$2" >/dev/null 2>&1 || true
}

# $1 repo root $2 ref $3 empty dest dir -> dev/TODO and dev/EPICS of $2 extracted under $3 (object reads
# only: `git archive` of the commit; the working tree is never touched). Non-zero when dev/TODO is absent.
sl-queue-materialize() {
  local root="$1" ref="$2" dest="$3" paths=() p
  for p in dev/TODO dev/EPICS; do
    git -C "$root" cat-file -e "$ref:$p" 2>/dev/null && paths+=("$p")
  done
  [ "${#paths[@]}" -gt 0 ] || return 1
  # No lazy fetch from a promisor remote (partial clone) and no credential prompt: an unreadable blob means fallback.
  GIT_NO_LAZY_FETCH=1 GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true GCM_INTERACTIVE=never \
    git -C "$root" archive --format=tar "$ref" "${paths[@]}" 2>/dev/null | tar -x -C "$dest" 2>/dev/null
  local rcs=("${PIPESTATUS[@]}")
  [ "${rcs[0]}" -eq 0 ] && [ "${rcs[1]}" -eq 0 ]
}

# Queue breakdown of <repo>/dev/TODO/queue.md -> one compact JSON object, or nothing
# when the repo has no queue (the HUD then shows no queue cell). Deterministic, no LLM,
# one awk over the queued task files plus one jq; read-only, never fails.
#   {"total","ready","blocked","epic","claimed","apclaimed","needs"}
# Every queued task line (`- [T<id>](file.md)...`, struck-through lines are not tasks)
# lands in EXACTLY ONE of ready|blocked|epic|claimed, first match wins, so those four always
# sum to total; apclaimed is an extra count from the autopilot state file:
#   epic      the frontmatter has a `children:` key, or the task is the parent of a dev/EPICS/E*.md epic (that file has a
#             `Parent design task:` / `Parent:` line naming it), or a deliberate uppercase
#             marker: the title starts with `EPIC` / contains `— EPIC`, or the status has the
#             standalone word EPIC. Free-text "umbrella"/"epic" is NOT a signal (product
#             terms and prose misfire). Plain members of a dev/EPICS epic stay takeable.
#   blocked   an open dependency: a `depends_on:` entry, or the legacy `Blocked by T<id>` status, naming a
#             task that is still in dev/TODO/; or a task named in an open task's legacy `blocks:` line
#             (compat reader). A resolved dependency is not blocked. The old status words BLOCKED / SUPERVISED / needs manual /
#             sign-off are no longer a bucket: such a task counts as claimed or ready like any other.
#             Nothing is derived from any marker text (T20261102-296642).
#   claimed   `claimed_by:` set to a clone other than this one / the autopilot's dispatch clones
#   ready     everything else: what the autopilot can take
#             (An old state file's `visits` / `parked` keys are ignored: the park path is retired.)
#   needs     (extra, not a bucket) = queued tasks with an external `depends_on:` entry (any entry that is not a task id: human,
#             vpn, owner-decision, person:, ext:; d101) or a legacy non-empty `needs:` (read until dropped). It is never counted as
#             waiting on deps by itself; a task can be in a bucket and in needs.
#   apclaimed (extra, not a bucket) = the queued tasks whose `claimed_by:` is the claimant id of one of the autopilot's
#             dispatch clones (the state file's `dispatch_clone_path` and the values of `dispatch_clone_paths`, existing
#             directories only), whatever bucket they are in: the autopilot's claims, next to its busy slots ("working").
#             Read-only from the same task files as the buckets, no network. 0 while the autopilot is off or has no state.
# autopilot state (state.json in its data directory) is read only while status is on|paused, for its
# dispatch clone paths (so the clones' own claims count as this clone's, not as another session's). An old state
# file's `holds` key is ignored.
# A queue line whose task file is missing has no hints and counts as ready.
sl-queue-json() {
  local repo_root="$1" want_src="${2:-working-tree}" src_root todo q
  local extra='{}' tmp=""
  src_root="$repo_root"
  if [ "$want_src" = default-branch ]; then
    # Never fatal: when origin/<default> cannot be read, fall back to the working tree and say so.
    local br; br=$(sl-default-branch "$repo_root")
    extra='{"source":"working-tree","fallback":true}'
    # No queue anywhere (working tree or the local origin/<default> tree): skip the fetch, the temp
    # dir and the archive altogether, so a repo without a queue costs nothing per poll.
    if [ -n "$br" ] && _sl-queue-anywhere "$repo_root" "$br"; then
      sl-queue-fetch "$repo_root" "$br"
      if git -C "$repo_root" rev-parse --verify -q "refs/remotes/origin/$br^{commit}" >/dev/null 2>&1; then
        # A helper killed mid-archive (the mod's 5 s limit) cannot clean up: sweep our own stale temp dirs first.
        find "${TMPDIR:-/tmp}" -maxdepth 1 -type d -name 'hud-queue.??????' -mmin +10 -exec rm -rf {} + 2>/dev/null || true
        tmp=$(mktemp -d "${TMPDIR:-/tmp}/hud-queue.XXXXXX" 2>/dev/null) || tmp=""
        if [ -n "$tmp" ] && sl-queue-materialize "$repo_root" "refs/remotes/origin/$br" "$tmp"; then
          src_root="$tmp"
          extra=$(jq -n -c --arg b "$br" '{source: "default-branch", branch: $b}')
        fi
      fi
    fi
  fi
  _sl-queue-json "$repo_root" "$src_root" "$extra"
  local rc=$?
  [ -z "$tmp" ] || rm -rf "$tmp" 2>/dev/null || true
  return $rc
}

# $1 repo root (clone identity, autopilot state) $2 root holding dev/TODO and dev/EPICS to read $3 extra JSON to merge in
_sl-queue-json() {
  local repo_root="$1" src_root="$2" extra="$3" todo q
  todo="$src_root/dev/TODO"; q="$todo/queue.md"
  [ -f "$q" ] || return 0
  local rows="" files=() id file base
  while IFS='|' read -r id file; do
    [ -n "$id" ] || continue
    base="${file##*/}"
    rows+="$id"$'\n'
    [ -f "$todo/$base" ] && files+=("$todo/$base")
  done < <(grep -E '^- \[T[0-9]+-[0-9]+\]\(' "$q" 2>/dev/null | sed -E 's/^- \[(T[0-9]+-[0-9]+)\]\(([^)]*)\).*/\1|\2/')
  local info=""
  if [ "${#files[@]}" -gt 0 ]; then
    info=$(awk '
      function ext(v,   a, m, i, t) { sub(/^[ \t]*-/, "", v); gsub(/[][]/, "", v); m = split(v, a, ","); for (i = 1; i <= m; i++) { t = a[i]; gsub(/^[ \t"\x27]+|[ \t"\x27]+$/, "", t); if (t != "" && t != "null" && t != "~" && t !~ /^T[0-9]+-[0-9]+$/) needs = 1 } }
      function flush() { if (id != "") printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n", id, status, claimed, title, kids, deps, needs; id = "" }
      FNR == 1 { flush(); n = 0; status = claimed = title = deps = ""; kids = 0; indep = 0; needs = 0; inneeds = 0
        id = FILENAME; sub(/^.*\//, "", id); if (match(id, /^T[0-9]+-[0-9]+/)) id = substr(id, RSTART, RLENGTH); else id = "" }
      /\r$/ { sub(/\r$/, "") }
      $0 == "---" && n < 2 { n++; next }
      n == 1 && /^depends_on:/ { indep = 1; v = $0; sub(/#.*$/, "", v); deps = deps " " v; sub(/^depends_on:/, "", v); ext(v); next }
      n == 1 && indep && /^[ \t]*-/ { v = $0; sub(/#.*$/, "", v); deps = deps " " v; ext(v); next }
      n == 1 && indep && /^[ \t]*(#.*)?$/ { next }
      n == 1 && indep { indep = 0 }
      n == 1 && /^needs:/ { inneeds = 1; v = $0; sub(/^needs:/, "", v); sub(/#.*$/, "", v); gsub(/[][ \t"\x27]/, "", v); if (v != "" && v != "null" && v != "~") needs = 1; next }
      n == 1 && inneeds && /^[ \t]*-/ { needs = 1; next }
      n == 1 && inneeds && /^[ \t]*(#.*)?$/ { next }
      n == 1 && inneeds { inneeds = 0 }
      n == 1 && /^status:/ { v = $0; sub(/^status:[ \t]*/, "", v); gsub(/\t/, " ", v); status = v; next }
      n == 1 && /^claimed_by:/ { v = $0; sub(/^claimed_by:[ \t]*/, "", v); gsub(/[ \t]+$/, "", v); if (v ~ /^(null|~|"")$/) v = ""; claimed = v; next }
      n == 1 && /^children:/ { kids = 1; next }
      n >= 2 && title == "" && /^# / { title = $0; gsub(/\t/, " ", title) }
      END { flush() }' "${files[@]}" 2>/dev/null) || info=""
  fi
  # ids named by an open task's legacy `blocks:` line (flow or list form): those tasks are blocked too
  local lblocks="" tfs=("$todo"/T*.md)
  if [ -f "${tfs[0]}" ]; then
    lblocks=$(awk '
      FNR == 1 { fm = 0; inb = 0; done = 0 }
      { sub(/\r$/, "") }
      done { next }
      FNR == 1 && $0 == "---" { fm = 1; next }
      fm && $0 == "---" { fm = 0; done = 1; next }
      !fm { next }
      /^blocks:/ { inb = 1; v = $0; sub(/#.*$/, "", v); print v; next }
      inb && /^[ \t]*-/ { v = $0; sub(/#.*$/, "", v); print v; next }
      inb && /^[ \t]*(#.*)?$/ { next }
      { inb = 0 }' "${tfs[@]}" 2>/dev/null | grep -oE 'T[0-9]+-[0-9]+' || true)
  fi
  local parents; parents=$(cat "$src_root"/dev/EPICS/E*.md 2>/dev/null \
    | grep -iE '^[*_ ]*parent( design task)?[*_ ]*:' | sed -E 's/^[^T]*(T[0-9]+-[0-9]+).*/\1/' | grep -E '^T[0-9]+-[0-9]+$' || true)
  local open_ids; open_ids=$(ls "$todo" 2>/dev/null | grep -oE '^T[0-9]+-[0-9]+' || true)
  # The autopilot's dispatch clones (slot 1 and the others), only while it is on or paused: one path per line.
  local sf dd ap_clones="" ap_ids="" me1 p cid
  dd=$(sl-ap-data-dir "$repo_root"); sf="${dd:-/nonexistent}/state.json"
  if [ -f "$sf" ]; then
    ap_clones=$(jq -r 'select(.schema == 2 and (.status == "on" or .status == "paused"))
      | ([(.dispatch_clone_path | strings)] + [((.dispatch_clone_paths | objects) // {}) | .[] | strings]) | .[] | select(. != "")' "$sf" 2>/dev/null) || ap_clones=""
  fi
  me1=$(sl-clone-id "$repo_root")
  while IFS= read -r p; do
    [ -n "$p" ] && [ -d "$p" ] || continue
    cid=$(sl-clone-id "$p"); [ -z "$cid" ] || ap_ids+="$cid"$'\n'
  done <<<"$ap_clones"
  jq -n -c --arg rows "$rows" --arg info "$info" --arg open "$open_ids" --arg parents "$parents" --arg lblocks "$lblocks" --arg apids "$ap_ids" --arg me1 "$me1" --argjson extra "$extra" '
    ($info | split("\n") | map(select(. != "") | split("\t") | {key: .[0], value: {status: (.[1] // ""), claimed: (.[2] // ""), title: (.[3] // ""), kids: ((.[4] // "0") == "1"), deps: ((.[5] // "") | [scan("T[0-9]+-[0-9]+")]), needs: ((.[6] // "0") == "1")}}) | from_entries) as $meta
    | ($lblocks | split("\n") | map(select(. != ""))) as $legacyBlocked
    | ($open | split("\n") | map(select(. != ""))) as $openIds
    | ($parents | split("\n") | map(select(. != ""))) as $epicParents
    | ($rows | split("\n") | map(select(. != ""))) as $ids
    | ($apids | split("\n") | map(select(. != ""))) as $apIds
    | [$ids[] | . as $id | ($meta[$id] // {status: "", claimed: "", title: "", kids: false, deps: []}) as $m
        | ($m.status) as $s
        | (if $m.kids or ($epicParents | index($id)) != null or ($m.title | test("^# T[0-9]+-[0-9]+: EPIC\\b|— EPIC\\b")) or ($s | test("\\bEPIC\\b")) then "epic"
           elif ([$s | scan("(?i:blocked by) (T[0-9]+-[0-9]+)") | .[0]] + $m.deps | any(. as $b | $openIds | index($b) != null)) or ($legacyBlocked | index($id)) != null then "blocked"
           elif $m.claimed != "" and $m.claimed != $me1 and ($apIds | index($m.claimed)) == null then "claimed"
           else "ready" end)] as $b
    | {total: ($ids | length)} + (["ready", "blocked", "epic", "claimed"] | map({key: ., value: (. as $k | $b | map(select(. == $k)) | length)}) | from_entries)
      + {apclaimed: ([$ids[] | (($meta[.] // {claimed: ""}).claimed) as $c | select($c != "" and ($apIds | index($c)) != null)] | length), needs: ([$ids[] | select(($meta[.] // {needs: false}).needs)] | length)} + $extra' 2>/dev/null || true
}

# $1 last-input state dir, $2 session_id -> epoch seconds of the last prompt
# this session submitted (the cache file's mtime, written by the
# UserPromptSubmit hook), or nothing. A session_id with a path separator (or
# exactly "." / "..") is rejected, mirroring last-input-hook.sh's
# li-safe-session-id, so a payload can never make this read outside the dir.
sl-last-input-epoch() {
  local dir="$1" session_id="$2" file mtime
  [ -n "$session_id" ] || return 0
  case "$session_id" in
    */*|.|..) return 0 ;;
  esac
  file="$dir/$session_id"
  [ -r "$file" ] || return 0
  mtime=$(stat -c %Y "$file" 2>/dev/null || stat -f %m "$file" 2>/dev/null) || return 0
  [[ "$mtime" =~ ^[0-9]+$ ]] && printf '%s' "$mtime"
  return 0
}
