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
  unset CCXP_SCOUT CCXP_PICTURE CCXP_BATCH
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
[ -f "$d/before" ] && . "$d/before"   # before the question is read
env >"$d/seen-env"; printf '%s\n' "$@" >"$d/seen-args"; cat >"$d/seen-prompt"
[ -f "$d/during" ] && . "$d/during"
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
  cat >"$T/bin/sysctl" <<'STUB'
#!/bin/bash
if [ "$2" = hw.memsize ]; then cat "${0%/*}/memsize"; else cat "${0%/*}/pressure"; fi
STUB
  cat >"$T/bin/ps" <<'STUB'
#!/bin/bash
d="${0%/*}"
case "$*" in *"-p "*) cat "$d/args_${!#}" 2>/dev/null ;; *) cat "$d/comms" ;; esac
STUB
  printf '#!/bin/bash\ncat "${0%%/*}/pages"\n' >"$T/bin/vm_stat"
  printf '#!/bin/bash\ncat "${0%%/*}/listener"\n' >"$T/bin/lsof"
  printf '#!/bin/bash\ncat "${0%%/*}/programs"\n' >"$T/bin/top"
  chmod +x "$T/bin/claude" "$T/bin/sandbox-exec" "$T/bin/sysctl" "$T/bin/ps" "$T/bin/vm_stat" "$T/bin/lsof" "$T/bin/top"
  mkdir -p "$T/bin/lima"
  echo $((128 * 1073741824)) >"$T/bin/memsize"
  echo '    1 /sbin/launchd' >"$T/bin/comms"
  programs '4242  1665M  WindowServer'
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
module.TOP, module.PS = os.path.join(tools, "top"), os.path.join(tools, "ps")
module.LIMA_DIRS = [os.path.join(tools, "lima")]
module.GUARD_SEC = float(os.environ.get("TEST_GUARD", "0.2"))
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

# programs LINE...: what the stub top lists, below its header
programs() {
  { printf 'Processes: 500 total\nPhysMem: 30G used.\n\nPID    MEM    COMMAND\n'; printf '%s\n' "$@"; } >"$BATS_TEST_TMPDIR/bin/programs"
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

# job ARGS...: the launcher with a fixed question on stdin; picture and batch runs pass the caller's stdin on
job() {
  local q="where is the handler? QUESTION-TEXT"
  case " $* " in *" --kind picture "*|*" --kind batch "*) q=$(cat) ;; esac
  printf '%s\n' "$q" | python3 "$BATS_TEST_TMPDIR/harness.py" "$JOB" "$BATS_TEST_TMPDIR/bin/sandbox-exec" "$@"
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
  run $x --expect 1; [ "$status" -eq 7 ]; [[ "$output" == *reason=check-count* ]]
}

@test "extract check: the one JSON value inside other text is judged; two values or broken JSON fail as before" {
  local x="job run --kind extract --dir $BATS_TEST_TMPDIR/work --expect 1" text
  for text in $'Here is the array for the one file.\n[{"file":"app.py","n":"a ] b"}]' \
              $'Here you go:\n```json\n[{"file":"app.py"}]\n```\nThat is all.' '[{"file":"app.py"}] (one object)'; do
    answer "$text"
    run $x
    [ "$status" -eq 0 ] || { echo "$text"; return 1; }
    jq -e '. == [{"file":"app.py"}] or . == [{"file":"app.py","n":"a ] b"}]' "$(sed -n 's/.* result=\([^ ]*\) .*/\1/p' <<<"$output")"
  done
  for text in 'first [{"file":"app.py"}] or [{"file":"app.py"}]' 'see [1]: [{"file":"app.py"}]' 'here: [{"file":"app.py"},{"file":' \
              'here: [{"file":"app.py","q":["x"]}' 'here: {"items": [{"file":"app.py"}]' 'no JSON here' 'x {"file":"app.py"} and {"file":"b"}' \
              '[{"file":"app.py"}] corrected: [{"file":"b"' '[{"file":"app.py"}] then [' 'a } b [{"file":"app.py"}]'; do
    answer "$text"
    run $x
    [ "$status" -eq 7 ] && [[ "$output" == *reason=check-not-json* ]] || { echo "$text"; return 1; }
  done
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

# ---- pictures and batches (T20261225-413950) ----

# replies LINE...: what the stub model answers, one JSON value per request
replies() { printf '%s\n' "$@" >"$BATS_TEST_TMPDIR/ollama/replies"; }
# say TEXT: the JSON string of a message
say() { jq -nc --arg t "$1" '$t'; }
chats() { cat "$BATS_TEST_TMPDIR/ollama/chats"; }
chat_count() { if [ -e "$BATS_TEST_TMPDIR/ollama/chats" ]; then chats | wc -l | tr -d ' '; else echo 0; fi; }
png() { printf '\211PNG\r\n\032\n%s' "$2" >"$BATS_TEST_TMPDIR/work/$1"; }
sees() { shown '.capabilities = ["completion","vision","thinking"]'; }
result_of() { sed -n 's/.* result=\([^ ]*\) .*/\1/p' <<<"$output"; }
score() { bash "$LEDGER" checks score; }

# picture QUESTIONS ARGS... / batch ASKED ARGS...: the stdin is always given
picture() { local q="$1"; shift; job run --kind picture --dir "$BATS_TEST_TMPDIR/work" --no-checks test "$@" <<<"$q"; }
batch() { local q="$1"; shift; job run --kind batch --dir "$BATS_TEST_TMPDIR/work" --no-checks test "$@" <<<"$q"; }

@test "picture: every question for every picture, the image sent, JSON result, one summary line, nothing of it logged" {
  sees; png a.png one; png b.png two
  replies "$(say '{"answer":"yes"}')" "$(say '{"answer":"No"}')" "$(say '```json
{"answer":"unclear"}
```')" "$(say '{"answer":"no"}')"
  run picture $'Is there a circle? QUESTION-TEXT\nIs there a square?' --file a.png --file b.png --title "circle check"
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^r1\ done\ result=[^\ ]+\ seconds=[0-9.]+\ tokens=440\ tool_calls=0\ files=2\ answers=4\ unclear=1\ failed_answers=0$ ]]
  jq -e '[.[] | [.file, .answer]] == [["a.png","yes"],["a.png","no"],["b.png","unclear"],["b.png","no"]]' "$(result_of)"
  [ "$(chat_count)" = 4 ]
  chats | head -1 | jq -e '.model == "stub:1b" and .think == true and .stream == false and (has("format") | not)
    and .options.num_ctx == 65536 and .keep_alive == 60 and (.messages[0].images | length) == 1
    and (.messages[0].content | contains("QUESTION-TEXT"))'
  [ "$(chats | head -1 | jq -r '.messages[0].images[0]' | base64 -d | tail -c 3)" = one ]
  record | jq -e '.state == "done" and .kind == "picture" and .output_tokens == 40'
  run grep -r -e 'QUESTION-TEXT' "$CCXP_LOCAL_DIR/jobs"; [ "$status" -eq 1 ]
  [ ! -e "$BATS_TEST_TMPDIR/bin/seen-args" ]   # no session: the model has no tool
  score | grep -Eq '^local +picture +0 +0 +1$'
}

@test "picture: a short value; an answer in another form fails the job, is not guessed at, and counts as redone" {
  sees; png a.png one
  replies "$(say '{"answer":12}')"
  run picture "How many dots?" --answer value --file '*.png'
  [ "$status" -eq 0 ]; jq -e '.[0].answer == "12"' "$(result_of)"
  chats | jq -e '.messages[0].content | contains("short value")'
  replies "$(say '{"answer":"\ud83d"}')"
  run picture "How many dots?" --answer value --file a.png
  [ "$status" -eq 7 ]
  replies "$(say 'I think yes')"
  run picture "Is there a circle?" --file a.png
  [ "$status" -eq 7 ]
  [[ "$output" == *"failed_answers=1 reason=check-form:1-of-1,number-1"* ]]
  jq -e '.[0].answer == null' "$(result_of)"
  score | grep -Eq '^local +picture +0 +2 +1$'
}

@test "picture: refused without vision, for another file type, a private or outside file, or without --file" {
  png a.png one
  run picture "q?" --file a.png
  [ "$status" -eq 2 ]; [[ "$output" == *'does not list "vision"'* ]]; nothing_started
  sees; echo text >"$BATS_TEST_TMPDIR/work/n.png"; printf '\211PNG\r\n\032\nk' >"$BATS_TEST_TMPDIR/work/id_rsa"
  run picture "q?" --file n.png;  [ "$status" -eq 2 ]; [[ "$output" == *"PNG or JPEG"* ]]
  run picture "q?" --file id_rsa; [ "$status" -eq 2 ]; [[ "$output" == *"keys or credentials"* ]]
  run picture "q?" --file ../work/a.png --file /etc/hosts; [ "$status" -eq 2 ]
  run picture "q?" --file 'none*.png'; [ "$status" -eq 2 ]; [[ "$output" == *"no file matches"* ]]
  run picture "q?";               [ "$status" -eq 2 ]; [[ "$output" == *"needs --file"* ]]
  refused 2 "--file goes with --kind picture or batch" --file a.png
  [ "$(chat_count)" = 0 ]; [ ! -e "$CCXP_LOCAL_DIR/jobs" ]
}

@test "pictures and batches are on where the lane is set up; one switch each turns it off and nothing starts" {
  sees; png a.png one; replies "$(say '{"answer":"yes"}')"
  local kind
  for kind in picture batch; do
    run job on "$kind"; [ "$status" -eq 0 ]; [ "$output" = "$kind: on" ]
    mv "$CCXP_LOCAL_CONFIG" "$BATS_TEST_TMPDIR/aside"
    run job on "$kind"; [ "$status" -eq 10 ]; [[ "$output" == *"not set up"* ]]
    mv "$BATS_TEST_TMPDIR/aside" "$CCXP_LOCAL_CONFIG"
  done
  config '.picture = false'
  run picture "q?" --file a.png
  [ "$status" -eq 10 ]; [[ "$output" == *"off: \"picture\": false"* ]]; nothing_started
  run job on batch; [ "$status" -eq 0 ]
  CCXP_PICTURE=1 run job on picture; [ "$status" -eq 0 ]
  config
  CCXP_PICTURE=0 run picture "q?" --file a.png
  [ "$status" -eq 10 ]; [[ "$output" == *"off: CCXP_PICTURE=0"* ]]; nothing_started
  CCXP_BATCH=0 run batch "x" --file app.py
  [ "$status" -eq 10 ]; [[ "$output" == *"off: CCXP_BATCH=0"* ]]; nothing_started
  config '.batch = "no"'; run job on picture; [ "$status" -eq 10 ]; [[ "$output" == *"config file is refused"* ]]
  [ "$(chat_count)" = 0 ]
}

@test "self-watch: 3 redone of the last 20 judged switches a kind off, says so once, and reset brings it back" {
  sees; png a.png one; replies "$(say '{"answer":"yes"}')"
  local n
  for n in 1 2 3; do
    run job on picture; [ "$status" -eq 0 ]
    bash "$LEDGER" checks card "$n" --lane local --kind picture --verdict redone
  done
  run picture "q?" --file a.png
  [ "$status" -eq 10 ]
  [[ "$output" == *"picture: TELL THE OWNER: picture checks switched off, 0 of the last 3 were good"* ]]
  [[ "$output" == *"under 9 of 10 good"* ]]
  run job on picture; [ "$status" -eq 10 ]; [[ "$output" != *"TELL THE OWNER"* ]]
  run job on batch; [ "$status" -eq 0 ]
  run job reset picture; [ "$status" -eq 0 ]
  run picture "q?" --file a.png; [ "$status" -eq 0 ]
}

@test "split: pieces within the limit that together are the text, cut at a blank line or a line end" {
  run python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import local_direct as d
text = "".join("line %d of the log\n%s" % (n, "\n" if n % 7 == 6 else "") for n in range(200)) + "x" * 900 + "\n" + "中" * 300
for limit in (200, 500, 4000):
    pieces = d.split(text, limit)
    assert "".join(pieces) == text and max(len(p.encode()) for p in pieces) <= limit, limit
assert d.split("a" * 150 + "\n\n" + "b" * 30 + "\n" + "c" * 30 + "\n", 200)[0] == "a" * 150 + "\n\n"
assert d.piece_limit(65536, None) == 24000 and d.piece_limit(4096, None) == 2048
print("ok")' "$REPO_ROOT/agent-pairing/scripts"
  [ "$status" -eq 0 ]; [ "$output" = ok ]
}

@test "batch: many files and a long text, one request per piece, JSON joined, the file set by the launcher" {
  local w="$BATS_TEST_TMPDIR/work" i
  printf 'order K-1 of hinge\n' >"$w/n1.txt"
  for i in $(seq 1 40); do echo "filler line $i of the long text"; done >"$w/long.log"
  echo 'the valve is late' >>"$w/long.log"
  replies "$(say '{"items":[{"order":"K-1","quote":"order K-1","file":"app.py"}]}')" "$(say '{"items":[]}')" \
    "$(say '{"items":[]}')" "$(say '[]')" "$(say '{"items":[]}')" "$(say '{"items":[{"part":"valve","quote":"the valve is late"}]}')"
  run batch "orders and delays" --file n1.txt --file long.log --piece-bytes 300
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^r1\ done\ .*\ tool_calls=0\ files=2\ pieces=([0-9]+)\ failed_pieces=0\ items=2\ bad_quotes=0$ ]]
  [ "$(chat_count)" = "${BASH_REMATCH[1]}" ]
  [ "${BASH_REMATCH[1]}" -ge 5 ]
  [ "$(wc -l <<<"$output")" -eq 1 ]
  jq -e '[.[] | .file] == ["n1.txt","long.log"]' "$(result_of)"
  chats | jq -se '.[0].messages[0].content | contains("orders and delays") and contains("order K-1 of hinge")'
  chats | jq -se 'all(.[]; .think == false and (.messages[0] | has("images") | not))'
}

@test "batch: a quote not in its file, an item without one, a broken or cut-off piece and a wrong count fail the job" {
  printf 'the pump is late\n' >"$BATS_TEST_TMPDIR/work/a.txt"
  cp "$BATS_TEST_TMPDIR/work/a.txt" "$BATS_TEST_TMPDIR/work/b.txt"
  replies "$(say '{"items":[{"quote":"the pump is late"},{"quote":"the pump exploded"},{"part":"pump"}]}')" "$(say 'no JSON')"
  run batch "delays" --file '*.txt' --expect 2
  [ "$status" -eq 7 ]
  [[ "$output" == *"failed_pieces=1 items=1 bad_quotes=2 missing_pieces=2 rejected="*" reason=check-piece:1-of-2-failed,number-2;check-quote:1-of-3-items-not-found,number-2;check-no-quote:1-of-3-items,number-3;check-count"* ]]
  jq -e '[.[].quote] == ["the pump is late"]' "$(result_of)"   # only what passed is the result
  jq -e 'length == 2' "$(rejected_of)"                         # the rest lies beside it, for a look
  score | grep -Eq '^local +batch +0 +1 +0$'
  replies '{"done_reason":"length"}' '{"prompt_eval_count":65530}'
  run batch "delays" --file '*.txt'
  [ "$status" -eq 7 ]; [[ "$output" == *"failed_pieces=2 items=0"*"check-piece:2-of-2-failed"* ]]
}

@test "batch: a quote that is no text, half a surrogate and the model's own file key do not pass or crash" {
  printf 'the pump is late\n' >"$BATS_TEST_TMPDIR/work/a.txt"
  replies "$(say '{"items":[{"quote":5},{"quote":["the pump",true]},{"quote":"gone"},{"quote":"the pump is late","file":"/var/x.cfg","source":"mail","note":"\ud83d"}]}')"
  run batch "x" --file a.txt
  [ "$status" -eq 7 ]
  [[ "$output" == *"items=1 bad_quotes=3"*"reason=check-quote:3-of-4-items-not-found,number-1,2,3"* ]]
  jq -e '.[0] | .file == "a.txt" and .file_in_text == "/var/x.cfg" and .source_in_text == "mail" and .note == "?"' "$(result_of)"
}

# ---- a batch keeps its good part (T20261226-246737) ----

rejected_of() { sed -n 's/.* rejected=\([^ ]*\).*/\1/p' <<<"$output"; }
# ten one-line files, f01.txt to f10.txt
ten_files() { local n; for n in 01 02 03 04 05 06 07 08 09 10; do echo "pump $n is late" >"$BATS_TEST_TMPDIR/work/f$n.txt"; done; }
# found NN...: one reply per number, an item whose quote stands in that file
found() { local n; for n in "$@"; do say "{\"items\":[{\"quote\":\"pump $n is late\"}]}"; done; }

@test "batch: 9 of 10 pieces and items good is a partial success: exit 0, good items only, the rest beside it, card good" {
  ten_files
  local all
  mapfile -t all < <(found 02 03; say 'no JSON'; found 05 06 07 08 09 10)
  replies "$(say '{"items":[{"quote":"pump 01 is late"},{"quote":"pump 01 exploded"}]}')" "${all[@]}"
  run batch "delays" --file '*.txt'
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^r1\ done\ .*pieces=10\ failed_pieces=1\ items=9\ bad_quotes=1\ partial\ missing_pieces=4\ rejected=[^\ ]+$ ]]
  jq -e 'length == 9 and all(.[]; .quote | endswith("is late"))' "$(result_of)"
  jq -e '[.[].quote] == ["pump 01 exploded"]' "$(rejected_of)"
  [ -n "$(find "$(rejected_of)" -perm 600)" ]
  [ "$(chat_count)" = 10 ]   # a piece of one line has no halves: it is not asked again
  record | jq -e '.state == "done" and .reason == null'
  score | grep -Eq '^local +batch +1 +0 +0$'
}

@test "batch: two of ten pieces unread, or two of ten items false, is below the line: exit 7, card redone" {
  ten_files
  local all
  mapfile -t all < <(found 01 02; say 'no JSON'; say 'no JSON'; found 05 06 07 08 09 10)
  replies "${all[@]}"
  run batch "delays" --file '*.txt'
  [ "$status" -eq 7 ]
  [[ "$output" == *"items=8 bad_quotes=0 missing_pieces=3,4 reason=check-piece:2-of-10-failed,number-3,4"* ]]
  [[ "$output" != *partial* ]]
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  rm "$BATS_TEST_TMPDIR/ollama/chats"
  mapfile -t all < <(found 02 03 04 05 06 07 08 09)
  replies "$(say '{"items":[{"quote":"nothing"}]}')" "${all[@]}" "$(say '{"items":[{"part":"pump"}]}')"
  run batch "delays" --file '*.txt'
  [ "$status" -eq 7 ]
  [[ "$output" == *"items=8 bad_quotes=2 rejected="*"reason=check-quote:1-of-10-items-not-found,number-1;check-no-quote:1-of-10-items,number-10"* ]]
  score | grep -Eq '^local +batch +0 +1 +0$'
}

@test "batch: a piece whose reply cannot be read is asked once, in two halves" {
  printf 'the pump is late\nthe valve is late\n' >"$BATS_TEST_TMPDIR/work/a.txt"
  local pump valve
  pump=$(say '{"items":[{"quote":"the pump is late"}]}') valve=$(say '{"items":[{"quote":"the valve is late"}]}')
  replies '{"done_reason":"length"}' "$pump" "$valve"
  run batch "delays" --file a.txt
  [ "$status" -eq 0 ]
  [[ "$output" == *"pieces=1 failed_pieces=0 items=2 bad_quotes=0"* && "$output" != *partial* ]]
  [ "$(chat_count)" = 3 ]
  chats | sed -n 2p | jq -e '.messages[0].content | contains("pump") and (contains("valve") | not)'
  chats | sed -n 3p | jq -e '.messages[0].content | contains("valve") and (contains("pump") | not)'
  rm "$BATS_TEST_TMPDIR/ollama/chats"
  replies "$(say '{"items":[{"quote":"the "pump" is late"}]}')" "$(say 'no JSON')" "$valve"
  run batch "delays" --file a.txt
  [ "$status" -eq 7 ]   # one piece of one is not read in full; what the other half gave stays
  [[ "$output" == *"failed_pieces=1 items=1"*"missing_pieces=1 reason=check-piece:1-of-1-failed,number-1"* ]]
  [ "$(chat_count)" = 3 ]   # halves are not cut again
  jq -e '[.[].quote] == ["the valve is late"]' "$(result_of)"
}

@test "batch: a tab copied into a quote as it is does not make the reply unreadable" {
  printf 'pump\tlate\n' >"$BATS_TEST_TMPDIR/work/a.txt"
  replies "$(say "$(printf '{"items":[{"quote":"pump\tlate"}]}')")"
  run batch "delays" --file a.txt
  [ "$status" -eq 0 ]; [[ "$output" == *"failed_pieces=0 items=1 bad_quotes=0"* ]]
}

@test "batch: --only asks the numbered pieces again and nothing else" {
  ten_files
  refused 2 "--only goes with --kind batch" --only 1
  replies "$(say '{"items":[{"quote":"pump 04 is late"}]}')" "$(say '{"items":[{"quote":"pump 07 is late"}]}')"
  run batch "delays" --file '*.txt' --only 7,4
  [ "$status" -eq 0 ]
  [[ "$output" == *"files=2 pieces=2 failed_pieces=0 items=2 bad_quotes=0"* ]]
  [ "$(chat_count)" = 2 ]
  jq -e '[.[].file] == ["f04.txt","f07.txt"]' "$(result_of)"
  replies "$(say 'no JSON')"
  run batch "delays" --file '*.txt' --only 7
  [ "$status" -eq 7 ]; [[ "$output" == *"missing_pieces=7 reason=check-piece:1-of-1-failed,number-7"* ]]
  run batch "x" --file '*.txt' --only 11;  [ "$status" -eq 2 ]; [[ "$output" == *"--only"* ]]
  run batch "x" --file '*.txt' --only 1,x; [ "$status" -eq 2 ]; [[ "$output" == *"--only"* ]]
}

@test "a reader's verdict replaces the automatic card and turns a switched-off kind on again" {
  echo 'the pump is late' >"$BATS_TEST_TMPDIR/work/a.txt"
  replies "$(say 'no JSON')"
  local n
  for n in 1 2 3; do run batch "x" --file a.txt; [ "$status" -eq 7 ]; done
  run job on batch; [ "$status" -eq 10 ]; [[ "$output" == *"TELL THE OWNER"* ]]
  bash "$LEDGER" checks card 1 --lane local --kind batch --verdict good
  score | grep -Eq '^local +batch +1 +2 +0$'
  run job on batch; [ "$status" -eq 0 ]; [ "$output" = "batch: on" ]
  bash "$LEDGER" checks card 1 --lane local --kind batch --verdict unmarked
  score | grep -Eq '^local +batch +1 +2 +0$'
  bash "$LEDGER" checks card 1 --lane local --kind batch --verdict redone   # the reader changes his mind
  run job on batch; [ "$status" -eq 10 ]; [[ "$output" == *"TELL THE OWNER"* ]]   # switched off again: told again
  bash "$LEDGER" checks card 1 --lane local --kind batch --verdict good     # a reader's redone stays
  score | grep -Eq '^local +batch +0 +3 +0$'
}

@test "batch: a run that found nothing checked no quote, so its card stays unmarked" {
  echo 'the pump is late' >"$BATS_TEST_TMPDIR/work/a.txt"
  replies "$(say '{"items":[]}')"
  run batch "x" --file a.txt
  [ "$status" -eq 0 ]
  score | grep -Eq '^local +batch +0 +0 +1$'
}

@test "batch: a changed check file is redone over the launcher's good; after a passing run a tidied one is not" {
  echo 'the pump is late' >"$BATS_TEST_TMPDIR/work/a.txt"
  replies "$(say '{"items":[{"quote":"the pump is late"}]}')"
  echo '{"kind":"batch","checks":[{"id":"q","must":"every quote stands in its file","quotes":true}]}' >"$BATS_TEST_TMPDIR/c.json"
  local n
  for n in 1 2; do
    run job run --kind batch --dir "$BATS_TEST_TMPDIR/work" --file a.txt --checks "$BATS_TEST_TMPDIR/c.json" <<<"delays"
    [ "$status" -eq 0 ]
  done
  local accept="$REPO_ROOT/agent-pairing/scripts/acceptance.py"
  run python3 "$accept" run --ledger "$CCXP_LEDGER_FILE" --job 2 --dir "$BATS_TEST_TMPDIR/work" \
    --result "$(ls "$CCXP_LOCAL_DIR"/results/*.txt | head -1)"
  [ "$status" -eq 0 ]
  echo ' ' >>"$BATS_TEST_TMPDIR/c.json"
  for n in 1 2; do run python3 "$accept" run --ledger "$CCXP_LEDGER_FILE" --job "$n" --dir "$BATS_TEST_TMPDIR/work"; done
  score | grep -Eq '^local +batch +1 +1 +0$'
}

@test "batch: --only is read against the pieces of the context the model is held with" {
  local i
  for i in $(seq 1 60); do echo "filler line $i of a long text of many lines"; done >"$BATS_TEST_TMPDIR/work/long.log"
  loaded 4096
  replies "$(say '{"items":[]}')"
  run batch "x" --file long.log
  [ "$status" -eq 0 ]
  local pieces; pieces=$(sed -n 's/.* pieces=\([0-9]*\) .*/\1/p' <<<"$output")
  [ "$pieces" -ge 2 ]   # a context of 4096 cuts 2,048 bytes; the configured one would give 1 piece
  run batch "x" --file long.log --only "$pieces"
  [ "$status" -eq 0 ]; [[ "$output" == *"pieces=1 "* ]]
}

@test "a passing check file does not replace the launcher's redone; only a reader does" {
  echo 'the pump is late' >"$BATS_TEST_TMPDIR/work/a.txt"
  replies "$(say '{"items":[{"quote":"gone"}]}')"
  echo '{"kind":"batch","checks":[{"id":"q","must":"every quote stands in its file","quotes":true}]}' >"$BATS_TEST_TMPDIR/c.json"
  run job run --kind batch --dir "$BATS_TEST_TMPDIR/work" --file a.txt --checks "$BATS_TEST_TMPDIR/c.json" <<<"delays"
  [ "$status" -eq 7 ]
  run bash "$LEDGER" checks show 1
  python3 "$REPO_ROOT/agent-pairing/scripts/acceptance.py" run --ledger "$CCXP_LEDGER_FILE" --job 1 \
    --dir "$BATS_TEST_TMPDIR/work" --result "$(ls "$CCXP_LOCAL_DIR"/results/*[0-9].txt)" || true
  score | grep -Eq '^local +batch +0 +1 +0$'
}

@test "batch: a server that gives nothing is exit 6 and not held against the model; one file is at most 2 MB" {
  replies '{"status":500}'
  run batch "x" --file app.py
  [ "$status" -eq 6 ]; [[ "$output" == *"reason=no-answer"* ]]
  score | grep -Eq '^local +batch +0 +0 +1$'
  head -c 2000001 /dev/zero | tr '\0' a >"$BATS_TEST_TMPDIR/work/big.txt"
  run batch "x" --file big.txt
  [ "$status" -eq 2 ]; [[ "$output" == *"larger than 2000000 bytes"* ]]
}

@test "batch: no answer three times in a row stops the job; memory pressure during it stops it and is not held against the model" {
  local i
  for i in 1 2 3 4 5; do echo "file $i" >"$BATS_TEST_TMPDIR/work/$i.txt"; done
  replies '{"status":500}'
  run batch "x" --file '*.txt'
  [ "$status" -eq 6 ]; [[ "$output" == *"failed_pieces=5"*"reason=no-answer"* ]]
  [ "$(chat_count)" = 3 ]
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state3"
  rm "$BATS_TEST_TMPDIR/ollama/chats"
  replies "$(say '{"items":[]}')" "$(say '{"items":[]}')" '{"status":500}'
  run batch "x" --file '*.txt'   # the last three get nothing: the same exit
  [ "$status" -eq 6 ]; [[ "$output" == *"failed_pieces=3"*"reason=no-answer"* ]]
  score | grep -Eq '^local +batch +0 +0 +1$'
  rm "$BATS_TEST_TMPDIR/ollama/chats"
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  replies "$(say '{"items":[]}')"
  echo 2 >"$BATS_TEST_TMPDIR/ollama/pressure_after"
  run batch "x" --file '*.txt'
  [ "$status" -eq 9 ]; [[ "$output" == *"reason=memory"* ]]
  [ "$(chat_count)" = 1 ]
  score | grep -Eq '^local +batch +0 +0 +1$'
}

# ---- the model's memory during a long run (T20261227-136118) ----

GB=1073741824
# grows BYTES-AT-LOAD BYTES-PER-REQUEST; files N: that many one-line files, so a batch of N requests
grows() { echo "$1" >"$BATS_TEST_TMPDIR/ollama/load_size"; echo "$2" >"$BATS_TEST_TMPDIR/ollama/grow"; }
files() { local i; for ((i = 10; i < 10 + $1; i++)); do echo "line of file $i" >"$BATS_TEST_TMPDIR/work/$i.txt"; done; replies "$(say '{"items":[]}')"; }
keeps() { loads | jq -sc 'map(.keep_alive)'; }

@test "batch: the lane's own model grown past its limit is unloaded, loaded again and the run goes on" {
  files 25; grows $((25 * GB)) $((3 * GB))
  run batch "x" --file '*.txt'
  [ "$status" -eq 0 ] && [[ "$output" == *"pieces=25 failed_pieces=0 "*" unloads=2"* ]]
  [ "$(chat_count)" = 25 ]
  [ "$(keeps)" = '[60,0,60,0,60]' ]                                   # before request 11 and before request 21
}

@test "picture: the same watch between pictures; under the limit nothing is unloaded, and the limit is a config key" {
  sees; png a.png one; replies "$(say '{"answer":"yes"}')"
  grows $((25 * GB)) "$GB"
  local q; q=$(printf 'question %s?\n' {1..12})
  run picture "$q" --file a.png
  [ "$status" -eq 0 ] && [[ "$output" != *unloads=* ]]                 # 35 GB after ten requests: under 25 + 21
  [ "$(keeps)" = '[60]' ]
  echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  config '.grow_gb = 5'
  run picture "$q" --file a.png
  [ "$status" -eq 0 ] && [[ "$output" == *" unloads=1"* ]]
  config '.grow_gb = 0'
  run picture "$q" --file a.png
  [ "$status" -eq 2 ] && [[ "$output" == *"grow_gb"* ]]
}

@test "a model the lane did not load is never unloaded, however large" {
  files 12
  jq -nc --argjson s $((90 * GB)) '{models: [{name: "stub:1b", size: $s, context_length: 65536, expires_at: "2099-01-01T00:00:00Z"}]}' \
    >"$BATS_TEST_TMPDIR/ollama/ps.json"
  run batch "x" --file '*.txt'
  [ "$status" -eq 0 ] && [[ "$output" != *unloads=* ]]
  [ -z "$(loads)" ]
}

@test "a model the lane loaded stays its own for the next job, until another program uses it" {
  files 2; grows $((25 * GB)) 0
  run batch "x" --file '*.txt'; [ "$status" -eq 0 ]
  jq -c --argjson s $((60 * GB)) '.models[0].size = $s' "$BATS_TEST_TMPDIR/ollama/ps.json" >"$BATS_TEST_TMPDIR/grown"
  cp "$BATS_TEST_TMPDIR/grown" "$BATS_TEST_TMPDIR/ollama/ps.json"
  run batch "x" --file '*.txt'                                        # a short run sees it at its first request
  [ "$status" -eq 0 ] && [[ "$output" == *" unloads=1"* ]]
  [ "$(keeps)" = '[60,0,60]' ]
  # another program's request moves the time it leaves memory: no longer the lane's
  jq -c '.models[0].expires_at = "2099-01-01T00:05:00Z"' "$BATS_TEST_TMPDIR/grown" >"$BATS_TEST_TMPDIR/ollama/ps.json"
  run batch "x" --file '*.txt'
  [ "$status" -eq 0 ] && [[ "$output" != *unloads=* ]]
  [ "$(keeps)" = '[60,0,60]' ]
}

@test "batch: no memory for the model after the unload stops the run as not now, not held against the model" {
  files 12; grows $((25 * GB)) $((3 * GB))
  memory 1; cp "$BATS_TEST_TMPDIR/bin/pages" "$BATS_TEST_TMPDIR/ollama/pages_after_unload"; memory 100
  run batch "x" --file '*.txt'
  [ "$status" -eq 9 ] && [[ "$output" == *"reason=memory"* ]]
  [ "$(chat_count)" = 10 ]
  [ "$(keeps)" = '[60,0]' ]
  score | grep -Eq '^local +batch +0 +0 +1$'
}

@test "batch: refused for binary, too many pieces and a piece size out of range; a loaded model keeps its longer stay" {
  printf 'a\0b' >"$BATS_TEST_TMPDIR/work/bin.txt"
  run batch "x" --file bin.txt; [ "$status" -eq 2 ]; [[ "$output" == *"text files only"* ]]
  run batch "x" --file app.py --piece-bytes 5; [ "$status" -eq 2 ]; [[ "$output" == *"--piece-bytes is from"* ]]
  python3 -c 'print("x" * 199 + "\n" * 1, end="")' >"$BATS_TEST_TMPDIR/one"
  for _ in $(seq 1 201); do cat "$BATS_TEST_TMPDIR/one"; done >"$BATS_TEST_TMPDIR/work/big.txt"
  run batch "x" --file big.txt --piece-bytes 200; [ "$status" -eq 2 ]; [[ "$output" == *"1 to 200 pieces"* ]]
  [ ! -e "$CCXP_LOCAL_DIR/jobs" ]
  loaded 8192
  replies "$(say '{"items":[]}')"
  run batch "x" --file app.py
  [ "$status" -eq 0 ]
  chats | jq -e '.keep_alive == -1 and .options.num_ctx == 8192 and .options.num_predict == 4096'
}

@test "batch: acceptance checks run on the joined result and mark the scorecard good" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  printf 'the pump is late\n' >"$BATS_TEST_TMPDIR/work/a.txt"
  replies "$(say '{"items":[{"quote":"the pump is late"}]}')"
  echo '{"kind":"batch","checks":[{"id":"q","must":"every quote stands in its file","quotes":true}]}' >"$BATS_TEST_TMPDIR/c.json"
  run job run --kind batch --dir "$BATS_TEST_TMPDIR/work" --file a.txt --checks "$BATS_TEST_TMPDIR/c.json" <<<"delays"
  [ "$status" -eq 0 ]
  local result n
  result=$(result_of); n=$(sed -n 's/^r\([0-9]*\) done.*/\1/p' <<<"$output")
  run bash "$REPO_ROOT/agent-pairing/scripts/verify-delivery.sh" --accept-only --job "$n" --dir "$BATS_TEST_TMPDIR/work" "$result"
  [ "$status" -eq 0 ]
  score | grep -Eq '^local +batch +1 +0 +0$'
}

@test "the trial set is drawn by script, the same every time, and scores a right and a wrong answer" {
  local t="$REPO_ROOT/agent-pairing/evals/local-lane/trial.py" d="$BATS_TEST_TMPDIR/set"
  python3 "$t" texts "$d"
  [ "$(ls "$d/files" | wc -l | tr -d ' ')" = 12 ]
  jq -e '(.files | length) == 12 and (.long | length) == 14' "$d/texts-labels.json"
  jq -c '.long[0:13] + [{part: "nothing", days: "1"}]' "$d/texts-labels.json" >"$d/result.json"
  run python3 "$t" score-batch "$d" long "$d/result.json"
  [[ "$output" == "batch long: 13 of 14 expected items right, 14 items returned"* ]]
  [[ "$output" == *"wrong: nothing 1"* ]]
}

@test "--for: the checks run on the answer and the try is written for the Claude job; a lane that is down counts, a usage error does not" {
  printf '{"kind":"lookup","dir":"%s","checks":[{"id":"a","must":"names the line","run":["grep","-q","app.py:2","{result}"]}]}\n' "$T/work" >"$T/checks.json"
  run_checked() { echo where | python3 "$T/harness.py" "$JOB" "$T/bin/sandbox-exec" run --for "$1" --kind lookup --dir "$T/work" "${@:2}"; }
  run run_checked 41
  [ "$status" -eq 2 ] && [[ "$output" == *"--for needs --checks"* ]]
  [ ! -e "$T/ledger.json.tries/41.json" ]
  answer 'It is in nowhere.py:9'
  run run_checked 41 --checks "$T/checks.json"
  [ "$(jq -r '.state + " " + .kind' "$T/ledger.json.tries/41.json")" = "failed lookup" ]
  [[ "$output" == *"try for r41: failed"* ]]
  run python3 "$REPO_ROOT/agent-pairing/scripts/acceptance.py" score
  grep -q '^local    route              0       1         0$' <<<"$output"   # the gate's own card: a failed try is redone
  answer 'The handler is in app.py:2'
  run run_checked 43 --checks "$T/checks.json"
  [ "$status" -eq 0 ]
  [[ "$(jq -r .state "$T/ledger.json.tries/43.json")" =~ ^(passed|unclear)$ ]]   # unclear: a runner with no fence for the run check
  [[ "$output" == *"acceptance:"* ]]
  kill "$STUB_PID"
  run run_checked 42 --checks "$T/checks.json"
  [ "$status" -ne 0 ]
  [ "$(jq -r .state "$T/ledger.json.tries/42.json")" = unavailable ]
}

@test "--for: a step the lane refuses over its files is written as refused; a mistake in the command is not written" {
  printf 'a\0b' >"$BATS_TEST_TMPDIR/work/bin.dat"
  printf '{"kind":"batch","dir":"%s","checks":[{"id":"a","must":"holds a list","run":["grep","-q","quote","{result}"]}]}\n' "$T/work" >"$T/checks.json"
  run job run --kind batch --dir "$BATS_TEST_TMPDIR/work" --file bin.dat --checks "$BATS_TEST_TMPDIR/checks.json" --for 41 <<<"names"
  [ "$status" -eq 2 ] && [[ "$output" == *"text files only"* && "$output" == *"try for r41: refused"* ]]
  jq -e '.state == "refused" and .kind == "batch" and .why == "file"' "$CCXP_LEDGER_FILE.tries/41.json"
  run job run --kind batch --dir "$BATS_TEST_TMPDIR/work" --checks "$BATS_TEST_TMPDIR/checks.json" --for 42 <<<"names"
  [ "$status" -eq 2 ] && [ ! -e "$CCXP_LEDGER_FILE.tries/42.json" ]
  local name
  for name in 'no-such-*.txt' typo.txt ../checks.json; do                # a mistyped name is the caller's mistake
    run job run --kind batch --dir "$BATS_TEST_TMPDIR/work" --file "$name" --checks "$BATS_TEST_TMPDIR/checks.json" --for 42 <<<"names"
    [ "$status" -eq 2 ] && [ ! -e "$CCXP_LEDGER_FILE.tries/42.json" ]
  done
}

@test "--for: a second model that is not configured, or a mistyped kind, is not written as a try" {
  printf '{"kind":"lookup","dir":"%s","checks":[{"id":"q","must":"quotes stand","quotes":true}]}\n' "$T/work" >"$T/checks.json"
  run job run --kind lookup --dir "$T/work" --checks "$T/checks.json" --for 41 --second <<<"where"
  [ "$status" -eq 2 ] && [ ! -e "$T/ledger.json.tries/41.json" ]
  run job run --kind lookupp --dir "$T/work" --checks "$T/checks.json" --for 41 <<<"where"
  [ "$status" -eq 2 ] && [ ! -e "$T/ledger.json.tries/41.json" ]
}

@test "--for: a class the config leaves out is the lane's fault and counts as a try, so the job can start" {
  config '.kinds = {"lookup": {"check": "file-line"}}'
  printf '{"kind":"extract","dir":"%s","checks":[{"id":"q","must":"quotes stand","quotes":true}]}\n' "$T/work" >"$T/checks.json"
  run job run --kind extract --dir "$T/work" --checks "$T/checks.json" --expect 1 --for 41 <<<"facts"
  [ "$status" -eq 2 ]
  jq -e '.kinds.extract.state == "unavailable" and .why == "kind"' "$T/ledger.json.tries/41.json"
}

@test "--for: several steps are all kept; a later one takes no passed one away, and the gate's card stays good" {
  printf '{"kind":"extract","dir":"%s","checks":[{"id":"q","must":"quotes stand","quotes":true}]}\n' "$T/work" >"$T/checks.json"
  step() { job run --kind "$1" --dir "$T/work" --checks "$T/checks.json" --for 41 "${@:2}" <<<"asked"; }
  answer '[{"file":"app.py","quote":"two"}]'
  run step extract --expect 1
  [ "$status" -eq 0 ]
  answer 'It is in nowhere.py:9'
  run step lookup
  printf 'a\0b' >"$T/work/bin.dat"
  run step batch --file bin.dat
  answer '[{"file":"app.py","quote":"three"}]'
  run step extract --expect 1
  [ "$status" -eq 7 ]
  jq -e '[.kinds.extract.state, .kinds.lookup.state, .kinds.batch.state] == ["passed","failed","refused"]' "$T/ledger.json.tries/41.json"
  run python3 "$REPO_ROOT/agent-pairing/scripts/acceptance.py" score
  grep -q '^local    route              1       0         0$' <<<"$output"
}

@test "--for: a model that lacks its own num_ctx is a setup fault of the lane, not a busy lane" {
  tags '.models[0].details.format = "gguf"'; shown '.details.format = "gguf"'
  printf '{"kind":"lookup","dir":"%s","checks":[{"id":"q","must":"quotes stand","quotes":true}]}\n' "$T/work" >"$T/checks.json"
  run job run --kind lookup --dir "$T/work" --checks "$T/checks.json" --for 41 <<<"where"
  [ "$status" -eq 2 ]
  jq -e '.state == "unavailable" and .why == "num-ctx"' "$T/ledger.json.tries/41.json"
}

@test "--card-kind firstpass: its own card and record, and not counted as a job that went local" {
  printf 'not ok 1 the parser\n' >"$BATS_TEST_TMPDIR/work/out.txt"
  replies "$(say '{"items":[{"answer":"the parser","quote":"not ok 1 the parser"}]}')"
  run batch "what failed?" --file out.txt --card-kind firstpass
  [ "$status" -eq 0 ]
  [ "$(record | jq -r .kind)" = firstpass ]
  run score
  local card="${output%%Claude tokens*}"                  # the scorecard; the token report below it names every use
  [[ "$card" == *firstpass* && "$card" != *batch* ]]
  run python3 "$BATS_TEST_TMPDIR/harness.py" "$JOB" "$BATS_TEST_TMPDIR/bin/sandbox-exec" hud-jobs
  [[ "$output" == *'"done_today": 0'* && "$output" == *'"failed_today": 0'* ]]
}

@test "the routing gate's self-watch: 9 of 10 keeps it on, the tenth verdict that is the third redone switches it off" {
  cat >"$BATS_TEST_TMPDIR/watch.py" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("local_job", sys.argv[1])
job = importlib.util.module_from_spec(spec)
spec.loader.exec_module(job)
def cards(verdicts, start=0):
    for n, verdict in enumerate(verdicts, start):
        job.acceptance.mark("/x/ledger.json#route", n, "local", "route", verdict)
def off(kind):
    return job.switched_off(kind, "it", sys.stdout, need_setup=False)
for kind in ("route",):
    cards(["good"] * 8 + ["redone"] + ["good"])
    assert off(kind) is None, "9 of 10"
    job.reset_watch(kind)
    cards(["good"] * 7 + ["redone"] * 2, 100)
    assert off(kind) is None, "two redone of nine"
    cards(["redone"], 109)
    assert off(kind) == "under 9 of 10 good"
    assert off(kind) == "under 9 of 10 good"
    job.reset_watch(kind)
    assert off(kind) is None
PY
  run env CCXP_SCORECARD_DIR="$BATS_TEST_TMPDIR/cards" CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/watch" CCXP_LOCAL_CONFIG="$BATS_TEST_TMPDIR/none.json" \
    CCXP_ROUTE= python3 "$BATS_TEST_TMPDIR/watch.py" "$REPO_ROOT/agent-pairing/scripts/local-job.py"
  echo "$output"
  [ "$status" -eq 0 ]
  [ "$(grep -c 'TELL THE OWNER' <<<"$output")" -eq 1 ]
  [[ "$output" == *"on again: local-job.py reset route"* ]]
}

@test "measured: each use with and without the lane, \"not measured\" where there is no pair; checks score prints it" {
  unset CCXP_ROUTE CCXP_FIRSTPASS                         # test_helper switches them off
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/m" CCXP_LOCAL_CONFIG="$BATS_TEST_TMPDIR/m.json" CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/l.json"
  local tool="$REPO_ROOT/agent-pairing/scripts/local-job.py"
  run python3 "$tool" measured
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  echo '{}' >"$CCXP_LOCAL_CONFIG"
  mkdir -p "$CCXP_LOCAL_DIR" "$BATS_TEST_TMPDIR/cards"          # rows and cards nobody can read are skipped
  export CCXP_SCORECARD_DIR="$BATS_TEST_TMPDIR/cards"
  echo '[]' >"$CCXP_SCORECARD_DIR/bad.json"
  printf '\377\n{"use":"code","case":"inf","with":Infinity,"without":1}\n[]\n' >"$CCXP_LOCAL_DIR/measured.jsonl"
  python3 "$tool" measure --use code --case one --with 900 --without 2000 --with-verdict good --without-verdict good
  python3 "$tool" measure --use code --case two --with 50 --without 60
  python3 "$tool" measure --use code --case two --with 100 --without 70 --with-verdict redone
  run python3 "$tool" measure --use code --case "a title with words" --with 1 --without 1
  [ "$status" -eq 2 ]
  run bash "$REPO_ROOT/hud/scripts/ledger.sh" checks score
  [ "$status" -eq 0 ]
  [[ "$output" == *"code       on   2 case(s): with 1000, good 1 of 2 | without 2070, good 1 of 1"* ]]
  [[ "$output" == *"route      on   not measured"* && "$output" == *"firstpass  on   not measured"* ]]
}

# the memory gate every heavy local program asks first (T20261226-246737)
@test "room: yes when macOS reports no pressure and the amount and the reserve are free" {
  run job room 20
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == "room: ok, 100 GB free or reclaimable for the 20 GB asked and the 20 GB reserve" ]]
  memory 40
  run job room 20
  [ "$status" -eq 0 ]
  memory 30
  run job room 20
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: 30 GB of memory free or reclaimable, 40 GB needed (20 GB asked and 20 GB reserve)" ]]
  memory 100
  echo 2 >"$BATS_TEST_TMPDIR/bin/pressure"
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: macOS reports memory pressure (level 2)" ]]
  [ ! -e "$CCXP_LOCAL_DIR/jobs" ]
}

@test "room: no big job beside another big model: a program over 8 GB that looks like one, or a local job in a slot" {
  programs '4242  8192M-  WindowServer'              # 8 GB is not over 8 GB
  run job room 9
  [ "$status" -eq 0 ]
  programs '77    900M    zsh' '4243* 12G+    Python Helper' '4244  9000M   ollama'
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: Python Helper (pid 4243) holds 12 GB of memory; never two big local models at once" ]]
  programs '4244  9000M+  ollama'
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == *"ollama (pid 4244) holds 9 GB"* ]]
  programs '4242  1665M  WindowServer'
  hold 1
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: a local job is running; never two big local models at once" ]]
}

@test "room: an unreadable machine says no, and a size that is no positive number is a usage error" {
  echo 'top: cannot run' >"$BATS_TEST_TMPDIR/bin/programs"
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == *"the programs of this machine cannot be listed"* ]]
  : >"$BATS_TEST_TMPDIR/bin/pages"
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == *"the memory state of this machine cannot be read"* ]]
  local bad
  for bad in 0 -1 lots nan inf; do
    run job room "$bad"
    [ "$status" -eq 2 ] || { echo "$bad: $status $output"; false; }
  done
}

@test "room: a program name cut in the middle of a character, another room asking, a broken slot or config" {
  programs $'4245  100M  \xe4\xb8\xad\xe6\x96'          # top cuts names at 16 bytes
  run job room 9
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  mkdir -p "$CCXP_LOCAL_SLOT_DIR"
  : >"$CCXP_LOCAL_SLOT_DIR/slot-1.lock"
  exec 8<"$CCXP_LOCAL_SLOT_DIR/slot-1.lock"
  python3 -c 'import fcntl; fcntl.flock(8, fcntl.LOCK_SH)'        # a second room looking at the same moment
  run job room 9
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  exec 8<&-
  rm "$CCXP_LOCAL_SLOT_DIR/slot-1.lock"
  ln -s slot-1.lock "$CCXP_LOCAL_SLOT_DIR/slot-1.lock"           # a slot that cannot be opened is not a free one
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: the lane's job slots cannot be read" ]]
  rm "$CCXP_LOCAL_SLOT_DIR/slot-1.lock"
  echo '{' >"$CCXP_LOCAL_CONFIG"
  run job room 9
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: the local-lane config file cannot be read" ]]
}

# ---- a right answer is kept, and the note says what was dropped (T20261230-420751) ----

@test "extract: text around the one JSON value is dropped and the line says so; a bare answer says nothing" {
  local x="job run --kind extract --dir $BATS_TEST_TMPDIR/work --expect 1" text
  for text in $'Here is the array for the one file.\n[{"file":"app.py"}]' $'```json\n[{"file":"app.py"}]\n```' \
              $'[{"file":"app.py"}]\nThat is all.'; do
    answer "$text"
    run $x
    [ "$status" -eq 0 ] && [[ "$output" == *" dropped_text_around_json=1"* ]] || { echo "$text: $output"; return 1; }
    jq -e '. == [{"file":"app.py"}]' "$(result_of)"
  done
  answer '[{"file":"app.py"}]'
  run $x
  [ "$status" -eq 0 ] && [[ "$output" != *dropped_text* ]]
  # the other checks run on what was taken out
  answer 'Here: [{"file":"nope.py"}]'
  run $x
  [ "$status" -eq 7 ] && [[ "$output" == *" dropped_text_around_json=1"*"reason=check-file"* ]]
}

@test "extract: JSON that stands inside a string of the words around it is not taken" {
  local x="job run --kind extract --dir $BATS_TEST_TMPDIR/work --expect 1" text
  for text in 'The example "[{"file":"app.py"}]" is what I was asked for' "I cannot read it: '[{\"file\":\"app.py\"}]'" \
              'He wrote "see [{"file":"app.py"}] there" to me' '他说“格式是 [{"file":"app.py"}] ”' \
              '"[{\"file\":\"app.py\"}]"'; do
    answer "$text"
    run $x
    [ "$status" -eq 7 ] && [[ "$output" == *reason=check-not-json* ]] && [[ "$output" != *dropped_text* ]] || { echo "$text: $output"; return 1; }
  done
}

@test "batch: a reply with a sentence before its JSON is read, and the line says how many were; a picture answer is not" {
  ten_files
  replies "$(say 'Here is what I found. {"items":[{"quote":"pump 01 is late"}]}')" \
    "$(say $'{"items":[{"quote":"pump 02 is late"}]}\nDone.')" "$(found 03 04 05 06 07 08 09 10)"
  run batch "what is late" --file 'f*.txt'
  [ "$status" -eq 0 ] && [[ "$output" == *"failed_pieces=0 items=10 "*" dropped_text_around_json=2"* ]] || { echo "$output"; false; }
  [ "$(chat_count)" = 10 ]
  # a yes or no has no quote to check it against: words around it may take it back
  sees; png a.png one
  local text
  for text in 'The answer is not {"answer": "yes"}.' 'Looking at it: {"answer":"yes"}' '{"answer":"yes"} or {"answer":"no"}'; do
    replies "$(say "$text")"
    run picture "is it red?" --file a.png
    [ "$status" -eq 7 ] && [[ "$output" != *dropped_text* ]] || { echo "$text: $output"; false; }
  done
}

@test "batch: words around an empty list do not make a piece read" {
  echo "pump 01 is late" >"$BATS_TEST_TMPDIR/work/f.txt"
  replies "$(say 'I could not read it. The form would be {"items":[]}')"
  run batch "what is late" --file f.txt
  [ "$status" -eq 7 ] && [[ "$output" == *"failed_pieces=1 items=0 "* && "$output" != *dropped_text* ]] || { echo "$output"; false; }
}

@test "extract: a quote mark in the words before the JSON is not a string around it" {
  answer 'The 12" rack file: [{"file":"app.py"}]'
  run job run --kind extract --dir "$BATS_TEST_TMPDIR/work" --expect 1
  [ "$status" -eq 0 ] && [[ "$output" == *" dropped_text_around_json=1"* ]] || { echo "$output"; false; }
}

# ---- memory by the sum (T20261230-420751) ----

VZ=/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine

# proc PID PATH [ARGS]: a process the stub ps knows
proc() { printf '%5s %s\n' "$1" "$2" >>"$BATS_TEST_TMPDIR/bin/comms"; printf '%s\n' "$2 ${3:-}" >"$BATS_TEST_TMPDIR/bin/args_$1"; }

# lima NAME GB [TYPE]: a running lima (or colima) instance configured with that much memory
lima() {
  local d="$BATS_TEST_TMPDIR/bin/lima/$1"
  mkdir -p "$d"
  printf 'vmType: %s\ncpus: 4\nmemory: %s\n' "${3:-vz}" "$2GiB" >"$d/lima.yaml"
  echo "$STUB_PID" >"$d/ha.pid"
}

# vm HELD_GB: a Virtualization.framework machine that holds that much now
vm() { proc 900 "$VZ"; programs "900  ${1}G  com.apple.Virtua" '4242  1665M  WindowServer'; }

@test "room: a big virtual machine that already holds its memory does not refuse a job that fits" {
  lima colima 32
  vm 30
  memory 90
  run job room 20
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == "room: ok, 90 GB free or reclaimable for the 20 GB asked, the 20 GB reserve and 2 GB a virtual machine may still grow by" ]]
  # any other program over 8 GB: what it holds is gone from the free memory already, so only the sum counts
  programs '77  40G  Blender'
  rm -r "$BATS_TEST_TMPDIR/bin/lima/colima"; echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
  run job room 20
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "room: what a virtual machine may still grow by must fit too" {
  lima colima 32
  vm 2
  memory 60
  run job room 20
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: 60 GB of memory free or reclaimable, 70 GB needed (20 GB asked, 20 GB reserve and 30 GB a virtual machine may still grow by)" ]] || { echo "$output"; false; }
  memory 70
  run job room 20
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "room: a machine whose size cannot be read counts as half the Mac's memory; qemu and krunkit say their own" {
  vm 4                                                   # no lima instance: the size is not known
  memory 99
  run job room 20
  [ "$status" -eq 9 ] && [[ "$output" == *"100 GB needed (20 GB asked, 20 GB reserve and 60 GB a virtual machine may still grow by)"* ]] || { echo "$output"; false; }
  echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
  proc 901 /opt/homebrew/bin/qemu-system-aarch64 '-m 16384 -smp 4'
  proc 902 /opt/homebrew/bin/krunkit '--cpus 4 --memory 8192'
  proc 903 /usr/local/bin/qemu-system-x86_64 '-m size=8G,slots=2 -smp 2'
  programs '901  6G  qemu-system-aarc' '902  2G  krunkit'
  run job room 20
  [ "$status" -eq 0 ] && [[ "$output" == *"and 24 GB a virtual machine may still grow by" ]] || { echo "$output"; false; }
  # a lima instance on qemu is counted by its process, not twice
  lima q 16 qemu
  run job room 20
  [ "$status" -eq 0 ] && [[ "$output" == *"and 24 GB a virtual machine may still grow by" ]] || { echo "$output"; false; }
  # an instance that is not running counts for nothing
  lima off 64
  echo 999999999 >"$BATS_TEST_TMPDIR/bin/lima/off/ha.pid"
  run job room 20
  [[ "$output" == *"and 24 GB a virtual machine may still grow by" ]] || { echo "$output"; false; }
}

@test "room: two big local models never, whatever the sum says; a small ask beside an idle one goes by the sum" {
  memory 120
  jq -nc --argjson s $((25 * GB)) '{models: [{name: "big:1b", size: $s, context_length: 4096}]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  run job room 30
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: Ollama holds a model of 25 GB; never two big local models at once" ]] || { echo "$output"; false; }
  run job room 4
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  proc 77 /opt/comfy/venv/bin/python3.12 'main.py --listen 127.0.0.1'
  programs '77  24G  Python'
  run job room 30
  [ "$status" -eq 9 ]
  [[ "$output" == "local-job: not now: Python (pid 77) holds 24 GB of memory; never two big local models at once" ]] || { echo "$output"; false; }
  run job room 4
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  # a running local job, its model perhaps not loaded yet: nothing more, however small
  programs '4242  1665M  WindowServer'
  hold 1
  local gb
  for gb in 30 4; do
    run job room "$gb"
    [ "$status" -eq 9 ] && [[ "$output" == *"a local job is running; never two big local models at once" ]] || { echo "$output"; false; }
  done
}

@test "room: a reading that cannot be had says no: the machine's size, the process list, what Ollama holds" {
  : >"$BATS_TEST_TMPDIR/bin/memsize"
  vm 4
  run job room 20
  [ "$status" -eq 9 ] && [[ "$output" == *"the memory size of this machine cannot be read"* ]] || { echo "$output"; false; }
  echo junk >"$BATS_TEST_TMPDIR/bin/memsize"
  run job room 20
  [ "$status" -eq 9 ] || { echo "$output"; false; }
  echo $((128 * 1073741824)) >"$BATS_TEST_TMPDIR/bin/memsize"
  : >"$BATS_TEST_TMPDIR/bin/comms"
  run job room 20
  [ "$status" -eq 9 ] && [[ "$output" == *"the programs of this machine cannot be listed"* ]] || { echo "$output"; false; }
  echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
  echo junk >"$BATS_TEST_TMPDIR/ollama/ps.json"
  run job room 20
  [ "$status" -eq 9 ] && [[ "$output" == *"what Ollama holds cannot be read"* ]] || { echo "$output"; false; }
  # no Ollama at all is no model
  kill "$STUB_PID"; wait "$STUB_PID" 2>/dev/null || true
  run job room 20
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "run: the same rule: a virtual machine's growth must fit, and another big model program refuses" {
  lima colima 32
  vm 2
  memory 59                                              # model 10, reserve 20, growth 30
  refused 9 "59 GB of memory free or reclaimable, the job needs 60 GB (model, reserve and 30 GB a virtual machine may still grow by)"
  memory 60
  run lookup; [ "$status" -eq 0 ] || { echo "$output"; false; }
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  rm "$BATS_TEST_TMPDIR/bin/seen-args" "$CCXP_LEDGER_FILE"
  echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
  proc 77 /opt/comfy/venv/bin/python 'main.py'
  programs '77  24G  Python' '900  30G  com.apple.Virtua'
  refused 9 "Python (pid 77) holds 24 GB of memory; never two big local models at once"
  : >"$BATS_TEST_TMPDIR/bin/comms"
  refused 9 "the programs of this machine cannot be listed"
}

# ---- the guard while a job runs (T20261230-420751) ----

# during SNIPPET: what the stub claude runs when the session starts; it then sleeps
during() { printf '%s\n' "$1" >"$BATS_TEST_TMPDIR/bin/during"; echo "${2:-20}" >"$BATS_TEST_TMPDIR/bin/sleep"; }

@test "guard: memory that gets tight half way ends our session with exit 9 and unloads the model the lane loaded" {
  local what
  for what in 'echo 2 >"$d/pressure"' 'printf "Mach Virtual Memory Statistics: (page size of 16384 bytes)\nPages free: 1.\nPages inactive: 1.\nPages purgeable: 1.\n" >"$d/pages"' ': >"$d/pages"'; do
    echo 1 >"$BATS_TEST_TMPDIR/bin/pressure"; memory 100
    rm -rf "$CCXP_LOCAL_DIR" "$BATS_TEST_TMPDIR/ollama/loads"
    echo '{"models":[]}' >"$BATS_TEST_TMPDIR/ollama/ps.json"
    during "$what"
    SECONDS=0
    run lookup
    [ "$status" -eq 9 ] || { echo "$what: $status $output"; false; }
    [ "$SECONDS" -lt 15 ]
    [[ "$output" == *"failed reason=memory"* && "$output" == *"local-job: not now: memory got tight during the run ("* ]] || { echo "$output"; false; }
    record | jq -e '.state == "failed" and .reason == "memory"'
    [ "$(keeps)" = '[60,0]' ]
  done
  run bash "$LEDGER" checks score
  [[ "$output" != *"local   lookup"* ]] || { echo "$output"; false; }   # memory is not the model's fault
}

@test "guard: a model the lane did not load is left in memory; with the guard off the run goes to its end" {
  loaded 65536
  during 'echo 2 >"$d/pressure"'
  run lookup
  [ "$status" -eq 9 ] || { echo "$output"; false; }
  [ -z "$(loads)" ]
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  echo 1 >"$BATS_TEST_TMPDIR/bin/pressure"
  config '.memory_guard = false'
  during 'echo 2 >"$d/pressure"' 1
  run lookup
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  config '.memory_guard = "no"'
  run lookup
  [ "$status" -eq 2 ] && [[ "$output" == *memory_guard* ]] || { echo "$output"; false; }
}

@test "guard: free memory that runs out half way stops a batch; the finished pieces are kept and the model goes" {
  ten_files
  replies "$(found 01 02 03 04 05 06 07 08 09 10)"
  memory 9; cp "$BATS_TEST_TMPDIR/bin/pages" "$BATS_TEST_TMPDIR/ollama/pages_after"; memory 100
  run batch "what is late" --file 'f*.txt'
  [ "$status" -eq 9 ] || { echo "$output"; false; }
  [[ "$output" == *"items=1 "*"missing_pieces=2,3,4,5,6,7,8,9,10"*"reason=memory"* ]] || { echo "$output"; false; }
  [[ "$output" == *"local-job: not now: memory got tight during the run (only 9 GB of memory free or reclaimable, below 10 GB, half the reserve)"* ]] || { echo "$output"; false; }
  jq -e '. == [{"quote":"pump 01 is late","file":"f01.txt"}]' "$(result_of)"
  [ "$(chat_count)" = 1 ]
  [ "$(keeps)" = '[60,0]' ]
}

@test "guard: a long question reaches a session that reads it late, though the guard looked in between" {
  printf 'sleep 1\n' >"$BATS_TEST_TMPDIR/bin/before"
  head -c 300000 /dev/zero | tr '\0' 'q' >"$BATS_TEST_TMPDIR/long"
  run python3 "$BATS_TEST_TMPDIR/harness.py" "$JOB" "$BATS_TEST_TMPDIR/bin/sandbox-exec" run --kind lookup \
    --dir "$BATS_TEST_TMPDIR/work" --no-checks test --timeout 8 <"$BATS_TEST_TMPDIR/long"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$(wc -c <"$BATS_TEST_TMPDIR/bin/seen-prompt")" -gt 300000 ]
}

@test "a big program is taken for a model by what it runs from, not by a word in its command line" {
  memory 100
  proc 77 "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" '--enable-features=Whisper,llama'
  programs '77  12G  Google Chrome'
  run job room 30
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

@test "run: Ollama's own model runner is not a second model, a llama-server of its own is" {
  memory 100
  loaded 65536
  proc 88 /Applications/Ollama.app/Contents/Resources/llama-server
  programs '88  24G  llama-server'
  run lookup
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
  proc 88 /opt/homebrew/bin/llama-server
  export CCXP_LOCAL_DIR="$BATS_TEST_TMPDIR/state2"
  rm "$BATS_TEST_TMPDIR/bin/seen-args" "$CCXP_LEDGER_FILE"
  refused 9 "llama-server (pid 88) holds 24 GB of memory; never two big local models at once"
}

@test "room: the machines of OrbStack, Docker VMM and UTM are counted; a krunkit one under lima once; a size in parts" {
  memory 100
  local path
  for path in '/Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper.app/Contents/MacOS/OrbStack Helper' \
              /Applications/Docker.app/Contents/MacOS/com.docker.krun /Applications/UTM.app/Contents/XPCServices/QEMULauncher.app/Contents/MacOS/QEMULauncher; do
    echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
    proc 910 "$path"
    programs '910  4G  vm'
    run job room 30
    [ "$status" -eq 9 ] && [[ "$output" == *"and 60 GB a virtual machine may still grow by)" ]] || { echo "$path: $output"; false; }
  done
  # OrbStack runs one program name for its machine and for its helpers: together they are one machine
  local helper='/Applications/OrbStack.app/Contents/Frameworks/OrbStack Helper.app/Contents/MacOS/OrbStack Helper'
  echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
  proc 910 "$helper"; proc 913 "$helper"; proc 914 "$helper"
  programs '910  4G  vm' '913  20M  ssh' '914  20M  ssh'
  run job room 30
  [[ "$output" == *"and 60 GB a virtual machine may still grow by)" ]] || { echo "$output"; false; }
  echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
  proc 911 /opt/homebrew/bin/krunkit '--memory 32768'
  programs '911  2G  krunkit'
  lima k 32 krunkit
  run job room 20
  [[ "$output" == *"and 30 GB a virtual machine may still grow by" ]] || { echo "$output"; false; }
  # an instance that names no type, running on qemu: its process already says its size
  rm -r "$BATS_TEST_TMPDIR/bin/lima/k"; lima n 32 null; echo "$STUB_PID" >"$BATS_TEST_TMPDIR/bin/lima/n/qemu.pid"
  run job room 20
  [[ "$output" == *"and 30 GB a virtual machine may still grow by" ]] || { echo "$output"; false; }
  rm -r "$BATS_TEST_TMPDIR/bin/lima/n"
  echo '    1 /sbin/launchd' >"$BATS_TEST_TMPDIR/bin/comms"
  proc 912 /opt/homebrew/bin/qemu-system-aarch64 '-m 1.5G'
  programs '912  512M  qemu-system-aarc'
  run job room 20
  [[ "$output" == *"and 1 GB a virtual machine may still grow by" ]] || { echo "$output"; false; }
}
