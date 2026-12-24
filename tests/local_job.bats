#!/usr/bin/env bats
# Tests for the local lane (T20261223-166071): agent-pairing/scripts/local-job.py, and that the usage-mode gate still refuses
# every Claude job. Stub Ollama on loopback, stub claude, sandbox-exec, sysctl and vm_stat: no model, no network, no fence
# (the real one is `local-job.py fence-check`, last test here and a macOS job of the tests workflow).

load test_helper
JOB="$REPO_ROOT/agent-pairing/scripts/local-job.py"
GATE="$REPO_ROOT/agent-pairing/scripts/dop-gate.sh"
HOOK="$REPO_ROOT/hooks/dop-hook.sh"
LAUNCH="$REPO_ROOT/agent-pairing/scripts/job-launch.sh"
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
S=1800000000

setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_HUD_CACHE_DIR="$T/cache" CCXP_LEDGER_FILE="$T/ledger.json" HUD_RATE_NOW=$((S + 4500))
  export CCXP_LOCAL_CONFIG="$T/local.json" CCXP_LOCAL_DIR="$T/state" CCXP_LOCAL_SLOT_DIR="$T/slots"
  mkdir -p "$T/ollama" "$T/bin" "$T/work"
  printf 'one\ntwo\n' >"$T/work/app.py"
  printf 'x\n' >"$T/work/.hidden.yml"
  echo '{"version":"0.0.0"}' >"$T/ollama/version.json"
  tags
  echo '{"models":[]}' >"$T/ollama/ps.json"
  shown
  python3 "$REPO_ROOT/tests/local_stub_ollama.py" "$T/ollama" >/dev/null 2>&1 3>&- &
  STUB_PID=$!
  local i; for ((i = 0; i < 100; i++)); do [ -s "$T/ollama/port" ] && break; sleep 0.05; done
  PORT=$(cat "$T/ollama/port")
  config
  cat >"$T/bin/claude" <<'STUB'
#!/bin/bash
d="${0%/*}"
env >"$d/seen-env"; printf '%s\n' "$@" >"$d/seen-args"; cat >"$d/seen-prompt"
[ -f "$d/sleep" ] && sleep "$(cat "$d/sleep")"
cat "$d/stream"
STUB
  cat >"$T/bin/sandbox-exec" <<'STUB'
#!/bin/bash
d="${0%/*}"
printf '%s\n' "$2" >>"$d/seen-profiles"
shift 2
if [ "${2:-}" = -I ] && [ "${3:-}" = -c ]; then cat "$d/probe"; exit 0; fi   # the fence probe
exec "$@"
STUB
  printf '#!/bin/bash\ncat "${0%%/*}/pressure"\n' >"$T/bin/sysctl"
  printf '#!/bin/bash\ncat "${0%%/*}/pages"\n' >"$T/bin/vm_stat"
  printf '#!/bin/bash\ncat "${0%%/*}/listener"\n' >"$T/bin/lsof"
  chmod +x "$T/bin/claude" "$T/bin/sandbox-exec" "$T/bin/sysctl" "$T/bin/vm_stat" "$T/bin/lsof"
  printf 'p1\ncollama\nf3\n' >"$T/bin/listener"
  echo 1 >"$T/bin/pressure"
  memory 100
  printf '%s\n' "ollama-port allowed" "other-port refused" "outside refused" "listen-all refused" >"$T/bin/probe"
  answer 'The handler is in app.py:2 ANSWER-TEXT'
  # the launcher with the stub tools: only Python can swap them, no variable and no option can
  cat >"$T/harness.py" <<'PY'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("local_job", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
tools = os.environ["TEST_TOOLS"]
module.SYSCTL, module.VM_STAT, module.LSOF = tools + "/sysctl", tools + "/vm_stat", tools + "/lsof"
module.EXPIRY_MARGIN = float(os.environ.get("TEST_MARGIN", "30"))
sys.exit(module.main(sys.argv[3:], sandbox=sys.argv[2]))
PY
  export PATH="$T/bin:$PATH" TEST_TOOLS="$T/bin"
}

teardown() {
  kill "$STUB_PID" 2>/dev/null || true
  [ -z "${HOLD_PID:-}" ] || kill "$HOLD_PID" 2>/dev/null || true
}

# config [jq-filter]: the config file with the stub server, then the filter
config() {
  jq -n --arg url "http://127.0.0.1:$PORT" '{url: $url, model: "stub:1b", timeout: 30, queue_timeout: 1}' | jq "${1:-.}" >"$CCXP_LOCAL_CONFIG"
}

# tags [jq-filter]: what the stub lists as installed; .models[0] is the configured model
tags() {
  jq -nc '{models: [{name: "stub:1b", size: (10 * 1073741824), details: {format: "safetensors"}},
    {name: "far:1b", size: 1073741824, details: {format: "safetensors"}, remote_host: "https://ollama.example"},
    {name: "claude-local:1b", size: 1073741824, details: {format: "safetensors"}},
    {name: "gg:1b", size: 209715200, details: {format: "gguf"}}]}' | jq -c "${1:-.}" >"$BATS_TEST_TMPDIR/ollama/tags.json"
}

# shown [jq-filter]: the stub's /api/show answer
shown() { echo '{"parameters":"temperature 0.6","details":{"format":"safetensors"}}' | jq -c "${1:-.}" >"$BATS_TEST_TMPDIR/ollama/show.json"; }

# memory GB: what the stub vm_stat reports as free (half), inactive and purgeable
memory() {
  local pages=$(($1 * 65536))   # 16 KiB pages
  printf 'Mach Virtual Memory Statistics: (page size of 16384 bytes)\nPages free: %s.\nPages active: 999999999.\nPages inactive: %s.\nPages purgeable: %s.\n' \
    $((pages / 2)) $((pages / 4)) $((pages / 4)) >"$BATS_TEST_TMPDIR/bin/pages"
}

# loaded CTX: the model is in memory already, held with that context
loaded() {
  jq -nc --argjson c "$1" --arg e "${2:-2099-01-01T00:00:00.123456789-06:00}" \
    '{models: [{name: "stub:1b", size: 7000, context_length: $c, expires_at: $e}]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
}

loads() { cat "$BATS_TEST_TMPDIR/ollama/loads" 2>/dev/null; }

# answer TEXT: what the stub claude prints
answer() {
  { printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use"}]}}'
    jq -nc --arg r "$1" '{type: "result", subtype: "success", result: $r, usage: {input_tokens: 100, cache_read_input_tokens: 20, output_tokens: 3}}'
  } >"$BATS_TEST_TMPDIR/bin/stream"
}

# job ARGS...: the launcher with a fixed question on stdin
job() {
  echo "where is the handler? QUESTION-TEXT" | python3 "$BATS_TEST_TMPDIR/harness.py" "$JOB" "$BATS_TEST_TMPDIR/bin/sandbox-exec" "$@"
}

lookup() { job run --kind lookup --dir "$BATS_TEST_TMPDIR/work" --title "find handler" --no-checks "test" "$@"; }

record() { cat "$CCXP_LOCAL_DIR"/jobs/*.json; }

# nothing of a refused job: claude never ran, no record, no job number taken
nothing_started() {
  [ ! -e "$BATS_TEST_TMPDIR/bin/seen-args" ]
  [ ! -e "$CCXP_LOCAL_DIR/jobs" ]
  [ ! -e "$CCXP_LEDGER_FILE" ]
}

# refused CODE TEXT ARGS...
refused() {
  local code="$1" text="$2"; shift 2
  run lookup "$@"
  [ "$status" -eq "$code" ]
  [[ "$output" == *"$text"* ]]
  nothing_started
}

usage() {
  mkdir -p "$CCXP_HUD_CACHE_DIR"
  local used resets=$((S + 18000))
  case "$1" in GREEN) used=10 ;; AMBER) used=47 ;; RED) used=50 ;; esac
  printf '{"version":1,"written_at":%s,"five_hour":{"used_percentage":%s,"resets_at":%s}}\n' "$HUD_RATE_NOW" "$used" "$resets" >"$CCXP_HUD_CACHE_DIR/rate-limits.json"
  [ "$(bash "$REPO_ROOT/agent-pairing/scripts/usage-mode.sh" --no-write)" = "$1" ]
}

# hold N: keep N slot locks in a background process
hold() {
  python3 - "$CCXP_LOCAL_SLOT_DIR" "$1" "$BATS_TEST_TMPDIR/held$1" 3>&- <<'PY' &
import fcntl, os, sys, time
os.makedirs(sys.argv[1], exist_ok=True)
locks = [open(os.path.join(sys.argv[1], "slot-%d.lock" % n), "w") for n in range(1, int(sys.argv[2]) + 1)]
for lock in locks:
    fcntl.flock(lock, fcntl.LOCK_EX)
open(sys.argv[3], "w").close()
time.sleep(60)
PY
  HOLD_PID=$!
  local i; for ((i = 0; i < 100; i++)); do [ -e "$BATS_TEST_TMPDIR/held$1" ] && return 0; sleep 0.05; done
  return 1
}

@test "a lookup runs: numbered line, answer in a mode-600 file, neither question nor answer in output or record" {
  run lookup
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^r1\ done\ result=([^ ]+)\ seconds=[0-9.]+\ tokens=123\ tool_calls=1$ ]]
  local result="${BASH_REMATCH[1]}"
  grep -q 'ANSWER-TEXT' "$result"
  [ "$(stat -c %a "$result" 2>/dev/null || stat -f %Lp "$result")" = 600 ]
  [[ "$output" != *-TEXT* ]]
  record | jq -e '.state == "done" and .job == 1 and .title == "find handler" and .kind == "lookup" and .model == "stub:1b"
    and .input_tokens == 100 and .output_tokens == 3 and .started_at >= .queued_at and .finished_at >= .started_at'
  run grep -r -e '-TEXT' "$CCXP_LOCAL_DIR/jobs" "$CCXP_LEDGER_FILE"; [ "$status" -eq 1 ]
  grep -q 'QUESTION-TEXT' "$BATS_TEST_TMPDIR/bin/seen-prompt"
  grep -q 'relative/path:line' "$BATS_TEST_TMPDIR/bin/seen-prompt"   # the hint of the kind
}

@test "a local job takes a job number and leaves no ledger row, so nothing counts it" {
  run lookup; [ "$status" -eq 0 ]
  jq -e '.running == [] and (.queued // []) == [] and .lifetime_jobs == 1' "$CCXP_LEDGER_FILE"
  run bash "$LEDGER" job next; [ "$output" = 2 ]
}

@test "the session: read-only tools, the configured model, a one-port fence, nothing of the caller's environment" {
  export ANTHROPIC_BASE_URL=https://api.anthropic.com CLAUDE_CODE_USE_BEDROCK=1 HTTPS_PROXY=http://proxy.example:1 \
    ANTHROPIC_MODEL=claude-opus ANTHROPIC_CUSTOM_HEADERS=x-marker:1 CALLER_MARKER=1
  run lookup; [ "$status" -eq 0 ]
  local env="$BATS_TEST_TMPDIR/bin/seen-env" args="$BATS_TEST_TMPDIR/bin/seen-args"
  grep -qx "ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT" "$env"
  grep -qx 'ANTHROPIC_DEFAULT_SONNET_MODEL=stub:1b' "$env"
  # exactly the variables the launcher builds, nothing else (PWD, SHLVL, _ and OLDPWD are what bash adds to a script)
  run bash -c "cut -d= -f1 '$env' | grep -vxE 'PWD|SHLVL|_|OLDPWD' | LC_ALL=C sort | tr '\n' ' '"
  [ "$output" = "ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL ANTHROPIC_DEFAULT_HAIKU_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_SMALL_FAST_MODEL CLAUDE_CODE_ATTRIBUTION_HEADER CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC CLAUDE_CODE_SUBAGENT_MODEL CLAUDE_CODE_TMPDIR CLAUDE_CONFIG_DIR DISABLE_AUTOUPDATER DISABLE_ERROR_REPORTING DISABLE_TELEMETRY HOME LANG PATH TMPDIR " ]
  grep -qx -- '--restricted' "$args"
  [ "$(grep -A1 -x -- '--tools' "$args" | tail -1)" = "Read,Grep,Glob" ]
  [ "$(grep -A1 -x -- '--model' "$args" | tail -1)" = "stub:1b" ]
  [ "$(sort -u "$BATS_TEST_TMPDIR/bin/seen-profiles")" = "(version 1)(allow default)(deny network*)(allow network* (remote ip \"localhost:$PORT\"))" ]
}

@test "disguise: a Claude model name is refused, also when Ollama lists a model of that name" {
  local m
  for m in claude-sonnet-5 claude-local:1b sonnet opus haiku fable opusplan; do
    config ".model = \"$m\""
    refused 2 "a Claude model is not a local model"
  done
}

@test "disguise: a cloud tag, a remote model and a model that is not installed are refused" {
  config '.model = "gpt-oss:120b-cloud"'; refused 2 "cloud model"
  config '.model = "stub:cloud"';         refused 2 "cloud model"
  config '.model = "stub:120b-Cloud-v2"'; refused 2 "cloud model"
  config '.model = "cloudy:1b"';          refused 2 "cloud model"
  config '.model = "far:1b"';             refused 2 "cloud model"
  config '.model = "other:7b"';           refused 5 "not installed"
}

@test "disguise: a signed-in Ollama: remote in either answer, no size on disk, an unknown or missing answer refuse" {
  tags '.models[0].remote_model = "stub:480b"';          refused 2 "cloud model"
  tags '.models[0].remote_host = "https://ollama.example"'; refused 2 "cloud model"
  tags
  shown '.remote_host = "https://ollama.example"';       refused 2 "cloud model"
  shown '.remote_model = "stub:480b"';                   refused 2 "cloud model"
  shown
  tags 'del(.models[0].size)';                           refused 2 "no real size"
  tags '.models[0].size = 384';                          refused 2 "no real size"
  tags '.models[0].size = "10GB"';                       refused 2 "no real size"
  tags 'del(.models[0].details)';                        refused 2 "format that runs here"
  tags '.models[0].details.format = ""';                 refused 2 "format that runs here"
  tags '{}';                                             refused 5 "no model list"
  tags
  shown 'del(.details)';                                 refused 2 "does not describe"
  echo '[]' >"$BATS_TEST_TMPDIR/ollama/show.json";       refused 2 "does not describe"
  echo 'junk' >"$BATS_TEST_TMPDIR/ollama/show.json";     refused 5 "no JSON"
  rm "$BATS_TEST_TMPDIR/ollama/show.json";               refused 5 "HTTP 404"
  [ -z "$(loads)" ]
}

@test "disguise: a base URL that is not loopback is refused, and no command line option names a model or URL" {
  local u
  for u in https://api.anthropic.com http://192.0.2.7:11434 http://127.0.0.1.example.com:11434 https://127.0.0.1:11434 \
           "http://someone@127.0.0.1:$PORT" "http://127.0.0.1:$PORT/v1"; do
    config ".url = \"$u\""
    refused 2 "loopback only"
  done
  config
  refused 2 "unrecognized arguments" --model claude-sonnet-5
  refused 2 "unrecognized arguments" --url https://api.anthropic.com
}

@test "fail closed: an open fence, a probe that does not run and a missing fence tool refuse" {
  sed -i.bak 's/^outside refused$/outside allowed/' "$BATS_TEST_TMPDIR/bin/probe"
  refused 2 "fence check failed"
  : >"$BATS_TEST_TMPDIR/bin/probe"
  refused 2 "fence check failed"
  run bash -c "echo q | python3 '$BATS_TEST_TMPDIR/harness.py' '$JOB' /nonexistent/sandbox-exec run --kind lookup --dir '$BATS_TEST_TMPDIR/work'"
  [ "$status" -eq 2 ]; [[ "$output" == *"is missing"* ]]
  nothing_started
}

@test "fail closed: a config that is not readable as meant, an unknown kind, the home folder, Ollama down" {
  echo '{not json' >"$CCXP_LOCAL_CONFIG"; refused 2 "not readable JSON"
  config '.tools = "Bash"';                refused 2 "may only hold"
  config '.kinds = {"x": {}}';             refused 2 "kinds is"
  config;                                  refused 2 "kind not allowed" --kind write
  refused 2 "home folder" --dir "$HOME"
  config '.url = "http://127.0.0.1:1"';    refused 3 "not reachable"
}

@test "a further read-only kind needs only the config, and the tools stay the same" {
  config '.kinds = {"titles": {"check": "none", "hint": "Titles only."}}'
  run job run --kind titles --dir "$BATS_TEST_TMPDIR/work"
  [ "$status" -eq 0 ]
  grep -q 'Titles only.' "$BATS_TEST_TMPDIR/bin/seen-prompt"
  [ "$(grep -A1 -x -- '--tools' "$BATS_TEST_TMPDIR/bin/seen-args" | tail -1)" = "Read,Grep,Glob" ]
  run lookup; [ "$status" -eq 2 ]; [[ "$output" == *"allowed: titles"* ]]
}

@test "RED: the gate, the hook and job-launch refuse Claude jobs, also ones labelled local; the local job runs" {
  usage RED
  run bash "$GATE" check; [ "$status" -eq 10 ]
  run bash "$GATE" check --local; [ "$status" -eq 64 ]   # the gate has no exemption to ask for
  local d
  for d in "#5 local lookup" "#5 [local] read-only lookup on stub:1b"; do
    run bash -c "jq -nc --arg d '$d' '{tool_input: {description: \$d, model: \"stub:1b\"}}' | bash '$HOOK'"
    [[ "$output" == *'"permissionDecision":"deny"'* ]]
  done
  echo prompt >"$BATS_TEST_TMPDIR/p.md"
  run bash "$LAUNCH" 5 "local lookup" "$BATS_TEST_TMPDIR/p.md" --model stub:1b
  [ "$status" -eq 4 ]
  run lookup; [ "$status" -eq 0 ]
  run bash "$GATE" check; [ "$status" -eq 10 ]
}

@test "AMBER: a local job runs beside a Claude job and is not counted; a row flagged local is a Claude job and counts" {
  usage AMBER
  printf '{"running":[{"job":1,"title":"claude job","flags":""}],"lifetime_jobs":1}\n' >"$CCXP_LEDGER_FILE"
  echo 2 >"$BATS_TEST_TMPDIR/bin/sleep"
  lookup >"$BATS_TEST_TMPDIR/out" 2>&1 3>&- &
  local pid=$! i
  for ((i = 0; i < 100; i++)); do [ -e "$BATS_TEST_TMPDIR/bin/seen-args" ] && break; sleep 0.05; done
  record | jq -e '.state == "running" and .job == 2'
  [ "$(jq -r '[.running[].job] | @csv' "$CCXP_LEDGER_FILE")" = 1 ]
  run bash "$GATE" check --job 1; [ "$status" -eq 0 ]   # the local job adds nothing to the count
  wait "$pid"
  printf '{"running":[{"job":1,"title":"local lookup","flags":"local"}]}\n' >"$CCXP_LEDGER_FILE"
  run bash "$GATE" check; [ "$status" -eq 10 ]; [ "$output" = "AMBER: 1 job at a time, queued" ]
}

@test "one job at a time by default: a second waits queued and gives up; max_jobs 2 lets it run; 3 is refused" {
  hold 1
  config '.queue_timeout = 2'
  lookup >"$BATS_TEST_TMPDIR/out" 2>&1 3>&- &
  local pid=$! i code=0
  for ((i = 0; i < 100; i++)); do ls "$CCXP_LOCAL_DIR"/jobs/*.json >/dev/null 2>&1 && break; sleep 0.05; done
  record | jq -e '.state == "queued"'
  wait "$pid" || code=$?
  [ "$code" -eq 8 ]
  [ ! -e "$BATS_TEST_TMPDIR/bin/seen-args" ]
  [ -z "$(loads)" ]
  record | jq -e '.state == "failed" and .reason == "no-slot"'
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  config '.max_jobs = 2'
  run lookup; [ "$status" -eq 0 ]
  config '.max_jobs = 3'
  run lookup; [ "$status" -eq 2 ]; [[ "$output" == *"max_jobs must be"* ]]
}

@test "memory: pressure above normal, too little free memory and an unreadable state refuse; nothing is loaded" {
  local level
  for level in 2 4; do
    echo "$level" >"$BATS_TEST_TMPDIR/bin/pressure"
    refused 9 "memory pressure (level $level)"
  done
  echo 1 >"$BATS_TEST_TMPDIR/bin/pressure"
  memory 29   # the model is 10 GB, the reserve 20 GB
  refused 9 "29 GB of memory free or reclaimable, the job needs 30 GB"
  echo junk >"$BATS_TEST_TMPDIR/bin/pages"; refused 9 "cannot be read"
  memory 100; : >"$BATS_TEST_TMPDIR/bin/pressure"; refused 9 "cannot be read"
  [ -z "$(loads)" ]
}

@test "memory: a model that is loaded is paid for, and the reserve is configurable" {
  memory 21
  loaded 65536
  run lookup; [ "$status" -eq 0 ]
  [ -z "$(loads)" ]   # already in memory: neither loaded nor given a new keep-alive
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  config '.reserve_gb = 40'
  run lookup; [ "$status" -eq 9 ]
  memory 15
  echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  config '.reserve_gb = 4'
  run lookup; [ "$status" -eq 0 ]
}

@test "memory: a queued job checks again and fails when the memory is gone" {
  hold 1
  config '.queue_timeout = 20'
  lookup >"$BATS_TEST_TMPDIR/out" 2>&1 3>&- &
  local pid=$! i code=0
  for ((i = 0; i < 100; i++)); do ls "$CCXP_LOCAL_DIR"/jobs/*.json >/dev/null 2>&1 && break; sleep 0.05; done
  memory 5
  kill "$HOLD_PID"; wait "$HOLD_PID" 2>/dev/null || true
  wait "$pid" || code=$?
  [ "$code" -eq 9 ]
  record | jq -e '.state == "failed" and .reason == "memory"'
  [ -z "$(loads)" ]
}

@test "context: the model is loaded with a bounded context and a short keep-alive, both configurable" {
  run lookup; [ "$status" -eq 0 ]
  loads | jq -e '. == {model: "stub:1b", keep_alive: 60, stream: false, options: {num_ctx: 65536}}'
  record | jq -e '.context == 65536 and .memory_bytes == 1000'
  rm -f "$BATS_TEST_TMPDIR/ollama/loads"
  echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  config '.context = 32768 | .keep_alive = 30'
  run lookup; [ "$status" -eq 0 ]
  loads | jq -e '.keep_alive == 30 and .options.num_ctx == 32768'
}

@test "context: a model held with a larger context is left alone, and a load that ignores the bound is refused" {
  loaded 262144
  refused 9 "holds the model with a context of 262144"
  [ -z "$(loads)" ]
  echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  echo 262144 >"$BATS_TEST_TMPDIR/ollama/load_ctx"
  run lookup
  [ "$status" -eq 9 ]
  [ ! -e "$BATS_TEST_TMPDIR/bin/seen-args" ]
  record | jq -e '.state == "failed" and .reason == "context"'
}

@test "context: a model that is not MLX needs its own num_ctx within the bound" {
  config '.model = "gg:1b"'
  refused 2 "PARAMETER num_ctx 65536"
  shown '.parameters = "num_ctx                        262144"'
  refused 2 "PARAMETER num_ctx"
  shown '.parameters = "num_ctx                        32768\ntemperature 0.6"'
  echo 32768 >"$BATS_TEST_TMPDIR/ollama/load_ctx"
  run lookup; [ "$status" -eq 0 ]
  loads | jq -e 'has("options") | not'
  # held by another program with another context: a request would load it anew with its own, so not now
  jq -nc '{models: [{name: "gg:1b", size: 209715200, context_length: 4096, expires_at: "2099-01-01T00:00:00Z"}]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  run lookup; [ "$status" -eq 9 ]; [[ "$output" == *"would load it anew"* ]]
}

@test "fail closed: a port that another program listens on is refused, also beside an ollama" {
  printf 'p1\ncssh\nf3\n' >"$BATS_TEST_TMPDIR/bin/listener"
  refused 2 "not held by ollama alone"
  printf 'p1\ncollama\nf3\np2\nccom.docker.backend\nf9\n' >"$BATS_TEST_TMPDIR/bin/listener"
  refused 2 "not held by ollama alone"
  [ ! -e "$BATS_TEST_TMPDIR/ollama/requests" ]   # not even asked
  : >"$BATS_TEST_TMPDIR/bin/listener"
  refused 3 "not reachable"
}

@test "another model in memory: not now, and nothing is loaded that could push it out" {
  echo '{"models":[{"name":"other:70b","context_length":4096}]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  refused 9 "holds another model"
  [ -z "$(loads)" ]
}

@test "a model about to leave memory: waited for and loaded anew; one that stays that way is not used" {
  export TEST_MARGIN=2
  loaded 65536 "2000-01-01T00:00:00Z"
  run lookup
  [ "$status" -eq 9 ]; [[ "$output" == *"about to leave memory"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/bin/seen-args" ]; [ -z "$(loads)" ]
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  (sleep 1; echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json") 3>&- &
  run lookup
  [ "$status" -eq 0 ]
  loads | jq -e '.options.num_ctx == 65536 and .keep_alive == 60'
  config '.keep_alive = 5'
  run lookup; [ "$status" -eq 2 ]; [[ "$output" == *"keep_alive must be"* ]]
}

@test "time limit: the session is ended, the job reads failed and the slot is free again" {
  echo 20 >"$BATS_TEST_TMPDIR/bin/sleep"
  run lookup --timeout 1
  [ "$status" -eq 4 ]
  [[ "$output" == *"r1 failed reason=timeout"* ]]
  record | jq -e '.state == "failed" and .reason == "timeout"'
  echo 0 >"$BATS_TEST_TMPDIR/bin/sleep"
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  run lookup; [ "$status" -eq 0 ]
}

@test "lookup check: an answer without a path:line that exists fails, and its file is kept for a look" {
  local a
  for a in "it is in the handler" "see hidden.yml:1" "see app.py:9" "see /etc/hosts:1" "see ../local.json:1" "app.py:1 and nope.py:1"; do
    answer "$a"
    run lookup
    [ "$status" -eq 7 ]
    [[ "$output" == *" failed result="*"reason=check-"* ]]
  done
  answer "see .hidden.yml:1 at 12:30"
  run lookup; [ "$status" -eq 0 ]
  answer "定义在app.py:2行。"
  run lookup; [ "$status" -eq 0 ]
}

@test "extract check: fence stripped, count and relative paths checked, --expect required" {
  local x="job run --kind extract --dir $BATS_TEST_TMPDIR/work"
  run $x; [ "$status" -eq 2 ]; [[ "$output" == *--expect* ]]; nothing_started
  answer $'```json\n[{"file":"app.py","n":1},{"file":".hidden.yml","n":2}]\n```'
  run $x --expect 2
  [ "$status" -eq 0 ]
  [[ "$output" =~ result=([^ ]+) ]]
  jq -e 'length == 2' "${BASH_REMATCH[1]}"
  run $x --expect 3; [ "$status" -eq 7 ]; [[ "$output" == *reason=check-count* ]]
  answer "[{\"file\":\"$BATS_TEST_TMPDIR/work/app.py\"}]"
  run $x --expect 1; [ "$status" -eq 7 ]; [[ "$output" == *reason=check-file* ]]
  answer '[{"file":"app.py"},{"file":"app.py"}]'
  run $x --expect 2; [ "$status" -eq 7 ]; [[ "$output" == *reason=check-file* ]]
  answer '[{"file":"a\u0000b"}]'
  run $x --expect 1; [ "$status" -eq 7 ]; [[ "$output" == *reason=check-file* ]]
  answer 'here you go: []'
  run $x --expect 1; [ "$status" -eq 7 ]; [[ "$output" == *reason=check-not-json* ]]
}

@test "a failed session is a failed job; old records and results go, a dead running job reads died" {
  mkdir -p "$CCXP_LOCAL_DIR/jobs" "$CCXP_LOCAL_DIR/results"
  echo '{"id":"old","state":"done","finished_at":1000}' >"$CCXP_LOCAL_DIR/jobs/old.json"
  echo old >"$CCXP_LOCAL_DIR/results/old.txt"
  : >"$BATS_TEST_TMPDIR/bin/stream"
  run lookup
  [ "$status" -eq 6 ]
  [ ! -e "$CCXP_LOCAL_DIR/jobs/old.json" ]; [ ! -e "$CCXP_LOCAL_DIR/results/old.txt" ]
  record | jq -e '.state == "failed" and .reason == "session"'
  run python3 -c 'import importlib.util, sys
spec = importlib.util.spec_from_file_location("j", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
m.write_private(sys.argv[2] + "/jobs/dead.json", "{\"id\":\"dead\",\"state\":\"running\",\"pid\":999999999,\"started_at\":5}")
print([(r["state"], r.get("reason")) for r in m.read_records(sys.argv[2]) if r["id"] == "dead"])' "$JOB" "$CCXP_LOCAL_DIR"
  [ "$output" = "[('failed', 'died')]" ]
}

@test "default model: qwen4, with a start that asks its size on disk plus the reserve, and the doc names the same" {
  local m=qwen4:35b-a3b-nvfp4
  config 'del(.model)'
  tags ".models[0].name = \"$m\" | .models[0].size = 35891786705"   # its real size on disk
  memory 54
  run job check
  [ "$status" -eq 0 ]
  [ "$output" = "local: ok url=http://127.0.0.1:$PORT model=$m kinds=lookup,extract" ]
  memory 53
  refused 9 "the job needs 53 GB"
  grep -q "\"model\": \"$m\"" "$REPO_ROOT/agent-pairing/local-lane.md"
}

@test "check: says what is configured, starts nothing" {
  run job check
  [ "$status" -eq 0 ]
  [ "$output" = "local: ok url=http://127.0.0.1:$PORT model=stub:1b kinds=lookup,extract" ]
  nothing_started
  run grep -vE '^(GET /api/(tags|ps)|POST /api/show)$' "$BATS_TEST_TMPDIR/ollama/requests"; [ "$status" -eq 1 ]
}

@test "real fence: macOS proves it (and that the probe can fail); where there is no sandbox-exec the lane refuses" {
  run python3 "$JOB" fence-check
  if [ -x /usr/bin/sandbox-exec ]; then
    [ "$status" -eq 0 ]; [[ "$output" == "fence ok"* ]]
  else
    [ "$status" -eq 2 ]; [[ "$output" == *"is missing"* ]]
  fi
}

@test "extract: a quote that is not in its file fails the job and names it; a true one passes" {
  printf 'she wrote "go" today\n' >"$BATS_TEST_TMPDIR/work/n.txt"
  answer '[{"file":"n.txt","quote":"she wrote 「go」 today"}]'
  run job run --kind extract --dir "$BATS_TEST_TMPDIR/work" --expect 1 --no-checks test <<<"q"
  [ "$status" -eq 0 ]
  grep -q '「」' "$BATS_TEST_TMPDIR/bin/seen-prompt"
  answer '[{"file":"n.txt","quote":"she never wrote this"}]'
  run job run --kind extract --dir "$BATS_TEST_TMPDIR/work" --expect 1 --no-checks test <<<"q"
  [ "$status" -eq 7 ]
  [[ "$output" == *"reason=check-quote:1-of-1-not-found,number-1"* ]]
}

@test "run --checks binds the file to the job's number; a broken file is refused before anything runs" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  answer 'app.py:1'
  echo '{"checks":[{"id":"a","must":"m","ask":"q?"}]}' >"$BATS_TEST_TMPDIR/c.json"
  run job run --kind lookup --dir "$BATS_TEST_TMPDIR/work" --checks "$BATS_TEST_TMPDIR/c.json" <<<"q"
  [ "$status" -eq 0 ]
  n=$(sed -n 's/^r\([0-9]*\) done.*/\1/p' <<<"$output")
  bash "$REPO_ROOT/hud/scripts/ledger.sh" checks show "$n" | grep -q '"file"'
  echo broken >"$BATS_TEST_TMPDIR/c.json"
  run job run --kind lookup --dir "$BATS_TEST_TMPDIR/work" --checks "$BATS_TEST_TMPDIR/c.json" <<<"q"
  [ "$status" -eq 2 ]
  [[ "$output" == *"refused: the checks file is not JSON"* ]]
}

@test "scorecard: a finished local job is unmarked, a failed one redone, by kind" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  answer 'app.py:1'
  lookup >/dev/null
  answer 'nothing to name'
  lookup >/dev/null || true
  run bash "$REPO_ROOT/hud/scripts/ledger.sh" checks score
  grep -Eq '^local +lookup +0 +1 +1$' <<<"$output"
}

# ---- the list form, the bounded wait and the second model (T20261224-145829) ----

@test "scout form: its own hint, no reference check, no scorecard card" {
  answer 'gone.py:9 | not checked here'
  run lookup --form places
  [ "$status" -eq 0 ]
  grep -q "path:line | the text of that line" "$BATS_TEST_TMPDIR/bin/seen-prompt"
  [ -z "$(ls "$CCXP_LOCAL_DIR/scorecard" 2>/dev/null)" ]
}

@test "scout form goes with lookup only" {
  run job run --kind extract --expect 1 --form places --dir "$BATS_TEST_TMPDIR/work" --no-checks "test"
  [ "$status" -eq 2 ]
  nothing_started
}

@test "--second runs the config's second_model, and is refused without one" {
  refused 2 "names no second_model" --second
  tags '.models += [{name: "two:1b", size: 209715200, details: {format: "safetensors"}}]'
  config '.second_model = "two:1b"'
  run lookup --second
  [ "$status" -eq 0 ]
  grep -qx "two:1b" "$BATS_TEST_TMPDIR/bin/seen-args"
}
