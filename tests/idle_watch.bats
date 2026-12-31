#!/usr/bin/env bats
# Tests for agent-pairing/scripts/idle-watch.sh (T20261226-181125): the idle check without a model.

load test_helper
WATCH="$REPO_ROOT/agent-pairing/scripts/idle-watch.sh"
PLAN="$REPO_ROOT/agent-pairing/scripts/idle-wake.sh"

setup() {
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/no-sessions"   # never read the real session registry
  export CCXP_IDLE_DIR="$BATS_TEST_TMPDIR/ccxp-idle"
  export AUTOPILOT_STATE_FILE="$BATS_TEST_TMPDIR/no-autopilot.json"
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/hud"
  export CCXP_NO_ACTIVE=1 CCXP_RITUALS=0 CCXP_IDLE_SECONDS=1 CCXP_IDLE_TICK=1
  unset CCXP_IDLE_WAKE CCXP_IDLE_WATCH CCXP_IDLE_MINUTES GH_CONFIG_DIR

  export GH_FAKE="$BATS_TEST_TMPDIR/gh-fake"
  mkdir -p "$GH_FAKE/bin"
  echo '[]' >"$GH_FAKE/runs.json"
  cat >"$GH_FAKE/bin/gh" <<'SH'
#!/usr/bin/env bash
echo "$* GH_CONFIG_DIR=${GH_CONFIG_DIR:-}" >>"$GH_FAKE/calls"
[ -e "$GH_FAKE/broken" ] && exit 1
case "$1 $2" in
  "repo view") echo main ;;
  "run list") # like gh, one listing holds the runs of the status that was asked for
    case "$*" in
      *"--status failure"*) cat "$GH_FAKE/runs.json" ;;
      *"--status timed_out"*) [ ! -e "$GH_FAKE/broken-timed_out" ] || exit 1; cat "$GH_FAKE/timed_out.json" 2>/dev/null || echo '[]' ;;
      *"--status startup_failure"*) cat "$GH_FAKE/startup_failure.json" 2>/dev/null || echo '[]' ;;
      *) exit 1 ;;
    esac ;;
  *) exit 1 ;;
esac
SH
  chmod +x "$GH_FAKE/bin/gh"
  export PATH="$GH_FAKE/bin:$PATH"

  REPO="$BATS_TEST_TMPDIR/repo"
  git init -q -b main "$REPO"
  git -C "$REPO" remote add origin https://github.com/o/r.git
  mkdir -p "$REPO/dev/TODO"
  cd "$REPO" || return 1

  spawn_sleeper 300          # stands for the Claude Code process of this session
  OWNER=$SPAWNED_PID
  export CCXP_SESSION_PID=$OWNER
  WATCHER=""
}

teardown() {
  [ -z "${WATCHER:-}" ] || kill "$WATCHER" 2>/dev/null || true
  kill "${OWNER:-}" 2>/dev/null || true
}

_once() { bash "$WATCH" run --once "$@"; }
_fail_run() { # <id> [branch]
  printf '[{"databaseId":%s,"workflowName":"nightly tests","event":"push","headBranch":"%s","createdAt":"2026-01-02T00:00:00Z","url":"https://github.com/o/r/actions/runs/%s"}]' \
    "$1" "${2:-main}" "$1" >"$GH_FAKE/runs.json"
}
_start() { # start the watcher in the background; output in $BATS_TEST_TMPDIR/out
  bash "$WATCH" run "$@" >"$BATS_TEST_TMPDIR/out" 2>"$BATS_TEST_TMPDIR/err" 3>&- &
  WATCHER=$!
}
_until() { local i; for ((i = 0; i < 200; i++)); do "$@" && return 0; sleep 0.1; done; return 1; }
_gone() { ! kill -0 "$WATCHER" 2>/dev/null; }
_checked() { # this watcher holds the lock and has done a pass (last-check is 0 until then, and so is its mode baseline)
  local p last
  IFS=$'\t' read -r p _ _ _ last <"$CCXP_IDLE_DIR/watch-$OWNER.lock" 2>/dev/null && [ "$p" = "$WATCHER" ] && [[ "$last" =~ ^[1-9][0-9]*$ ]]
}

@test "nothing new: a pass prints nothing and the running watcher stays" {
  run _once; [ "$status" -eq 0 ]; [ -z "$output" ]
  _start; _until _checked
  _until bash -c '[ "$(grep -c "^run list" "$GH_FAKE/calls")" -ge 9 ]'   # it goes on checking without a model
  kill -0 "$WATCHER"; [ ! -s "$BATS_TEST_TMPDIR/out" ]
}

@test "a failed run on the default branch ends the watcher with one line; a PR-branch run does not" {
  _fail_run 7 feature; run _once; [ -z "$output" ]
  _start; _until _checked
  _fail_run 8
  _until _gone
  wait "$WATCHER"
  [ "$(cat "$BATS_TEST_TMPDIR/out")" = "ci-failure 8 https://github.com/o/r/actions/runs/8 nightly tests" ]
  [ ! -e "$CCXP_IDLE_DIR/watch-$OWNER.lock" ]
}

@test "a run that timed out or never started wakes too (T20261231-425455)" {
  printf '[{"databaseId":31,"workflowName":"slow","event":"schedule","headBranch":"main","createdAt":"2026-01-02T00:00:00Z","url":"u31"}]' >"$GH_FAKE/timed_out.json"
  printf '[{"databaseId":32,"workflowName":"never","event":"push","headBranch":"main","createdAt":"2026-01-02T01:00:00Z","url":"u32"}]' >"$GH_FAKE/startup_failure.json"
  run _once; [ "$status" -eq 0 ]
  [[ "$output" == *"ci-failure 31 u31 slow"* ]]
  [[ "$output" == *"ci-failure 32 u32 never"* ]]
}

@test "one listing that fails is a failed check, not a quiet one (T20261231-425455)" {
  : >"$GH_FAKE/broken-timed_out"
  run _once; [ -z "$output" ]
  run _once; [[ "$output" == "check-broken ci "*"(twice in a row)" ]]
}

@test "a known run never wakes twice, and wakes again only when it is removed from the list" {
  _fail_run 9
  run _once; [[ "$output" == "ci-failure 9 "* ]]
  run _once; [ -z "$output" ]
  grep -qx 'ci 9' "$CCXP_IDLE_DIR/watch-known"
  sed '/^ci 9$/d' "$CCXP_IDLE_DIR/watch-known" >"$BATS_TEST_TMPDIR/k" && cp "$BATS_TEST_TMPDIR/k" "$CCXP_IDLE_DIR/watch-known"
  run _once; [ "${#lines[@]}" -eq 1 ]
}

@test "a run the persona already handled (an open task names it) is no finding" {
  _fail_run 4242
  echo "run 4242" >"$REPO/dev/TODO/T1.md"
  run _once; [ -z "$output" ]
}

@test "config repos adds repos; each is asked with the GH_CONFIG_DIR of its .envrc" {
  local other="$BATS_TEST_TMPDIR/other"
  git init -q "$other"; git -C "$other" remote add origin https://github.com/o/s.git
  echo "export GH_CONFIG_DIR=$BATS_TEST_TMPDIR/gh-other" >"$other/.envrc"
  mkdir -p "$CCXP_IDLE_DIR"; jq -nc --arg p "$other" '{repos: [$p, "/no/such/dir"]}' >"$CCXP_IDLE_DIR/config.json"
  _once
  [ "$(grep -c '^run list' "$GH_FAKE/calls")" -eq 6 ]   # two repos, three statuses
  grep -q "^run list .*GH_CONFIG_DIR=$BATS_TEST_TMPDIR/gh-other\$" "$GH_FAKE/calls"
}

@test "broken gh: silent once, one line the second time in a row, said again only after it worked" {
  touch "$GH_FAKE/broken"
  run _once; [ -z "$output" ]
  run _once; [[ "$output" == "check-broken ci "*"(twice in a row)" ]]
  run _once; [ -z "$output" ]
  rm "$GH_FAKE/broken"; run _once; [ -z "$output" ]
  touch "$GH_FAKE/broken"
  run _once; [ -z "$output" ]
  run _once; [[ "$output" == "check-broken ci "* ]]
}

@test "a due routine is one line, once, and is never claimed" {
  unset CCXP_RITUALS
  export CCXP_RITUAL_NOW=1767369600   # a Friday noon (UTC)
  run _once
  [ "$status" -eq 0 ]
  [[ "$output" == *"routine-due standup "* ]]
  [ -z "$(grep -v '^routine-due ' <<<"$output")" ]
  [ -z "$(find "$CLAUDE_CONFIG_DIR" -name '*.claim.*')" ]
  run _once; [ -z "$output" ]
}

@test "a changed usage mode ends the watcher with one line" {
  _start; _until _checked
  printf '{"five_hour":{"used_percentage":100,"resets_at":%s}}' "$(($(date +%s) + 3600))" |
    bash "$REPO_ROOT/hud/scripts/hud-rate-cache.sh" write
  _until _gone
  [ "$(cat "$BATS_TEST_TMPDIR/out")" = "usage-mode GREEN -> RED" ]
}

@test "unread bus notes are counted, left unread, and said once" {
  local P="$BATS_TEST_TMPDIR/bus"
  export CCXP_BUS_ROOT="$P/root"
  CLAUDE_CONFIG_DIR="$P/prof-home" bash "$REPO_ROOT/_bus/bus.sh" init --name home >/dev/null
  CLAUDE_CONFIG_DIR="$P/prof-work" bash "$REPO_ROOT/_bus/bus.sh" init --name work >/dev/null
  CLAUDE_CONFIG_DIR="$P/prof-work" bash "$REPO_ROOT/_bus/bus.sh" deliver --register </dev/null
  CLAUDE_CONFIG_DIR="$P/prof-home" bash "$REPO_ROOT/_bus/bus.sh" send --to work "secret words" >/dev/null
  export CLAUDE_CONFIG_DIR="$P/prof-work"
  run _once; [ "$output" = "bus-notes 1" ]
  run _once; [ -z "$output" ]
  [ "$(bash "$REPO_ROOT/_bus/bus.sh" status)" = "bus 1 · home" ]
}

@test "alerts: only with --alerts, only when the alerts check is due, and it writes no alerts state" {
  export CCXP_ALERTS_DIR="$BATS_TEST_TMPDIR/alerts"
  run _once; [ -z "$output" ]
  run _once --alerts; [ "$output" = "alerts-check due" ]
  [ ! -e "$CCXP_ALERTS_DIR/last-check" ]
  CCXP_ALERTS=0 run _once --alerts; [ -z "$output" ]
}

@test "one watcher a session: a second run leaves at once; a dead or orphaned lock is taken over" {
  _start; _until _checked
  run timeout 10 bash "$WATCH" run; [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(cut -f1 "$CCXP_IDLE_DIR/watch-$OWNER.lock")" = "$WATCHER" ]
  run bash "$PLAN" plan; [ "$status" -eq 1 ]; [ -z "$output" ]
  run bash "$WATCH" status; [[ "$output" == "running pid $WATCHER last-check "* ]]
  kill -9 "$WATCHER"; _until _gone
  run bash "$WATCH" status; [ "$output" = stopped ]
  run bash "$PLAN" plan; [ "$output" = "watch bash $(printf '%q' "$WATCH") run" ]
  _start; _until _checked
  [ "$(cut -f1 "$CCXP_IDLE_DIR/watch-$OWNER.lock")" = "$WATCHER" ]
}

@test "another Claude Code process has its own watcher: neither takes the other's over" {
  _start; _until _checked
  spawn_sleeper 300; local new=$SPAWNED_PID
  CCXP_SESSION_PID=$new run bash "$PLAN" plan; [[ "$output" == "watch "* ]]   # none reports to that one yet
  CCXP_SESSION_PID=$new bash "$WATCH" run >"$BATS_TEST_TMPDIR/out2" 2>&1 3>&- &
  local second=$!
  _until test -f "$CCXP_IDLE_DIR/watch-$new.lock"
  sleep 2.5
  kill -0 "$WATCHER"; kill -0 "$second"
  kill "$new"; _until bash -c "! kill -0 $second 2>/dev/null"
  [ ! -s "$BATS_TEST_TMPDIR/out2" ]; [ ! -e "$CCXP_IDLE_DIR/watch-$new.lock" ]; kill -0 "$WATCHER"
}

@test "a finding made after its Claude Code process ended is neither printed nor remembered" {
  _fail_run 6
  cat >"$GH_FAKE/bin/gh.kill" <<'SH'
#!/usr/bin/env bash
[ "$1 $2" != "run list" ] || { kill "$CCXP_SESSION_PID"; while kill -0 "$CCXP_SESSION_PID" 2>/dev/null; do sleep 0.1; done; }
exec "$GH_FAKE/bin/gh.real" "$@"
SH
  mv "$GH_FAKE/bin/gh" "$GH_FAKE/bin/gh.real"; mv "$GH_FAKE/bin/gh.kill" "$GH_FAKE/bin/gh"
  chmod +x "$GH_FAKE/bin/gh"
  _start; _until _gone
  [ ! -s "$BATS_TEST_TMPDIR/out" ]; [ ! -e "$CCXP_IDLE_DIR/watch-known" ]
}

@test "runs over the job cap come with the next pass, also when the reported ones are never recorded" {
  local i rows=""
  for i in 101 102 103; do
    rows+="${rows:+,}{\"databaseId\":$i,\"workflowName\":\"w\",\"event\":\"push\",\"headBranch\":\"main\",\"createdAt\":\"2026-01-0${i: -1}T00:00:00Z\",\"url\":\"u$i\"}"
  done
  echo "[$rows]" >"$GH_FAKE/runs.json"
  CCXP_CI_JOB_CAP=2 run _once; [ "${#lines[@]}" -eq 2 ]
  CCXP_CI_JOB_CAP=2 run _once; [ "$output" = "ci-failure 103 u103 w" ]
  CCXP_CI_JOB_CAP=2 run _once; [ -z "$output" ]
}

@test "a moved state folder ends the watcher" {
  export CCXP_IDLE_SECONDS=300   # one pass, then only the sleep steps: the move cannot fall into a pass
  _start; _until _checked
  mv "$CCXP_IDLE_DIR" "$BATS_TEST_TMPDIR/moved"
  _until _gone
  [ ! -s "$BATS_TEST_TMPDIR/out" ]; [ ! -e "$CCXP_IDLE_DIR" ]
}

@test "a pass makes no state folder: one moved just before it stays gone" {
  run bash -c '. "$1"; SDIR="$CCXP_IDLE_DIR/slot"; MODE=""; iwt-pass 0' _ "$WATCH"
  [ "$status" -eq 0 ]
  [ ! -e "$CCXP_IDLE_DIR" ]
}

@test "switch off and autopilot on: no new watcher, and a running one checks nothing" {
  CCXP_IDLE_WAKE=0 run _once; [ -z "$output" ]; [ ! -e "$GH_FAKE/calls" ]
  CCXP_IDLE_WAKE=0 run bash "$PLAN" plan; [ "$status" -eq 1 ]; [ -z "$output" ]
  mkdir -p "$CCXP_IDLE_DIR"; echo '{"enabled": false}' >"$CCXP_IDLE_DIR/config.json"
  _fail_run 5
  _start; sleep 2.5
  kill -0 "$WATCHER"; [ ! -e "$GH_FAKE/calls" ]
  rm "$CCXP_IDLE_DIR/config.json"
  printf '%s' '{"status":"on","schema":2,"started_at":"2026-10-28T10:00:00Z","end_time":"2099-01-01T00:00:00Z"}' >"$AUTOPILOT_STATE_FILE"
  run bash "$PLAN" plan; [ "$status" -eq 1 ]
  rm "$AUTOPILOT_STATE_FILE"
  _until _gone   # back on: it checks again and finds the run
  grep -q '^ci-failure 5 ' "$BATS_TEST_TMPDIR/out"
}

@test "plan: watch by default with --alerts passed on; one switch gives the old wake back" {
  run bash "$PLAN" plan --alerts; [ "$output" = "watch bash $(printf '%q' "$WATCH") run --alerts" ]
  CCXP_IDLE_WATCH=0 run bash "$PLAN" plan; [ "$output" = "schedule 1800" ]
  rm "$CCXP_IDLE_DIR/next-at"
  echo '{"watch": false}' >"$CCXP_IDLE_DIR/config.json"
  run bash "$PLAN" plan; [ "$output" = "schedule 1800" ]
  run bash "$PLAN" status; [[ "$output" == "enabled minutes=30 next="* ]]
  run bash "$PLAN" plan --bogus; [ "$status" -eq 2 ]
}

@test "read-only: the watcher calls no gh verb but repo view and run list, and no claim or delivery verb" {
  _fail_run 3; _once >/dev/null
  [ -z "$(grep -vE '^(repo view|run list) ' "$GH_FAKE/calls")" ]
  ! grep -nE 'routine-due\.sh" (claim|done|release)|bus\.sh" (deliver|send|read)|ledger\.sh|ci-failures\.sh" record' "$WATCH"
}
