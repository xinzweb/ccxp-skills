#!/usr/bin/env bats
# Tests for the HUD web dashboard (T20261219-717122): hud/web/server.py (routes, field allowlist, Host guard,
# 127.0.0.1-only bind, session-liveness shutdown) and hud/scripts/hud-web.sh (on, off, status, open).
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
 "usage_mode":{"mode":"GREEN","windows":[{"label":"DAY","known":true,"used":30,"rate_pct_h":1.5,"cell":"x","fill":"y","colour":"z"}]},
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
  [[ -n "${SPAWNED_PID:-}" ]] && kill "$SPAWNED_PID" 2>/dev/null
  [[ -n "${LISTENER_PID:-}" ]] && kill "$LISTENER_PID" 2>/dev/null
  true
}

free_port() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'; }

# write_ctx [session-id]: the context file the mod hands over at `on`
write_ctx() {
  mkdir -p "$HUD_WEB_STATE_DIR"
  printf '{"cwd":"%s","session_id":"%s"}\n' "$BATS_TEST_TMPDIR" "${1:-}" > "$HUD_WEB_STATE_DIR/context.json"
  chmod 600 "$HUD_WEB_STATE_DIR/context.json"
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
  echo "$body" | jq -e '.repo == "widgets" and .queue.total == 10 and .ledger.next_job == "Next one" and .ledger.md == "/profile/ccxp-sessions/x/ledger.md"'
  echo "$body" | jq -e '.autopilot.stats.merged_24h == 8 and .ap_config.max_dop == 3 and .usage_mode.windows[0].label == "DAY"'
  for bad in claimed_by secret_token env file_body repo_root rate_rounds "SHOULD NOT APPEAR" API_KEY secrethash '"token"'; do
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
  echo "${output#*$'\r\n\r\n'}" | jq -e '.stale == true'
}

# ---- session liveness -----------------------------------------------------------------------------------------------

@test "a live owning session keeps the server running" {
  spawn_sleeper 300
  session_record sess-live "$SPAWNED_PID"
  write_ctx sess-live
  start_server --check-interval 1
  sleep 4
  run get /healthz
  [[ "$output" == *"200 OK"* ]]
  [ -f "$HUD_WEB_STATE_DIR/pid" ]
}

@test "a gone owning session makes the server exit and clean its state files" {
  spawn_sleeper 300
  session_record sess-gone "$SPAWNED_PID"
  write_ctx sess-gone
  start_server --check-interval 1
  spid="$(cat "$HUD_WEB_STATE_DIR/pid")"
  [ -f "$HUD_WEB_STATE_DIR/port" ]
  kill "$SPAWNED_PID"; wait_gone "$SPAWNED_PID" 3
  wait_gone "$spid" 12
  [ ! -e "$HUD_WEB_STATE_DIR/pid" ]
  [ ! -e "$HUD_WEB_STATE_DIR/port" ]
  [ ! -e "$HUD_WEB_STATE_DIR/context.json" ]
}

@test "a session id missing from the registry counts as gone (once the registry is readable)" {
  spawn_sleeper 300
  session_record sess-other "$SPAWNED_PID"
  write_ctx sess-missing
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
}

@test "no session id in the context means no liveness checking" {
  write_ctx ""
  start_server --check-interval 1
  sleep 3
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
  for f in pid port context.json; do
    [ "$(stat -c %a "$HUD_WEB_STATE_DIR/$f" 2>/dev/null || stat -f %Lp "$HUD_WEB_STATE_DIR/$f")" = 600 ]
  done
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

@test "on again from another session hands the server that session" {
  CTX_SESSION=first on
  [[ "$output" == *"already running"* ]] || true
  CTX_SESSION=second on
  jq -e '.session_id == "second"' "$HUD_WEB_STATE_DIR/context.json"
}

@test "on without a session id says so and runs without liveness checking" {
  CTX_SESSION="" on
  [ "$status" -eq 0 ]
  [[ "$output" == *"no session id"* ]]
  [[ "$output" == *"/hud web off"* ]]
  kill -0 "$(cat "$HUD_WEB_STATE_DIR/pid")"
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

@test "on reports a port that is taken and points at --port" {
  python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1",'"$PORT"')); s.listen(1); time.sleep(300)' &
  LISTENER_PID=$!
  sleep 0.5
  CTX_SESSION=s on
  [ "$status" -ne 0 ]
  [[ "$output" == *"$PORT"* && "$output" == *"--port"* ]]
  [ ! -e "$HUD_WEB_STATE_DIR/pid" ]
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
