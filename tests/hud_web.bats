#!/usr/bin/env bats
# Tests for the HUD web dashboard (T20261219-717122, one server per profile since T20261219-320805): hud/web/server.py
# (routes, field allowlist, Host guard, 127.0.0.1-only bind, one column per live session, profile-wide liveness shutdown) and
# hud/scripts/hud-web.sh (on, off, status, open).
# Every test uses a free test port, a temp state dir and a fake helper; nothing touches the real profile.

load test_helper

SERVER="$REPO_ROOT/hud/web/server.py"
WEB="$REPO_ROOT/hud/scripts/hud-web.sh"

setup() {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/sessions"
  export HUD_WEB_STATE_DIR="$BATS_TEST_TMPDIR/state"
  mkdir -p "$CCXP_SESSIONS_DIR" "$CLAUDE_CONFIG_DIR"
  PORT="$(free_port)"
  # A fake hud-data.sh: counts its runs and prints a JSON object with allowed and forbidden fields.
  TOKEN="gh""p_""abcdefghijklmnopqrstuvwxyz0123456789"  # built at run time: the repo secret scan must see no token
  FAKE="$BATS_TEST_TMPDIR/fake-helper.sh"
  COUNT="$BATS_TEST_TMPDIR/helper-runs"
  cat > "$FAKE" <<EOF
#!/usr/bin/env bash
cat >/dev/null
echo run >> "$COUNT"
cat <<'JSON'
{"repo":"widgets","repo_slug":"acme/widgets","branch":"main","dirty":2,"task_id":"T20261219-000001","task_title":"Do the thing",
 "claimed_by":"cc1-secretmachine:secrethash","cwd":"/home/x/work","repo_root":"/home/x/work",
 "secret_token":"$TOKEN","env":{"HOME":"/home/x","API_KEY":"zzz"},
 "queue":{"total":10,"ready":4,"blocked":3,"epic":0,"claimed":1,"apclaimed":0,"needs":2,"note":"<b>x</b>"},
 "ledger":{"running":[{"job":"1","title":"Job one $TOKEN"}],"parked":[{"id":"T1"}],"next_job":"Next one","lifetime_jobs":4,"updated_at":"2026-12-19T10:00:00Z","md":"/profile/ccxp-sessions/x/ledger.md","file_body":"SHOULD NOT APPEAR"},
 "ci":{"state":"passing","at":"2026-12-19T09:00:00Z","repo":"acme/widgets"},
 "autopilot":{"status":"on","elapsed_hr":2,"requested_hr":6,"stuck":0,"merged":2,"stats":{"merged_24h":8,"cycles_24h":26,"avg_merged_24h":5.2,"trend":"up"},"token":"nope"},
 "ap_config":{"max_dop":3,"reserved_slots":2,"source":"default","file":true},
 "usage_mode":{"mode":"GREEN","windows":[{"label":"DAY","known":true,"used":30,"rate_pct_h":1.5,"cell":"x","fill":"y","colour":"z"},{"label":"DAY","known":false,"unlimited":true}]},
"local":{"up":true,"model":"stub:1b","running":[{"job":9,"title":"find it","minutes":1,"answer":"SHOULD NOT APPEAR"}],"done_today":2,"causes_today":{"class":3},"result":"SHOULD NOT APPEAR"},
 "rate_rounds":{"five_hour":[{"r":1,"s":[]}]},
 "bus":{"name":"home","unread":1}}
JSON
EOF
  chmod +x "$FAKE"
  SESSIONS_PIDS=()
}

teardown() {
  if [[ -f "$HUD_WEB_STATE_DIR/pid" ]]; then
    pid="$(cat "$HUD_WEB_STATE_DIR/pid" 2>/dev/null)"
    [[ "$pid" =~ ^[0-9]+$ ]] && kill "$pid" 2>/dev/null
  fi
  local f
  for f in "$BATS_TEST_TMPDIR"/profile*/state/ccxp-hud-web/pid; do
    [[ -f "$f" ]] && { pid="$(cat "$f" 2>/dev/null)"; [[ "$pid" =~ ^[0-9]+$ ]] && kill "$pid" 2>/dev/null; }
  done
  [[ -n "${SPAWNED_PID:-}" ]] && kill "$SPAWNED_PID" 2>/dev/null
  [[ -n "${SLEEPER2:-}" ]] && kill "$SLEEPER2" 2>/dev/null
  [[ -n "${LISTENER_PID:-}" ]] && kill "$LISTENER_PID" 2>/dev/null
  true
}

free_port() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'; }

# write_ctx [session-id]: the context file the mod hands over at `on` (contexts/<id>.json), and first_session
write_ctx() {
  mkdir -p "$HUD_WEB_STATE_DIR/contexts"
  printf '{"cwd":"%s","session_id":"%s"}\n' "$BATS_TEST_TMPDIR" "${1:-}" > "$HUD_WEB_STATE_DIR/contexts/${1:-none}.json"
  chmod 600 "$HUD_WEB_STATE_DIR/contexts/${1:-none}.json"
  [[ -n "${2:-}" ]] || printf '%s\n' "${1:-}" > "$HUD_WEB_STATE_DIR/first_session"
}

# start_server [extra args]: run server.py directly in the background and wait for /healthz
start_server() {
  ( exec nohup python3 "$SERVER" --port "$PORT" --state-dir "$HUD_WEB_STATE_DIR" --helper "$FAKE" "$@" 3>&- >"$BATS_TEST_TMPDIR/server.log" 2>&1 </dev/null ) &
  local i
  for i in $(seq 1 100); do
    curl -s -o /dev/null "http://127.0.0.1:$PORT/healthz" && return 0
    sleep 0.1
  done
  cat "$BATS_TEST_TMPDIR/server.log" >&2
  return 1
}

get() { curl -s -i --max-time 5 "http://127.0.0.1:$PORT$1" "${@:2}"; }

wait_gone() { # wait_gone <pid> <seconds>
  local i
  for i in $(seq 1 $(( $2 * 10 ))); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done
  return 1
}

# session_record <id> <pid>: a registry record for the session session.sh reads (live = pid alive)
session_record() {
  jq -n --arg s "$1" --argjson p "$2" '{schema:1,session:$s,label:$s,anchor:$s,pid:$p,pid_start:"",started_at:"2026-12-19T00:00:00Z",last_seen:"2026-12-19T00:00:00Z",repo:"x",cwd:"/tmp"}' > "$CCXP_SESSIONS_DIR/$1.json"
}

# ---- routes and the field allowlist ---------------------------------------------------------------------------------

@test "api/hud returns only allowlisted fields, with no tokens, env or file bodies" {
  write_ctx ""
  start_server
  run get /api/hud
  [ "$status" -eq 0 ]
  [[ "$output" == *"200 OK"* ]]
  body="${output#*$'\r\n\r\n'}"
  echo "$body" | jq -e '.sessions[0].data | .repo == "widgets" and .queue.total == 10 and .ledger.next_job == "Next one" and .ledger.md == "/profile/ccxp-sessions/x/ledger.md"'
  echo "$body" | jq -e '.sessions[0].data | .autopilot.stats.merged_24h == 8 and .ap_config.max_dop == 3 and .usage_mode.windows[0].label == "DAY" and .usage_mode.windows[1].unlimited == true'
  echo "$body" | jq -e '.sessions[0].data.local | .model == "stub:1b" and .running == [{job: 9, title: "find it", minutes: 1}] and .done_today == 2'
  for bad in claimed_by secret_token env file_body repo_root rate_rounds causes_today "SHOULD NOT APPEAR" API_KEY secrethash '"token"'; do
    [[ "$body" != *"$bad"* ]] || { echo "leaked: $bad"; false; }
  done
}

@test "token-like strings are masked" {
  write_ctx ""
  start_server
  body="$(curl -s "http://127.0.0.1:$PORT/api/hud")"
  [[ "$body" != *"$TOKEN"* ]]
  [[ "$body" == *"Job one"* ]]
  [[ "$body" == *"***"* ]]
}

@test "page, script and healthz are served; anything else is 404; no CORS headers; security headers set" {
  write_ctx ""
  start_server
  run get /
  [[ "$output" == *"200 OK"* && "$output" == *"text/html"* ]]
  [[ "$output" == *"Content-Security-Policy"* && "$output" == *"nosniff"* ]]
  [[ "$output" != *"Access-Control"* ]]
  run get /page.js
  [[ "$output" == *"200 OK"* && "$output" == *"javascript"* ]]
  run get /healthz
  [[ "$output" == *"200 OK"* ]]
  run get /etc/passwd
  [[ "$output" == *"404"* ]]
  run get /../../etc/passwd --path-as-is
  [[ "$output" == *"404"* ]]
  run get /api/hud
  [[ "$output" != *"Access-Control"* ]]
}

@test "only GET is served" {
  write_ctx ""
  start_server
  for m in POST PUT DELETE PATCH OPTIONS; do
    run curl -s -i -X "$m" "http://127.0.0.1:$PORT/api/hud"
    [[ "$output" == *"405"* ]] || { echo "$m: $output"; false; }
  done
}

@test "a Host header that is not 127.0.0.1:<port> or localhost:<port> is rejected" {
  write_ctx ""
  start_server
  run curl -s -i -H "Host: evil.example.com" "http://127.0.0.1:$PORT/api/hud"
  [[ "$output" == *"403"* ]]
  run curl -s -i -H "Host: 127.0.0.1:$((PORT + 1))" "http://127.0.0.1:$PORT/api/hud"
  [[ "$output" == *"403"* ]]
  run curl -s -i -H "Host: 127.0.0.1" "http://127.0.0.1:$PORT/api/hud"
  [[ "$output" == *"403"* ]]
  run curl -s -i -H "Host: localhost.evil.com:$PORT" "http://127.0.0.1:$PORT/api/hud"
  [[ "$output" == *"403"* ]]
  run curl -s -i -0 -H "Host:" "http://127.0.0.1:$PORT/api/hud"
  [[ "$output" == *"403"* ]]
  run curl -s -i -H "Host: localhost:$PORT" "http://127.0.0.1:$PORT/api/hud"
  [[ "$output" == *"200 OK"* ]]
  run curl -s -i -H "Host: 127.0.0.1:$PORT" "http://127.0.0.1:$PORT/api/hud"
  [[ "$output" == *"200 OK"* ]]
}

@test "the server listens on 127.0.0.1 only and nothing widens it" {
  command -v lsof >/dev/null || skip "lsof not installed"
  write_ctx ""
  HUD_WEB_HOST=0.0.0.0 HOST=0.0.0.0 BIND=0.0.0.0 start_server
  run lsof -nP -iTCP:"$PORT" -sTCP:LISTEN
  [[ "$output" == *"127.0.0.1:$PORT"* ]]
  [[ "$output" != *"*:$PORT"* && "$output" != *"0.0.0.0"* ]]
  run python3 "$SERVER" --host 0.0.0.0 --port "$(free_port)" --state-dir "$BATS_TEST_TMPDIR/other"
  [ "$status" -ne 0 ]
  run python3 "$SERVER" --bind 0.0.0.0 --port "$(free_port)" --state-dir "$BATS_TEST_TMPDIR/other"
  [ "$status" -ne 0 ]
  run grep -nE '0\.0\.0\.0|environ' "$SERVER"
  [[ "$output" != *"0.0.0.0"* ]]
}

@test "the helper answer is cached, so two requests run it once" {
  write_ctx ""
  start_server --cache-ttl 30
  curl -s "http://127.0.0.1:$PORT/api/hud" >/dev/null
  curl -s "http://127.0.0.1:$PORT/api/hud" >/dev/null
  [ "$(wc -l < "$COUNT" | tr -d ' ')" -eq 1 ]
}

@test "a failing helper still answers, marked stale" {
  write_ctx ""
  printf '#!/usr/bin/env bash\nexit 1\n' > "$FAKE"
  start_server
  run get /api/hud
  [[ "$output" == *"200 OK"* ]]
  echo "${output#*$'\r\n\r\n'}" | jq -e '.stale == true and .sessions[0].stale == true'
}

# ---- sessions on the page and profile-wide liveness -------------------------------------------------------------------

# two_sessions: registry with two live sessions (sleepers); s-one is the first (ran `on` first), s-two joined later
two_sessions() {
  spawn_sleeper 300
  session_record s-one "$SPAWNED_PID"
  ( exec sleep 300 3>&- >/dev/null 2>&1 ) & SLEEPER2=$!
  session_record s-two "$SLEEPER2"
  write_ctx s-one
  write_ctx s-two keep-first
}

@test "two live sessions of the profile are shown, the first one first, each from its own helper run" {
  two_sessions
  start_server --cache-ttl 30
  run get /api/hud
  body="${output#*$'\r\n\r\n'}"
  echo "$body" | jq -e '(.sessions | length) == 2 and .sessions[0].id == "s-one" and .sessions[0].first == true and .sessions[1].id == "s-two" and .sessions[1].first == false and .registry == "ok"'
  echo "$body" | jq -e '[.sessions[].data.repo] == ["widgets","widgets"]'
  [ "$(wc -l < "$COUNT" | tr -d ' ')" -eq 2 ]
  get /api/hud >/dev/null
  [ "$(wc -l < "$COUNT" | tr -d ' ')" -eq 2 ]   # cached: more requests, no more runs
}

@test "the session that ran on first comes first even when it started later" {
  two_sessions
  printf 's-two\n' > "$HUD_WEB_STATE_DIR/first_session"
  start_server
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '.sessions[0].id == "s-two" and .sessions[0].first == true'
}

@test "a session with no context file of its own is shown from its registry cwd" {
  spawn_sleeper 300
  session_record s-solo "$SPAWNED_PID"
  write_ctx s-solo
  ( exec sleep 300 3>&- >/dev/null 2>&1 ) & SLEEPER2=$!
  session_record s-late "$SLEEPER2"   # never ran `on`: no contexts/s-late.json
  cat > "$FAKE" <<'EOS'
#!/usr/bin/env bash
cwd="$(jq -r .cwd)"
printf '{"repo":"at-%s"}' "$(basename "$cwd")"
EOS
  start_server
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '(.sessions | length) == 2 and .sessions[1].id == "s-late" and .sessions[1].data.repo == "at-tmp"'
}

@test "a nested claude (child_of set) is not a column of its own" {
  two_sessions
  jq '. + {child_of:"s-one"}' "$CCXP_SESSIONS_DIR/s-two.json" > "$BATS_TEST_TMPDIR/c.json" && mv "$BATS_TEST_TMPDIR/c.json" "$CCXP_SESSIONS_DIR/s-two.json"
  start_server
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '[.sessions[].id] == ["s-one"]'
}

@test "new sessions appear and dead ones disappear without a reload or restart" {
  spawn_sleeper 300
  session_record s-one "$SPAWNED_PID"
  write_ctx s-one
  start_server --cache-ttl 0.3
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '(.sessions | length) == 1'
  ( exec sleep 300 3>&- >/dev/null 2>&1 ) & SLEEPER2=$!
  session_record s-two "$SLEEPER2"
  sleep 0.6
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '(.sessions | length) == 2'
  kill "$SLEEPER2"; wait_gone "$SLEEPER2" 3
  sleep 0.6
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '(.sessions | length) == 1 and .sessions[0].id == "s-one"'
}

@test "a live session keeps the server running" {
  spawn_sleeper 300
  session_record sess-live "$SPAWNED_PID"
  write_ctx sess-live
  start_server --check-interval 1
  sleep 4
  run get /healthz
  [[ "$output" == *"200 OK"* ]]
  [ -f "$HUD_WEB_STATE_DIR/pid" ]
}

@test "the first session ending does not stop the server while another session of the profile is live" {
  two_sessions
  start_server --check-interval 1
  spid="$(cat "$HUD_WEB_STATE_DIR/pid")"
  kill "$SPAWNED_PID"; wait_gone "$SPAWNED_PID" 3
  sleep 5
  kill -0 "$spid"
  run get /healthz
  [[ "$output" == *"200 OK"* ]]
  [ -f "$HUD_WEB_STATE_DIR/pid" ]
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '(.sessions | length) == 1 and .sessions[0].id == "s-two"'
}

@test "the last session ending makes the server exit and clean all its state files" {
  two_sessions
  start_server --check-interval 1
  spid="$(cat "$HUD_WEB_STATE_DIR/pid")"
  [ -f "$HUD_WEB_STATE_DIR/port" ]
  kill "$SPAWNED_PID"; kill "$SLEEPER2"; wait_gone "$SPAWNED_PID" 3; wait_gone "$SLEEPER2" 3
  wait_gone "$spid" 12
  for f in pid port started first_session contexts; do [ ! -e "$HUD_WEB_STATE_DIR/$f" ]; done
}

@test "a registry with only dead sessions counts as nobody live once the server is armed by a first session" {
  session_record sess-dead 999999
  write_ctx sess-dead
  start_server --check-interval 1
  spid="$(cat "$HUD_WEB_STATE_DIR/pid")"
  wait_gone "$spid" 12
  [ ! -e "$HUD_WEB_STATE_DIR/pid" ]
}

@test "an empty or unreadable registry is unknown and never stops the server" {
  write_ctx sess-nowhere
  start_server --check-interval 1
  sleep 4
  run get /healthz
  [[ "$output" == *"200 OK"* ]]
  run get /api/hud
  echo "${output#*$'\r\n\r\n'}" | jq -e '.registry == "unknown" and (.sessions | length) == 1'
}

@test "a server that never knew a session and has seen none live is not stopped by dead records" {
  session_record sess-dead 999999
  write_ctx ""
  start_server --check-interval 1
  sleep 4
  run get /healthz
  [[ "$output" == *"200 OK"* ]]
}

# ---- lifecycle: on, off, status, open -------------------------------------------------------------------------------

on() { # on [args]: pipes a context with the given session id in $CTX_SESSION
  run bash -c 'printf "{\"cwd\":\"%s\",\"session_id\":\"%s\"}" "$1" "$2" | bash "$3" on "${@:4}"' _ "$BATS_TEST_TMPDIR" "${CTX_SESSION:-}" "$WEB" --port "$PORT" "$@"
}

@test "on starts the server detached, prints the URL and pid, writes mode-600 state files" {
  spawn_sleeper 300
  session_record s1 "$SPAWNED_PID"
  CTX_SESSION=s1 on
  [ "$status" -eq 0 ]
  [[ "$output" == *"http://127.0.0.1:$PORT/"* ]]
  [[ "$output" == *"pid "* ]]
  pid="$(cat "$HUD_WEB_STATE_DIR/pid")"
  kill -0 "$pid"
  [ "$(cat "$HUD_WEB_STATE_DIR/port")" = "$PORT" ]
  for f in pid port first_session contexts/s1.json; do
    [ "$(stat -c %a "$HUD_WEB_STATE_DIR/$f" 2>/dev/null || stat -f %Lp "$HUD_WEB_STATE_DIR/$f")" = 600 ]
  done
  [ "$(cat "$HUD_WEB_STATE_DIR/first_session")" = s1 ]
  jq -e '.session_id == "s1"' "$HUD_WEB_STATE_DIR/contexts/s1.json"
  run curl -s "http://127.0.0.1:$PORT/healthz"
  [ "$status" -eq 0 ]
}

@test "on is idempotent: a second call says already running with the same pid" {
  spawn_sleeper 300
  session_record s1 "$SPAWNED_PID"
  CTX_SESSION=s1 on
  pid1="$(cat "$HUD_WEB_STATE_DIR/pid")"
  CTX_SESSION=s1 on
  [ "$status" -eq 0 ]
  [[ "$output" == *"already running"* ]]
  [[ "$output" == *"http://127.0.0.1:$PORT/"* ]]
  [ "$(cat "$HUD_WEB_STATE_DIR/pid")" = "$pid1" ]
}

@test "on from another session of the profile is idempotent: same server, URL printed, that session added, first stays first" {
  CTX_SESSION=first on
  pid1="$(cat "$HUD_WEB_STATE_DIR/pid")"
  CTX_SESSION=second on
  [ "$status" -eq 0 ]
  [[ "$output" == *"already running"* && "$output" == *"http://127.0.0.1:$PORT/"* ]]
  [ "$(cat "$HUD_WEB_STATE_DIR/pid")" = "$pid1" ]
  jq -e '.session_id == "second"' "$HUD_WEB_STATE_DIR/contexts/second.json"
  [ "$(cat "$HUD_WEB_STATE_DIR/first_session")" = first ]
}

@test "on without a session id still works and writes a context of its own" {
  CTX_SESSION="" on
  [ "$status" -eq 0 ]
  [[ "$output" == *"stops by itself when none is left"* && "$output" == *"/hud web off"* ]]
  kill -0 "$(cat "$HUD_WEB_STATE_DIR/pid")"
  [ -f "$HUD_WEB_STATE_DIR/contexts/none.json" ]
}

@test "a session id that is not a safe file name is not used as a path" {
  CTX_SESSION='../evil' on
  [ "$status" -eq 0 ]
  [ ! -e "$HUD_WEB_STATE_DIR/evil.json" ]
  [ -f "$HUD_WEB_STATE_DIR/contexts/none.json" ]
}

@test "without --port a taken default port moves on to the next one; with --port it fails" {
  PORT2=$((PORT + 1))
  python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",'"$PORT2"')); s.close()' || skip "next port busy"
  python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1",'"$PORT"')); s.listen(1); time.sleep(300)' &
  LISTENER_PID=$!
  sleep 0.5
  run bash -c 'printf "{\"session_id\":\"s\"}" | HUD_WEB_PORT_BASE="$1" bash "$2" on' _ "$PORT" "$WEB"
  [ "$status" -eq 0 ]
  [[ "$output" == *"http://127.0.0.1:$PORT2/"* ]]
  [ "$(cat "$HUD_WEB_STATE_DIR/port")" = "$PORT2" ]
}

@test "two profiles keep separate servers, ports and pages" {
  unset HUD_WEB_STATE_DIR
  PORT2=$((PORT + 1))
  python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",'"$PORT2"')); s.close()' || skip "next port busy"
  local n
  for n in a b; do
    mkdir -p "$BATS_TEST_TMPDIR/profile-$n" "$BATS_TEST_TMPDIR/sessions-$n"
    spawn_sleeper 300
    CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/sessions-$n" session_record "s-$n" "$SPAWNED_PID"
    run env CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile-$n" CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/sessions-$n" HUD_WEB_PORT_BASE="$PORT" \
      bash -c 'printf "{\"session_id\":\"%s\"}" "$1" | bash "$2" on' _ "s-$n" "$WEB"
    [ "$status" -eq 0 ]
  done
  [ "$(cat "$BATS_TEST_TMPDIR/profile-a/state/ccxp-hud-web/port")" = "$PORT" ]
  [ "$(cat "$BATS_TEST_TMPDIR/profile-b/state/ccxp-hud-web/port")" = "$PORT2" ]
  [ "$(cat "$BATS_TEST_TMPDIR/profile-a/state/ccxp-hud-web/pid")" != "$(cat "$BATS_TEST_TMPDIR/profile-b/state/ccxp-hud-web/pid")" ]
  run curl -s "http://127.0.0.1:$PORT/api/hud"
  echo "$output" | jq -e '[.sessions[].id] == ["s-a"]'
  run curl -s "http://127.0.0.1:$PORT2/api/hud"
  echo "$output" | jq -e '[.sessions[].id] == ["s-b"]'
}

@test "status reports running with URL, pid and uptime, then stopped after off" {
  CTX_SESSION=s on
  run bash "$WEB" status
  [ "$status" -eq 0 ]
  [[ "$output" == *"running"* && "$output" == *"http://127.0.0.1:$PORT/"* && "$output" == *"pid $(cat "$HUD_WEB_STATE_DIR/pid")"* && "$output" == *"up "* ]]
  pid="$(cat "$HUD_WEB_STATE_DIR/pid")"
  run bash "$WEB" off
  [ "$status" -eq 0 ]
  [[ "$output" == *"stopped"* ]]
  wait_gone "$pid" 5
  [ ! -e "$HUD_WEB_STATE_DIR/pid" ]
  [ ! -e "$HUD_WEB_STATE_DIR/port" ]
  run bash "$WEB" status
  [[ "$output" == *"stopped"* ]]
}

@test "off with nothing running is a clean no-op" {
  run bash "$WEB" off
  [ "$status" -eq 0 ]
  [[ "$output" == *"not running"* ]]
}

@test "a stale pid file (dead process) is cleaned, never signalled" {
  mkdir -p "$HUD_WEB_STATE_DIR"
  echo 999999 > "$HUD_WEB_STATE_DIR/pid"; echo "$PORT" > "$HUD_WEB_STATE_DIR/port"
  run bash "$WEB" status
  [[ "$output" == *"stopped"* ]]
  run bash "$WEB" off
  [ "$status" -eq 0 ]
  [ ! -e "$HUD_WEB_STATE_DIR/pid" ]
}

@test "off never signals a live process whose command line is not this server" {
  spawn_sleeper 300
  mkdir -p "$HUD_WEB_STATE_DIR"
  echo "$SPAWNED_PID" > "$HUD_WEB_STATE_DIR/pid"; echo "$PORT" > "$HUD_WEB_STATE_DIR/port"
  run bash "$WEB" off
  [ "$status" -eq 0 ]
  [[ "$output" == *"not this server"* ]]
  kill -0 "$SPAWNED_PID"
  [ ! -e "$HUD_WEB_STATE_DIR/pid" ]
}

@test "on --port reports a port that is taken and points at --port" {
  python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1",'"$PORT"')); s.listen(1); time.sleep(300)' &
  LISTENER_PID=$!
  sleep 0.5
  CTX_SESSION=s on
  [ "$status" -ne 0 ]
  [[ "$output" == *"$PORT"* && "$output" == *"--port"* ]]
  [ ! -e "$HUD_WEB_STATE_DIR/pid" ]
  [ ! -e "$HUD_WEB_STATE_DIR/contexts" ]
}

@test "on rejects a bad --port" {
  run bash -c 'echo "{}" | bash "$1" on --port abc' _ "$WEB"
  [ "$status" -ne 0 ]
  run bash -c 'echo "{}" | bash "$1" on --port 80' _ "$WEB"
  [ "$status" -ne 0 ]
  run bash -c 'echo "{}" | bash "$1" on --host 0.0.0.0' _ "$WEB"
  [ "$status" -ne 0 ]
}

@test "open prints the URL and runs the opener; when stopped it says so" {
  run env HUD_WEB_OPEN_CMD="$BATS_TEST_TMPDIR/opener" bash "$WEB" open
  [[ "$output" == *"not running"* && "$output" == *"/hud web on"* ]]
  printf '#!/usr/bin/env bash\necho "$1" > "%s/opened"\n' "$BATS_TEST_TMPDIR" > "$BATS_TEST_TMPDIR/opener"; chmod +x "$BATS_TEST_TMPDIR/opener"
  CTX_SESSION=s on
  run env HUD_WEB_OPEN_CMD="$BATS_TEST_TMPDIR/opener" bash "$WEB" open
  [ "$status" -eq 0 ]
  [[ "$output" == *"http://127.0.0.1:$PORT/"* ]]
  [ "$(cat "$BATS_TEST_TMPDIR/opened")" = "http://127.0.0.1:$PORT/" ]
}

@test "state lives under <profile>/state/ccxp-hud-web by default" {
  unset HUD_WEB_STATE_DIR
  run bash "$WEB" status
  [[ "$output" == *"$CLAUDE_CONFIG_DIR/state/ccxp-hud-web"* ]]
}

@test "the default port in hud-web.sh is the one the docs name" {
  def="$(sed -n 's/^HUD_WEB_DEFAULT_PORT=\([0-9]*\).*/\1/p' "$WEB")"
  [ -n "$def" ]
  grep -q "$def" "$REPO_ROOT/hud/README.md"
  grep -q "$def" "$REPO_ROOT/hud/HELP.md"
}

@test "/hud web is in the usage line, the command description, README and HELP" {
  grep -q 'web on' "$REPO_ROOT/hud/register.tsx"
  grep -q '/hud web' "$REPO_ROOT/hud/README.md"
  grep -q '^## web' "$REPO_ROOT/hud/HELP.md"
}
