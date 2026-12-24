#!/usr/bin/env bats
# Queued jobs (T20261220-268959): `ledger.sh queue add|list|pop|drop` holds a job the throttle gate refused, with its prompt.
# A queued row lives in `.queued`, never in `.running`, so the one running-now definition (ledger-running.sh) never counts it.
# The HUD side (hud-data count, the ⏳ glyph, the persona and hud-ledger.md text) is checked here too; the gate and hook cases are in dop_gate.bats.

load test_helper
L="$REPO_ROOT/hud/scripts/ledger.sh"

setup() {
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json"
  export CCXP_CONTEXT_DIR="$BATS_TEST_TMPDIR/ctx"
  mkdir -p "$CCXP_CONTEXT_DIR"
  CTX="$CCXP_CONTEXT_DIR/r7-build.md"
  printf 'briefing\n' >"$CTX"
}

# qadd N TITLE [extra args...]: queue job N with the prompt "prompt for N" on stdin
qadd() {
  local n="$1" t="$2"; shift 2
  printf 'prompt for %s\n' "$n" | bash "$L" queue add "$n" "$t" --context "$CTX" --agent general-purpose/sonnet --no-checks "test" "$@" --prompt-stdin
}

@test "queue add: stores the row with its prompt (mode 600), prints q<n>, and the job is not running" {
  run qadd 7 "build the thing" --flags repo-changing --task T20261220-268959
  [ "$status" -eq 0 ]; [ "$output" = q7 ]
  run bash "$L" show
  [ "$(jq -c '.running' <<<"$output")" = "[]" ]
  [ "$(jq -r '.queued[0] | [.job, .title, .agent, .flags, .task, .context] | @tsv' <<<"$output")" = "$(printf '7\tbuild the thing\tgeneral-purpose/sonnet\trepo-changing\tT20261220-268959\t%s' "$CTX")" ]
  local pf; pf=$(jq -r '.queued[0].prompt' <<<"$output")
  [ "$pf" = "$BATS_TEST_TMPDIR/prompts/7.md" ] || [ "$pf" = "$BATS_TEST_TMPDIR/ccxp-prompts/7.md" ]
  [ "$(cat "$pf")" = "prompt for 7" ]
  [ "$(ls -l "$pf" | cut -c1-10)" = "-rw-------" ]
}

@test "queue add: needs a prompt and a title, refuses a credential-like prompt and a running number" {
  run bash "$L" queue add 7 "no prompt" --context "$CTX" --agent general-purpose/sonnet
  [ "$status" -eq 2 ]; [[ "$output" == *"needs the job prompt"* ]]
  run bash -c "printf 'x\n' | bash '$L' queue add 7 '' --context '$CTX' --prompt-stdin"
  [ "$status" -eq 2 ]
  run bash -c "printf 'token ghp_%s\n' aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bash '$L' queue add 7 'leaky' --context '$CTX' --prompt-stdin"
  [ "$status" -eq 2 ]
  [ "$(bash "$L" queue list | wc -l | tr -d ' ')" = 0 ]
  bash "$L" start 8 "running one" --context "$CTX"
  run qadd 8 "same number"
  [ "$status" -eq 1 ]; [[ "$output" == *"r8 is running"* ]]
}

@test "queue add: takes over the number reserved by job next; adding the same number again replaces the row in place" {
  n=$(bash "$L" job next)
  [ "$(bash "$L" show | jq -r '.reserved | length')" = 1 ]
  qadd "$n" "first title"
  qadd 40 "second"
  qadd "$n" "first again"
  run bash "$L" show
  [ "$(jq -c '.reserved // []' <<<"$output")" = "[]" ]
  [ "$(jq -c '[.running[]] | length' <<<"$output")" = 0 ]
  [ "$(jq -r '.queued | map(.title) | join(",")' <<<"$output")" = "first again,second" ]
  [ "$(jq -r '.lifetime_jobs' <<<"$output")" = 40 ]
}

@test "queue add: needs --agent, and a --prompt-file must be a readable file without a credential" {
  run bash -c "printf 'x\n' | bash '$L' queue add 7 'no agent' --context '$CTX' --prompt-stdin"
  [ "$status" -eq 2 ]; [[ "$output" == *"needs --agent"* ]]
  run bash "$L" queue add 7 "gone" --context "$CTX" --agent general-purpose/sonnet --prompt-file "$BATS_TEST_TMPDIR/missing.md"
  [ "$status" -eq 2 ]; [[ "$output" == *"not a readable file"* ]]
  printf 'token ghp_%s\n' aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa >"$BATS_TEST_TMPDIR/leaky.md"
  run bash "$L" queue add 7 "leaky" --context "$CTX" --agent general-purpose/sonnet --prompt-file "$BATS_TEST_TMPDIR/leaky.md"
  [ "$status" -eq 2 ]
  printf 'fine\n' >"$BATS_TEST_TMPDIR/ok.md"
  run bash "$L" queue add 7 "from a file" --context "$CTX" --agent general-purpose/sonnet --prompt-file "$BATS_TEST_TMPDIR/ok.md"
  [ "$status" -eq 0 ]
  # drop never deletes a prompt file it did not save
  bash "$L" queue drop 7; [ -f "$BATS_TEST_TMPDIR/ok.md" ]
}

@test "start and finish of a queued number clear its queued row; pop never starts a number that is already running" {
  qadd 61 "dispatched by hand"; qadd 62 "next"
  bash "$L" start 61 "dispatched by hand" --context "$CTX"
  run bash "$L" show
  [ "$(jq -r '.queued | map(.job) | join(",")' <<<"$output")" = 62 ]
  [ "$(jq -r '.running | map(.job) | join(",")' <<<"$output")" = 61 ]
  qadd 63 "to cancel"
  bash "$L" finish 63
  [ "$(bash "$L" queue list --json | jq -r 'map(.job) | join(",")')" = 62 ]
  # a stale duplicate (row written by an older script) is skipped, not popped over the running job
  jq '.queued += [{"job":61,"title":"stale","context":"","prompt":"","agent":"a","flags":"","task":"","no_task":"","queued_at":"","queued_on":""}] | .queued |= reverse' "$CCXP_LEDGER_FILE" >"$CCXP_LEDGER_FILE.n" && mv "$CCXP_LEDGER_FILE.n" "$CCXP_LEDGER_FILE"
  run bash "$L" queue pop; [ "$status" -eq 0 ]; [ "$(jq -r .job <<<"$output")" = 62 ]
}

@test "queue pop: a missing saved prompt stops the pop (exit 4) and changes nothing" {
  qadd 71 "lost prompt"
  rm -f "$(bash "$L" queue list --json | jq -r '.[0].prompt')"
  run bash "$L" queue pop; [ "$status" -eq 4 ]; [[ "$output" == *"saved prompt of queued r71 is missing"* ]]
  [ "$(bash "$L" queue list --json | jq -r 'map(.job) | join(",")')" = 71 ]
  [ "$(bash "$L" show | jq -r '.running | length')" = 0 ]
  bash "$L" queue drop 71
  [ "$(bash "$L" queue list | wc -l | tr -d ' ')" = 0 ]
}

@test "queue list: oldest first as TSV, --json, nothing when empty" {
  run bash "$L" queue list; [ "$status" -eq 0 ]; [ -z "$output" ]
  qadd 11 "older"; qadd 12 "newer"
  run bash "$L" queue list
  [ "$(wc -l <<<"$output" | tr -d ' ')" = 2 ]
  [ "$(cut -f1,2 <<<"$output" | head -1)" = "$(printf '11\tolder')" ]
  [ "$(cut -f1,2 <<<"$output" | tail -1)" = "$(printf '12\tnewer')" ]
  run bash "$L" queue list --json
  [ "$(jq -r 'map(.job) | join(",")' <<<"$output")" = "11,12" ]
  run bash "$L" queue list --bogus; [ "$status" -eq 2 ]
}

@test "queue pop: oldest first, starts the row (running), prints it as JSON with the prompt path; empty is exit 3" {
  qadd 11 "older" --flags repo-changing --no-task "ledger only"; qadd 12 "newer"
  run bash "$L" queue pop
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.job, .title, .agent, .flags, .no_task] | @tsv' <<<"$output")" = "$(printf '11\tolder\tgeneral-purpose/sonnet\trepo-changing\tledger only')" ]
  [ "$(cat "$(jq -r .prompt <<<"$output")")" = "prompt for 11" ]
  run bash "$L" show
  [ "$(jq -r '.running | map(.job) | join(",")' <<<"$output")" = 11 ]
  [ "$(jq -r '.running[0].started_at' <<<"$output")" != "" ]
  [ "$(jq -r '.queued | map(.job) | join(",")' <<<"$output")" = 12 ]
  run bash "$L" queue pop; [ "$(jq -r .job <<<"$output")" = 12 ]
  run bash "$L" queue pop; [ "$status" -eq 3 ]; [ -z "$(bash "$L" queue pop 2>/dev/null)" ]
  # finishing a popped job removes its prompt copy like any started job
  pf="$(jq -r '.running[0].prompt' < <(bash "$L" show))"; [ -f "$pf" ]
  bash "$L" finish 11; [ ! -f "$pf" ]
}

@test "queue drop: removes the row and its saved prompt; a number that is not queued is exit 1" {
  qadd 21 "to cancel"; qadd 22 "keep"
  pf="$(bash "$L" queue list --json | jq -r '.[0].prompt')"; [ -f "$pf" ]
  run bash "$L" queue drop 21; [ "$status" -eq 0 ]
  [ ! -f "$pf" ]
  [ "$(bash "$L" queue list --json | jq -r 'map(.job) | join(",")')" = 22 ]
  run bash "$L" queue drop 21; [ "$status" -eq 1 ]; [[ "$output" == *"not queued"* ]]
  run bash "$L" queue drop abc; [ "$status" -eq 2 ]
}

@test "restart: queued rows and their prompts survive a new process, and other writes keep them" {
  qadd 31 "survives"
  # a different process (what a restarted dispatcher is) reads the same file
  run env -i HOME="$HOME" PATH="$PATH" CCXP_LEDGER_FILE="$CCXP_LEDGER_FILE" CCXP_CONTEXT_DIR="$CCXP_CONTEXT_DIR" bash "$L" queue list --json
  [ "$(jq -r '.[0].job' <<<"$output")" = 31 ]
  bash "$L" start 32 "other job" --context "$CTX"
  bash "$L" park k3 --context "$CTX" --title "p"
  bash "$L" next add "ask" --context "$CTX" >/dev/null
  bash "$L" reconcile --alive - >/dev/null
  bash "$L" finish 32
  run bash "$L" queue list --json
  [ "$(jq -r 'map(.job) | join(",")' <<<"$output")" = 31 ]
  [ "$(cat "$(jq -r '.[0].prompt' <<<"$output")")" = "prompt for 31" ]
}

@test "queued rows are never running: reconcile ignores them, the HUD running list and the reply put them apart" {
  qadd 41 "waiting"
  run bash "$L" reconcile --alive -; [ "$status" -eq 0 ]; [ -z "$output" ]
  run bash "$L" show --brief; [[ "$output" == "running=0 "*"queued=1"* ]]
  run bash "$L" reply --no-footer --no-decisions
  [[ "$output" == *"Queued:"* ]]; [[ "$output" == *"q41 waiting (waiting for a slot)"* ]]
  [[ "$output" != *"Running:"* ]]
  # a draft reply that lists the queued row as q<n> passes check; the running/next/parked refs are untouched
  run bash "$L" check - <<<"q41 waiting"; [ "$status" -eq 0 ]
  grep -q '^## Queued (1)' "${CCXP_LEDGER_FILE%.json}.md"
}

@test "hud-data: ledger.queued is the count, running stays the started rows only" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" HUD_NIGHTLY_OFF=1 HUD_TREND_OFF=1
  local repo="$BATS_TEST_TMPDIR/hudrepo"; mkdir -p "$repo/dev/TODO"; git -C "$repo" init -q -b main
  bash "$L" start 50 "running one" --context "$CTX"
  qadd 51 "q one"; qadd 52 "q two"
  run bash -c "printf '{\"cwd\":\"%s\",\"session_id\":\"s1\"}' '$repo' | bash '$REPO_ROOT/hud/scripts/hud-data.sh' --json"
  [ "$(jq -r '.ledger.queued' <<<"$output")" = 2 ]
  [ "$(jq -r '.ledger.running | map(.job) | join(",")' <<<"$output")" = 50 ]
  bash "$L" queue pop >/dev/null
  run bash -c "printf '{\"cwd\":\"%s\",\"session_id\":\"s1\"}' '$repo' | bash '$REPO_ROOT/hud/scripts/hud-data.sh' --json"
  [ "$(jq -r '.ledger.queued' <<<"$output")" = 1 ]
  [ "$(jq -r '.ledger.running | length' <<<"$output")" = 2 ]
}

@test "HUD emoji: the queued state is ⏳ (the bus cell's queued glyph), drawn as ⏳ n without a word and listed in the WORK legend" {
  grep -q "const QUEUED = '\\\\u23F3'" "$REPO_ROOT/hud/model.ts"
  grep -q '${QUEUED} ${' "$REPO_ROOT/hud/model.ts"
  run grep -n 'QUEUED ${QUEUED}\|QUEUED ⏳' "$REPO_ROOT/hud/model.ts" "$REPO_ROOT/hud/legend.ts"
  [ "$status" -eq 1 ]
  python3 - "$REPO_ROOT/hud/legend.ts" <<'PY'
import re, sys
s = open(sys.argv[1], encoding='utf8').read()
work = s.split("name: 'WORK'")[1].split("name: 'QUEUE'")[0]
assert "e('⏳'," in work and 'WORKING 🔨 2 ⏳ 1' in work
PY
}

@test "the dispatcher is told to queue a refused job and pop it when a slot frees (persona and hud-ledger.md); the ledger page lists the commands" {
  for f in agent-pairing/assets/ccxp-agent.md agent-pairing/hud-ledger.md; do
    grep -q 'queue add' "$REPO_ROOT/$f"
    grep -q 'queue pop' "$REPO_ROOT/$f"
    grep -q 'queue list' "$REPO_ROOT/$f"
  done
  grep -q 'queue add' "$REPO_ROOT/hud/scripts/ledger.md"
  grep -q '`queue`' "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
}
