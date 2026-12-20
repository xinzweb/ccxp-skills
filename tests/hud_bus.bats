#!/usr/bin/env bats
# HUD bus cell data (T20261123-244661, T20261207-204874): hud-bus.sh and the `bus` key of hud-data.sh --json. Local files only.

load test_helper

BUSH="$REPO_ROOT/hud/scripts/hud-bus.sh"
BUS="$REPO_ROOT/_bus/bus.sh"

setup() {
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/no-active-repo" # no /repo switch pointer from the real profile
  export HUD_BEHIND_STATE_DIR="$BATS_TEST_TMPDIR/hud-behind" # the behind fetch never touches ~/.claude
  umask 077
  export CCXP_BUS_ROOT="$BATS_TEST_TMPDIR/bus" HOME="$BATS_TEST_TMPDIR/h" CCXP_BUS_SESSION_PID="$$"
  P="$BATS_TEST_TMPDIR/profiles"; mkdir -p "$HOME" "$P/prof-home" "$P/prof-work"; export CCXP_BUS_PROFILE_DIRS="$P/prof-home:$P/prof-work"
  unset CCXP_BUS_NAME
  as home init --name home >/dev/null; as work init --name work >/dev/null
  as home deliver --register </dev/null; as work deliver --register </dev/null
}

as() { local a="$1"; shift; CLAUDE_CONFIG_DIR="$P/prof-$a" bash "$BUS" "$@"; }
cell() { ( export CLAUDE_CONFIG_DIR="$P/prof-work"; source "$BUSH"; hud-bus-json "${1:-$REPO_ROOT}" "${2:-1}" ); }

@test "status --json: nothing while nothing is unread, count and newest sender after" {
  run as work status --json; [ -z "$output" ]
  as home send --to work a >/dev/null; as home send --to work b >/dev/null
  run as work status --json
  [ "$output" = '{"unread":2,"from":"home"}' ]
  as work deliver </dev/null >/dev/null
  run as work status --json; [ -z "$output" ]
}

@test "cell: set up with nothing unread gives the info object with zero unread; off and a missing script give null" {
  run cell
  [ "$(jq -c '[.name, .unread, .sent, .received, .owner, .clash]' <<<"$output")" = '["work",0,0,0,"unknown",false]' ]
  run cell "$REPO_ROOT" 0; [ "$output" = null ]
  run cell "$BATS_TEST_TMPDIR/old-plugin"; [ "$output" = null ]
}

@test "cell: unread notes, sent and received counts, the other agents" {
  as home send --to work hi >/dev/null; as work send --to home yo >/dev/null
  run cell
  [ "$(jq -c '[.unread, .from, .sent, .received]' <<<"$output")" = '[1,"home",1,1]' ]
  [ "$(jq -c '.others | map(.name)' <<<"$output")" = '["home"]' ]
  as work deliver </dev/null >/dev/null
  run cell
  [ "$(jq -c '[.unread, .from, .received]' <<<"$output")" = '[0,"",1]' ]
}

@test "cell: delivered, queued and queued_late come from info, hostile values become whole counts" {
  as home send --to work a >/dev/null; as home send --to work b >/dev/null
  as work deliver </dev/null >/dev/null
  as home send --to work c >/dev/null
  run bash -c "export CLAUDE_CONFIG_DIR='$P/prof-home'; source '$BUSH'; hud-bus-json '$REPO_ROOT' 1"
  [ "$(jq -c '[.sent, .delivered, .queued, .queued_late]' <<<"$output")" = '[3,2,1,0]' ]
  # a forged info answer: negative, fractional and text values are cleaned
  fake="$BATS_TEST_TMPDIR/fake"; mkdir -p "$fake/_bus"
  printf '%s\n' '#!/usr/bin/env bash' 'echo '"'"'{"name":"work","delivered":-3,"queued":2.9,"queued_late":"x","sent":1}'"'" > "$fake/_bus/bus.sh"
  run bash -c "export CLAUDE_CONFIG_DIR='$P/prof-work'; source '$BUSH'; hud-bus-json '$fake' 1"
  [ "$(jq -c '[.delivered, .queued, .queued_late]' <<<"$output")" = '[0,2,0]' ]
}

@test "cell: the session id decides owner; a different profile holding the name is a clash" {
  CCXP_BUS_SESSION=s1 as work deliver --register </dev/null
  run bash -c "export CLAUDE_CONFIG_DIR='$P/prof-work'; source '$BUSH'; hud-bus-json '$REPO_ROOT' 1 s1"
  [ "$(jq -r .owner <<<"$output")" = me ]
  mkdir -p "$BATS_TEST_TMPDIR/p2/prof-work"
  CCXP_BUS_PROFILE_DIRS="" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/p2/prof-work" bash "$BUS" init --name work >/dev/null # a deliberate second profile with the same name
  run bash -c "export CLAUDE_CONFIG_DIR='$BATS_TEST_TMPDIR/p2/prof-work'; source '$BUSH'; hud-bus-json '$REPO_ROOT' 1 s9"
  [ "$(jq -c '[.owner, .clash]' <<<"$output")" = '["other",true]' ]
}

@test "cell: the info part is cached per session id, unread stays live" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  run cell; [ "$(jq .sent <<<"$output")" = 0 ]
  as work send --to home x >/dev/null
  run cell; [ "$(jq .sent <<<"$output")" = 0 ]          # within the 15 s ttl: the cached counts
  as home send --to work hi >/dev/null
  run cell; [ "$(jq .unread <<<"$output")" = 1 ]        # unread is never cached
  CCXP_HUD_BUS_TTL=0 run cell; [ "$(jq .sent <<<"$output")" = 1 ]
}

@test "cell: a profile without bus config gets null and nothing is created" {
  mkdir -p "$P/prof-plain"
  run bash -c "export CLAUDE_CONFIG_DIR='$P/prof-plain'; source '$BUSH'; hud-bus-json '$REPO_ROOT' 1"
  [ "$output" = null ]
}

@test "cell: the helper never writes the cursor or takes a lock" {
  as home send --to work hi >/dev/null
  cell >/dev/null
  before="$(find "$CCXP_BUS_ROOT" -type f | sort | xargs ls -l | awk '{print $5, $9}')"
  cell >/dev/null
  [ "$(find "$CCXP_BUS_ROOT" -type f | sort | xargs ls -l | awk '{print $5, $9}')" = "$before" ]
  [ -z "$(find "$CCXP_BUS_ROOT/lock" -type f)" ]
}

@test "cell: the note text never reaches the helper output" {
  as home send --to work "SENTINEL-NOTE-BODY" >/dev/null
  run cell
  [[ "$output" != *SENTINEL* ]]
}

@test "hud-data.sh --json carries bus; show_bus false turns it to null" {
  as home send --to work hi >/dev/null
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR\",\"session_id\":\"s1\"}' | CLAUDE_CONFIG_DIR='$P/prof-work' bash '$REPO_ROOT/hud/scripts/hud-data.sh'"
  [ "$(jq -c '.bus | [.name, .unread, .from]' <<<"$output")" = '["work",1,"home"]' ]
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR\",\"show_bus\":false}' | CLAUDE_CONFIG_DIR='$P/prof-work' bash '$REPO_ROOT/hud/scripts/hud-data.sh'"
  [ "$(jq -c .bus <<<"$output")" = null ]
}

@test "hostile info output never reaches the cell: bad names, counts, owner and label are replaced or dropped" {
  fake="$BATS_TEST_TMPDIR/plug"; mkdir -p "$fake/_bus"
  cat > "$fake/_bus/bus.sh" <<'FAKE'
#!/bin/sh
case "$1" in
  status) printf '%s' '{"unread":3,"from":"Home\u001b[31m x"}' ;;
  info) printf '%s' '{"setup":true,"name":"work","label":"x\u001b[31m","owner":"root","clash":"yes","sent":-4,"received":99999999999,"window_days":"x","others":[{"name":"Bad Name","seen":"x"},{"name":"home","seen":"nope"}]}' ;;
esac
FAKE
  run cell "$fake"
  [ "$(jq -c '[.label, .owner, .clash, .unread, .from, .sent, .received, .window_days]' <<<"$output")" = '["work","unknown",null,3,"",0,999999,14]' ]
  [ "$(jq -c .others <<<"$output")" = '[{"name":"home","seen":""}]' ]
  printf '#!/bin/sh\nprintf %%s '"'"'{"unread":3,"from":"home"}'"'"'\n' > "$fake/_bus/bus.sh"   # an old copy: no info, no name
  run cell "$fake"
  [ "$output" = null ]
}

@test "cell: others carry a boolean alive through, anything else is dropped (T20261220-343956)" {
  fake="$BATS_TEST_TMPDIR/plug3"; mkdir -p "$fake/_bus"
  cat > "$fake/_bus/bus.sh" <<'FAKE'
#!/bin/sh
case "$1" in
  status) printf '%s' '{"unread":0,"from":""}' ;;
  info) printf '%s' '{"setup":true,"name":"work","others":[{"name":"home","seen":"2026-12-07T09:00:00Z","alive":true},{"name":"ops","seen":"","alive":"yes"}]}' ;;
esac
FAKE
  run cell "$fake"
  [ "$(jq -c .others <<<"$output")" = '[{"name":"home","seen":"2026-12-07T09:00:00Z","alive":true},{"name":"ops","seen":""}]' ]
}

@test "hostile info output: a name, label or time with a trailing newline is rejected" {
  fake="$BATS_TEST_TMPDIR/plug2"; mkdir -p "$fake/_bus"
  cat > "$fake/_bus/bus.sh" <<'FAKE'
#!/bin/sh
case "$1" in
  status) printf '%s' '{"unread":1,"from":"home\n"}' ;;
  info) printf '%s' '{"name":"work","label":"x\n","profile":"p\n","owner":"me","others":[{"name":"home\n","seen":"2026-12-07T09:00:00Z\n"},{"name":"home","seen":"2026-12-07T09:00:00Z\n"}]}' ;;
esac
FAKE
  run cell "$fake"
  [ "$(jq -c '[.label, .profile, .from]' <<<"$output")" = '["work","",""]' ]
  [ "$(jq -c .others <<<"$output")" = '[{"name":"home","seen":""}]' ]
  printf '#!/bin/sh\ncase "$1" in info) printf %%s %s ;; esac\n' "'{\"name\":\"work\\n\"}'" > "$fake/_bus/bus.sh"
  run cell "$fake"
  [ "$output" = null ]
}

@test "cell: the cache is keyed by session id, and a future-dated or corrupt cache header is a miss" {
  export CCXP_HUD_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  run bash -c "export CLAUDE_CONFIG_DIR='$P/prof-work'; source '$BUSH'; hud-bus-json '$REPO_ROOT' 1 s1"
  [ "$(jq -r .owner <<<"$output")" = live ]      # the registered session is pid:N, not s1
  CCXP_BUS_SESSION=s2 as work deliver --register </dev/null
  run bash -c "export CLAUDE_CONFIG_DIR='$P/prof-work'; source '$BUSH'; hud-bus-json '$REPO_ROOT' 1 s2"
  [ "$(jq -r .owner <<<"$output")" = me ]        # a new session id does not read s1's cache
  for f in "$CCXP_HUD_CACHE_DIR"/bus-info-*; do printf '9999999999\n{"name":"stale"}\n' > "$f"; done
  run cell; [ "$(jq -r .name <<<"$output")" = work ]
  for f in "$CCXP_HUD_CACHE_DIR"/bus-info-*; do printf 'junk\n{"name":"stale"}\n' > "$f"; done
  run cell; [ "$(jq -r .name <<<"$output")" = work ]
}

@test "cell: address and live session count when several sessions of the profile are registered" {
  spawn_sleeper 300
  pa=$SPAWNED_PID
  spawn_sleeper 300
  pb=$SPAWNED_PID
  mkdir -p "$BATS_TEST_TMPDIR/repo-a" "$BATS_TEST_TMPDIR/repo-b"
  for x in "a $pa" "b $pb"; do
    set -- $x
    printf '{"session_id":"s-%s","cwd":"%s/repo-%s","hook_event_name":"UserPromptSubmit"}' "$1" "$BATS_TEST_TMPDIR" "$1" \
      | CCXP_BUS_SESSION_PID="$2" CLAUDE_CONFIG_DIR="$P/prof-home" bash "$BUS" deliver --register
  done
  run env CCXP_BUS_SESSION_PID="$pb" CLAUDE_CONFIG_DIR="$P/prof-home" bash -c ". '$REPO_ROOT/hud/scripts/hud-bus.sh'; CCXP_HUD_BUS_TTL=0 hud-bus-json '$REPO_ROOT' 1 s-b"
  kill "$pa" "$pb"
  [ "$(jq -c '[.address, .sessions]' <<<"$output")" = '["home/repo-b",2]' ]
}
