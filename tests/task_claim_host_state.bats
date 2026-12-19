#!/usr/bin/env bats
# _tc_host_state (T20261215-363036): what this machine knows about the holder of a claim.
# Fixtures only: a throwaway claimant state dir, a throwaway session registry, real sleep processes.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  isolate_claimant_state
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/reg"
  export TASK_CLAIM_QUIET=1
  unset CCXP_SESSION CCXP_SESSION_PID
  source "$REPO_ROOT/_session/task_claim.sh"
  WS="$BATS_TEST_TMPDIR/ws"; mkdir -p "$WS/clone" "$WS/other" "$WS/clone/sub"
  git init -q "$WS/clone"; git init -q "$WS/other"
  spawn_sleeper 300; P1=$SPAWNED_PID; spawn_sleeper 300; P2=$SPAWNED_PID
  ME=cafe0000-1111-2222-3333-444455556666
  export CLAUDE_CODE_SESSION_ID="$ME"
  # the calling session is registered, live (this shell)
  bash "$REPO_ROOT/_session/session.sh" register --session "$ME" --pid "$$" --cwd "$WS/other" </dev/null
  ID="$(claimant_id "$WS/clone")"
  claimant_cache_record "$ID" "$WS/clone"
}

teardown() { kill "$P1" "$P2" 2>/dev/null || true; }

reg() { bash "$REPO_ROOT/_session/session.sh" register --session "$1" --pid "$2" --cwd "$3" </dev/null; }
state() { _tc_host_state "${1:-$ID}" "${2:-}"; }

@test "an id from another machine is unknown" {
  [ "$(state cc1-ffffffff:0123456789abcdef beef1234)" = unknown ]
}

@test "a human or legacy claim is unknown" {
  [ "$(state Alex)" = unknown ]
  [ "$(state deadbeef@host)" = unknown ]
}

@test "an id this machine never cached is unknown" {
  other="$(claimant_id "$WS/other")"
  [ "$(state "$other")" = unknown ]
}

@test "a removed clone with a populated parent is gone, and a live record does not change that" {
  reg sess-aaaa1111 "$P1" "$WS/clone"
  [ "$(state "$ID" aaaa1111)" = alive ]
  rm -rf "$WS/clone"
  [ "$(state "$ID" aaaa1111)" = gone ]
  [ "$(state "$ID" '')" = gone ]
}

@test "a clone whose parent is an empty mount point is not gone" {
  mkdir -p "$WS/mnt"
  mid="$(claimant_id "$WS/mnt/c")"; claimant_cache_record "$mid" "$WS/mnt/c"
  [ "$(state "$mid" beef1234)" = unknown ]
}

@test "alive by the session suffix" {
  reg sess-aaaa1111 "$P1" "$WS/elsewhere"
  [ "$(state "$ID" aaaa1111)" = alive ]
}

@test "alive by an alias: the id rotated through /clear" {
  reg sess-new-bbbb2222 "$P1" "$WS/elsewhere"
  jq '.aliases = ["sess-old-cccc3333"]' "$CCXP_SESSIONS_DIR/sess-new-bbbb2222.json" > "$BATS_TEST_TMPDIR/r.json"
  mv "$BATS_TEST_TMPDIR/r.json" "$CCXP_SESSIONS_DIR/sess-new-bbbb2222.json"
  [ "$(state "$ID" cccc3333)" = alive ]
}

@test "alive by a live session working in the claim's clone, whatever its id" {
  reg sess-zzzz9999 "$P1" "$WS/clone/sub"
  [ "$(state "$ID" aaaa1111)" = alive ]
}

@test "alive by a live session whose active repo is the claim's clone" {
  reg sess-hub0000 "$P1" "$WS/elsewhere"
  jq --arg p "$WS/clone" '.active_repo_path = $p' "$CCXP_SESSIONS_DIR/sess-hub0000.json" > "$BATS_TEST_TMPDIR/r.json"
  mv "$BATS_TEST_TMPDIR/r.json" "$CCXP_SESSIONS_DIR/sess-hub0000.json"
  [ "$(state "$ID" aaaa1111)" = alive ]
}

_age_record() { # <session> <seconds ago>: make the record's last heartbeat old
  jq --argjson ts "$(( $(date +%s) - $2 ))" '.last_seen_ts = $ts' "$CCXP_SESSIONS_DIR/$1.json" > "$BATS_TEST_TMPDIR/r.json"
  mv "$BATS_TEST_TMPDIR/r.json" "$CCXP_SESSIONS_DIR/$1.json"
}

@test "dead: the matching record belongs to a process that is gone and has stopped heartbeating" {
  reg sess-dddd4444 "$P2" "$WS/elsewhere"
  kill "$P2"; wait "$P2" 2>/dev/null || true
  _age_record sess-dddd4444 7200
  [ "$(state "$ID" dddd4444)" = dead ]
}

@test "a record with a dead pid but a fresh heartbeat is unknown, not dead (the hook registered the wrong pid)" {
  reg sess-dddd4444 "$P2" "$WS/elsewhere"
  kill "$P2"; wait "$P2" 2>/dev/null || true
  [ "$(state "$ID" dddd4444)" = unknown ]
  _age_record sess-dddd4444 600
  [ "$(state "$ID" dddd4444)" = unknown ]
}

@test "the heartbeat age needed for dead follows TASK_CLAIM_DEAD_HOURS" {
  reg sess-dddd4444 "$P2" "$WS/elsewhere"
  kill "$P2"; wait "$P2" 2>/dev/null || true
  _age_record sess-dddd4444 7200
  TASK_CLAIM_DEAD_HOURS=3 run state "$ID" dddd4444
  [ "$output" = unknown ]
  TASK_CLAIM_DEAD_HOURS=2 run state "$ID" dddd4444
  [ "$output" = dead ]
}

@test "a record without a live flag or heartbeat time is never dead" {
  reg sess-dddd4444 "$P2" "$WS/elsewhere"
  kill "$P2"; wait "$P2" 2>/dev/null || true
  jq 'del(.last_seen_ts)' "$CCXP_SESSIONS_DIR/sess-dddd4444.json" > "$BATS_TEST_TMPDIR/r.json"
  mv "$BATS_TEST_TMPDIR/r.json" "$CCXP_SESSIONS_DIR/sess-dddd4444.json"
  [ "$(state "$ID" dddd4444)" = unknown ]
}

@test "unknown: no record matches the suffix (never registered, or swept)" {
  [ "$(state "$ID" eeee5555)" = unknown ]
}

@test "unknown: an empty suffix with nobody in the clone" {
  [ "$(state "$ID" '')" = unknown ]
}

@test "unknown: the registry does not know the caller, so it is not trusted" {
  reg sess-dddd4444 "$P2" "$WS/elsewhere"
  kill "$P2"; wait "$P2" 2>/dev/null || true
  CLAUDE_CODE_SESSION_ID=never-registered run state "$ID" dddd4444
  [ "$output" = unknown ]
  unset CLAUDE_CODE_SESSION_ID
  run state "$ID" dddd4444
  [ "$output" = unknown ]
}

@test "unknown: a missing registry directory" {
  rm -rf "$CCXP_SESSIONS_DIR"
  [ "$(state "$ID" dddd4444)" = unknown ]
}

# --- _tc_reclaimable wiring: hours, the three windows, own PRs ---------------

_rc_task() {
  TASK_CLAIM_DIR="$BATS_TEST_TMPDIR/dev/TODO"; mkdir -p "$TASK_CLAIM_DIR"
  cat > "$TASK_CLAIM_DIR/T1-a.md" <<TASK
---
status: In Progress
claimed_by: cc1-a1b2c3d4:9f8e7d6c5b4a3210
claimed_session: aaaa1111
---

# T1
TASK
}
# _rc <commit_hours> <pr_hours> <host_state> [reclaimable args...]
_rc() {
  local c="$1" p="$2" h="$3"; shift 3
  _tc_hours_since_last_commit() { printf '%s' "$c"; }
  _tc_pr_activity_hours() { printf '%s' "$p"; }
  _tc_has_live_run() { printf ''; }
  _tc_host_state() { printf '%s' "$h"; }
  _tc_reclaimable T1 "$@"
}

@test "reclaimable: the base window is 12 hours" {
  _rc_task; unset TASK_CLAIM_STALE_HOURS TASK_CLAIM_STALE_DAYS
  [ "$(_rc 11 99999 unknown)" = live ]
  [ "$(_rc 12 99999 unknown)" = reclaimable ]
}

@test "reclaimable: TASK_CLAIM_STALE_HOURS sets the base window, and wins over the legacy days variable" {
  _rc_task
  TASK_CLAIM_STALE_HOURS=3 TASK_CLAIM_STALE_DAYS=9
  [ "$(_rc 2 99999 unknown)" = live ]
  [ "$(_rc 3 99999 unknown)" = reclaimable ]
}

@test "reclaimable: the legacy TASK_CLAIM_STALE_DAYS still works, times 24" {
  _rc_task; unset TASK_CLAIM_STALE_HOURS; TASK_CLAIM_STALE_DAYS=2
  [ "$(_rc 47 99999 unknown)" = live ]
  [ "$(_rc 48 99999 unknown)" = reclaimable ]
}

@test "reclaimable: a positional number is days (legacy), --hours is hours" {
  _rc_task; unset TASK_CLAIM_STALE_HOURS TASK_CLAIM_STALE_DAYS
  [ "$(_rc 47 99999 unknown 2)" = live ]
  [ "$(_rc 48 99999 unknown 2)" = reclaimable ]
  [ "$(_rc 4 99999 unknown --hours 5)" = live ]
  [ "$(_rc 5 99999 unknown --hours 5)" = reclaimable ]
}

@test "reclaimable: --hours needs a number" {
  _rc_task
  run -64 _tc_reclaimable T1 --hours soon
}

@test "reclaimable: gone is reclaimable at once, dead after the dead window, alive after the alive window" {
  _rc_task; unset TASK_CLAIM_STALE_HOURS TASK_CLAIM_STALE_DAYS TASK_CLAIM_DEAD_HOURS TASK_CLAIM_ALIVE_HOURS
  [ "$(_rc 0 0 gone)" = reclaimable ]
  [ "$(_rc 0 99999 dead)" = live ]
  [ "$(_rc 1 99999 dead)" = reclaimable ]
  [ "$(_rc 47 99999 alive)" = live ]
  [ "$(_rc 48 99999 alive)" = reclaimable ]
}

@test "reclaimable: TASK_CLAIM_DEAD_HOURS and TASK_CLAIM_ALIVE_HOURS tune the windows; alive is never shorter than the base" {
  _rc_task; unset TASK_CLAIM_STALE_DAYS
  TASK_CLAIM_DEAD_HOURS=2 TASK_CLAIM_ALIVE_HOURS=20
  [ "$(_rc 1 99999 dead)" = live ]
  [ "$(_rc 2 99999 dead)" = reclaimable ]
  TASK_CLAIM_STALE_HOURS=30
  [ "$(_rc 25 99999 alive)" = live ]
  [ "$(_rc 30 99999 alive)" = reclaimable ]
}

@test "reclaimable asks the probe about this claim and its session suffix" {
  _rc_task
  _tc_hours_since_last_commit() { printf '99999'; }
  _tc_pr_activity_hours() { printf '99999'; }
  _tc_has_live_run() { printf ''; }
  _tc_host_state() { printf '%s|%s' "$1" "$2" > "$BATS_TEST_TMPDIR/probe"; printf 'unknown'; }
  _tc_reclaimable T1 >/dev/null
  [ "$(cat "$BATS_TEST_TMPDIR/probe")" = "cc1-a1b2c3d4:9f8e7d6c5b4a3210|aaaa1111" ]
}

# --- the gatherers: hours, and the taker's own PRs ---------------------------

@test "_tc_hours_since_last_commit counts whole hours" {
  d="$BATS_TEST_TMPDIR/hrepo"; mkdir -p "$d"; git -C "$d" init -q; git_identity "$d"
  old="$(( $(date +%s) - 5*3600 - 600 ))"
  (cd "$d" && GIT_COMMITTER_DATE="$old +0000" GIT_AUTHOR_DATE="$old +0000" git commit -q --allow-empty -m "work on T20261215-363036")
  cd "$d"
  [ "$(_tc_hours_since_last_commit T20261215-363036)" = 5 ]
  [ "$(_tc_hours_since_last_commit T20000101-000000)" = 99999 ]
}

@test "_tc_pr_activity_hours ignores the claim PR and the checked-out branch, keeps the holder's PR" {
  d="$BATS_TEST_TMPDIR/prrepo"; mkdir -p "$d"; git -C "$d" init -q -b t20261215-363036-mine; git_identity "$d"
  git -C "$d" commit -q --allow-empty -m init; cd "$d"
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; old="$(date -u -v-30H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '30 hours ago' +%Y-%m-%dT%H:%M:%SZ)"
  PRS="[{\"updatedAt\":\"$now\",\"headRefName\":\"t20261215-363036-claim\",\"body\":\"\",\"title\":\"\"},{\"updatedAt\":\"$now\",\"headRefName\":\"t20261215-363036-mine\",\"body\":\"\",\"title\":\"\"},{\"updatedAt\":\"$old\",\"headRefName\":\"t20261215-363036-theirs\",\"body\":\"\",\"title\":\"\"}]"
  _session_gh() { printf '%s' "$PRS"; }
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 30 ]
  PRS="[{\"updatedAt\":\"$now\",\"headRefName\":\"t20261215-363036-claim\",\"body\":\"\",\"title\":\"\"}]"
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 99999 ]
}

@test "_tc_has_live_run does not look at the taker's own PR branch" {
  d="$BATS_TEST_TMPDIR/lrrepo"; mkdir -p "$d"; git -C "$d" init -q -b main; git_identity "$d"
  git -C "$d" commit -q --allow-empty -m init; cd "$d"
  _session_gh() {
    case "$1" in
      pr) printf '[{"updatedAt":"2026-01-01T00:00:00Z","headRefName":"t20261215-363036-claim","body":"","title":""}]' ;;
      run) echo "run-called $*" >> "$BATS_TEST_TMPDIR/runs"; printf 'in_progress\n' ;;
    esac
  }
  [ -z "$(_tc_has_live_run T20261215-363036)" ]
  [ ! -e "$BATS_TEST_TMPDIR/runs" ]
}

@test "lint_tasks.py accepts claimed_session, and a claim written by acquire lints clean" {
  d="$BATS_TEST_TMPDIR/lintrepo"; mkdir -p "$d/dev/TODO"
  cat > "$d/dev/TODO/T20261215-000001-fixture.md" <<'TASK'
---
status: In Progress
estimation: 1
claimed_by: cc1-a1b2c3d4:9f8e7d6c5b4a3210
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-000001: fixture
TASK
  run python3 -I "$REPO_ROOT/repo-conventions/scripts/lint_tasks.py" --changed "$d/dev/TODO/T20261215-000001-fixture.md"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  [[ "$output" != *claimed_session* ]]
}

# --- review fixes: unreadable PR list fails live, octal numbers, non-hex ids -

@test "in a GitHub repo an unreadable PR list reads as live activity, not as no PR" {
  d="$BATS_TEST_TMPDIR/ufrepo"; mkdir -p "$d"; git -C "$d" init -q -b main; git_identity "$d"
  git -C "$d" remote add origin git@github.com:acme/repo.git
  git -C "$d" commit -q --allow-empty -m init; cd "$d"
  _session_gh() { return 1; }
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 0 ]
  [ "$(_tc_has_live_run T20261215-363036)" = 1 ]
  _session_gh() { printf '[]'; }
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 99999 ]
  [ -z "$(_tc_has_live_run T20261215-363036)" ]
}

@test "an ssh alias origin counts as hosted, and an answer that is not a JSON array is unreadable" {
  d="$BATS_TEST_TMPDIR/aliasrepo"; mkdir -p "$d"; git -C "$d" init -q -b main; git_identity "$d"
  git -C "$d" remote add origin git@github-work:acme/repo.git
  git -C "$d" commit -q --allow-empty -m init; cd "$d"
  _session_gh() { return 1; }
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 0 ]
  _session_gh() { printf 'not json at all'; }
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 0 ]
  [ "$(_tc_has_live_run T20261215-363036)" = 1 ]
  _session_gh() { printf '{"message":"rate limited"}'; }
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 0 ]
}

@test "outside GitHub an unreadable PR list stays no PR (a repo with no origin has none)" {
  d="$BATS_TEST_TMPDIR/nogh"; mkdir -p "$d"; git -C "$d" init -q -b main; cd "$d"
  _session_gh() { return 1; }
  [ "$(_tc_pr_activity_hours T20261215-363036)" = 99999 ]
  [ -z "$(_tc_has_live_run T20261215-363036)" ]
}

@test "windows given with a leading zero are decimal" {
  unset TASK_CLAIM_STALE_HOURS TASK_CLAIM_DEAD_HOURS TASK_CLAIM_ALIVE_HOURS
  TASK_CLAIM_STALE_DAYS=08 run _tc_reclaim_windows
  [ "$output" = "192 1 192" ]
  _rc_task
  [ "$(_rc 191 99999 unknown 08)" = live ]
  [ "$(_rc 192 99999 unknown 08)" = reclaimable ]
  [ "$(_rc 9 99999 unknown --hours 09)" = reclaimable ]
}

@test "a session id that does not end in 8 lowercase hex characters writes no claimed_session" {
  [ "$(CLAUDE_CODE_SESSION_ID=pid-12345-abcdefghij _tc_session_suffix)" = "" ]
  [ "$(CLAUDE_CODE_SESSION_ID=short _tc_session_suffix)" = "" ]
  [ "$(CLAUDE_CODE_SESSION_ID=AAAAAAAA-0000-0000-0000-ABCDEF123456 _tc_session_suffix)" = "" ]
  [ "$(CLAUDE_CODE_SESSION_ID=aaaaaaaa-0000-0000-0000-abcdef123456 _tc_session_suffix)" = "ef123456" ]
}
