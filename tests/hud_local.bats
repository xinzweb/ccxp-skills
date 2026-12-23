#!/usr/bin/env bats
# Tests for the HUD's local-lane data (T20261223-305198): hud/scripts/hud-local.sh and the `local` key of hud-data.sh.
# A stub Ollama on loopback, stub sysctl through a harness: no model, no network. The band cell and the details row are
# tested in hud/pure.test.ts.

load test_helper
LOCAL="$REPO_ROOT/hud/scripts/hud-local.sh"

setup() {
  T="$BATS_TEST_TMPDIR"
  unset HUD_LOCAL_PROBE_OFF
  export CCXP_LOCAL_CONFIG="$T/local.json" CCXP_LOCAL_DIR="$T/state" HUD_LOCAL_STATE_DIR="$T/cache" HUD_LOCAL_SYNC=1 HUD_LOCAL_TTL=0
  mkdir -p "$T/ollama"
  echo '{"version":"0.0.0"}' >"$T/ollama/version.json"
  echo '{"models":[]}' >"$T/ollama/ps.json"
  python3 "$REPO_ROOT/tests/local_stub_ollama.py" "$T/ollama" >/dev/null 2>&1 3>&- &
  STUB_PID=$!
  local i; for ((i = 0; i < 100; i++)); do [ -s "$T/ollama/port" ] && break; sleep 0.05; done
  PORT=$(cat "$T/ollama/port")
  printf '{"url":"http://127.0.0.1:%s","model":"stub:1b"}\n' "$PORT" >"$CCXP_LOCAL_CONFIG"
}

teardown() { kill "$STUB_PID" 2>/dev/null || true; }

# rec ID STATE jq-fields: one launcher record
rec() {
  mkdir -p "$CCXP_LOCAL_DIR/jobs"
  jq -nc --arg id "$1" --arg s "$2" --argjson now "$(date +%s)" --argjson pid "$$" "{id: \$id, state: \$s, pid: \$pid} + ($3)" >"$CCXP_LOCAL_DIR/jobs/$1.json"
}

loaded() { echo '{"models":[{"name":"other:7b","size":5},{"name":"stub:1b","size":24000000000,"context_length":65536}]}' >"$T/ollama/ps.json"; }

show() { run bash "$LOCAL" 1; [ "$status" -eq 0 ]; }

@test "Ollama up without a model and no job ever: up, no model, nothing counted" {
  show
  echo "$output" | jq -e '.up == true and .model == null and .running == [] and .done_today == 0 and .failed_recent == false'
}

@test "a loaded model: the configured one first, its memory, the others counted; only the two GETs are asked" {
  loaded
  show
  echo "$output" | jq -e '.model == "stub:1b" and .memory == 24000000000 and .others == 1'
  run grep -vE '^GET /api/(version|ps)$' "$T/ollama/requests"
  [ "$status" -eq 1 ]
}

@test "Ollama down: null for one who never ran a job, else down with the jobs; off: null and nothing asked" {
  printf '{"url":"http://127.0.0.1:1"}\n' >"$CCXP_LOCAL_CONFIG"
  show; [ "$output" = null ]
  rec a done '{finished_at: $now, title: "t", job: 3}'
  show
  echo "$output" | jq -e '.up == false and .model == null and .done_today == 1'
  run bash "$LOCAL" 0; [ "$output" = null ]
}

@test "jobs: running and queued with number, title and minutes; today's counts and tokens; a failure in the last hour" {
  rec a running '{job: 5, title: "find handler", started_at: ($now - 200), queued_at: ($now - 300)}'
  rec b queued '{job: 6, title: "read\u0007 files", queued_at: ($now - 65)}'
  rec c done '{finished_at: $now, input_tokens: 100, cache_read_tokens: 20, output_tokens: 3}'
  rec d failed '{finished_at: ($now - 60), input_tokens: 1000}'
  rec e done '{finished_at: ($now - 200000), input_tokens: 999999}'
  show
  echo "$output" | jq -e '.running == [{job: 5, title: "find handler", minutes: 3}] and .queued == [{job: 6, title: "read files", minutes: 1}]
    and .done_today == 1 and .failed_today == 1 and .tokens_today == 1123 and .failed_recent == true'
}

@test "jobs: a failure older than an hour is not recent; a dead running job reads as failed" {
  rec a failed '{finished_at: ($now - 3700)}'
  show; echo "$output" | jq -e '.failed_recent == false and .running == []'
  rec b running '{pid: 999999999, job: 7, title: "x", started_at: ($now - 30)}'
  show; echo "$output" | jq -e '.failed_recent == true and .running == []'
}

@test "no prompt or answer text: only the listed keys leave the records" {
  rec a running '{job: 5, title: "t", started_at: $now, question: "QUESTION-TEXT", answer: "ANSWER-TEXT", result: "/x/ANSWER-TEXT"}'
  show
  echo "$output" | jq -e '.running | length == 1'
  [[ "$output" != *-TEXT* ]]
}

@test "a config that points away from loopback, or cannot be read: nothing is asked, and Ollama is not called down" {
  rec a done '{finished_at: $now}'
  local bad
  for bad in '{"url":"http://192.0.2.7:11434"}' '{"max_jobs":3}' 'junk'; do
    echo "$bad" >"$CCXP_LOCAL_CONFIG"
    show
    echo "$output" | jq -e '.up == null and .done_today == 1'
  done
  [ ! -e "$T/ollama/requests" ]
}

@test "a record past its time limit is not running, whoever has its process id now" {
  rec a running '{job: 5, title: "t", started_at: ($now - 5000), deadline: ($now - 10)}'
  rec b running '{job: 6, title: "u", started_at: $now, deadline: ($now + 600)}'
  show
  echo "$output" | jq -e '[.running[].job] == [6]'
}

@test "a probe that keeps failing leaves no file behind" {
  mkdir -p "$T/shim"
  printf '#!/bin/sh\nexit 1\n' >"$T/shim/python3"
  chmod +x "$T/shim/python3"
  local i
  for i in 1 2 3; do PATH="$T/shim:$PATH" bash "$LOCAL" 1 >/dev/null; done
  [ "$(ls "$T/cache")" = ollama.json.stamp ]
}

@test "a render never waits: without the sync hook the first answer is from the cache (none yet), the next has it" {
  unset HUD_LOCAL_SYNC
  export HUD_LOCAL_TTL=60
  loaded
  # a probe that takes long: the render must not wait for it, neither for its end nor for its output to close
  mkdir -p "$T/shim"
  printf '#!/bin/sh\nsleep 4\nexec %s "$@"\n' "$(command -v python3)" >"$T/shim/python3"
  chmod +x "$T/shim/python3"
  local before=$SECONDS
  PATH="$T/shim:$PATH" show
  [ "$output" = null ]
  [ $((SECONDS - before)) -lt 3 ]
  local i; for ((i = 0; i < 200; i++)); do [ -s "$T/cache/ollama.json" ] && break; sleep 0.05; done
  show
  echo "$output" | jq -e '.up == true and .model == "stub:1b"'
}

@test "an old cache is not shown; the probe is not repeated within its time" {
  loaded
  show
  export HUD_LOCAL_TTL=300 HUD_LOCAL_MAX_AGE=0
  : >"$T/ollama/requests"
  sleep 1
  show; [ "$output" = null ]
  [ ! -s "$T/ollama/requests" ]
}

@test "with the probe switched off nothing is asked, and the jobs are still read" {
  export HUD_LOCAL_PROBE_OFF=1
  loaded
  rec a done '{finished_at: $now}'
  show
  echo "$output" | jq -e '.up == null and .done_today == 1'
  [ ! -e "$T/ollama/requests" ]
}

@test "hud-data.sh carries the local key, and show_local false leaves it null" {
  loaded
  run bash -c "printf '{\"cwd\":\"$T\"}' | bash '$REPO_ROOT/hud/scripts/hud-data.sh'"
  echo "$output" | jq -e '.local.model == "stub:1b"'
  run bash -c "printf '{\"cwd\":\"$T\",\"show_local\":false}' | bash '$REPO_ROOT/hud/scripts/hud-data.sh'"
  echo "$output" | jq -e '.local == null'
}
