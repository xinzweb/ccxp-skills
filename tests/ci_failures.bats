#!/usr/bin/env bats
# Tests for agent-pairing/scripts/ci-failures.sh: dedupe, cap, PR-branch exclusion, prompt stops (T20261124-395783).

bats_require_minimum_version 1.5.0
load test_helper
CF="$REPO_ROOT/agent-pairing/scripts/ci-failures.sh"

setup() {
  unset CCXP_CI_JOB_CAP
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile" CCXP_PROFILE_DIR="$BATS_TEST_TMPDIR/profile"
  mkdir -p "$CLAUDE_CONFIG_DIR/ccxp-context"
  RUNS="$BATS_TEST_TMPDIR/runs.json"
  cat >"$RUNS" <<'J'
[
 {"databaseId":101,"workflowName":"CI","event":"push","headBranch":"main","createdAt":"2026-12-01T01:00:00Z","url":"u101"},
 {"databaseId":102,"workflowName":"CI","event":"pull_request","headBranch":"feat-x","createdAt":"2026-12-01T02:00:00Z","url":"u102"},
 {"databaseId":103,"workflowName":"Nightly","event":"schedule","headBranch":"main","createdAt":"2026-12-02T03:00:00Z","url":"u103"},
 {"databaseId":104,"workflowName":"Release","event":"push","headBranch":"v1.2.3","createdAt":"2026-12-03T03:00:00Z","url":"u104"},
 {"databaseId":105,"workflowName":"CI","event":"push","headBranch":"feat-y","createdAt":"2026-12-03T04:00:00Z","url":"u105"}
]
J
}

@test "plan keeps default-branch, schedule and tag runs, drops PR and feature-branch runs, oldest first" {
  run bash "$CF" plan <"$RUNS"
  [ "$status" -eq 0 ]
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "101 103 104 " ]
  [ "$(cut -f1 <<<"$output" | sort -u)" = dispatch ]
}

@test "a run id in the marker, a context file, the ledger or a task is skipped" {
  echo 101 >"$BATS_TEST_TMPDIR/profile/ccxp-ci-handled.txt"
  echo "job for run 103" >"$CLAUDE_CONFIG_DIR/ccxp-context/r1.md"
  mkdir -p "$BATS_TEST_TMPDIR/todo"; echo "RCA of 104" >"$BATS_TEST_TMPDIR/todo/T1.md"
  run bash "$CF" plan --todo-dir "$BATS_TEST_TMPDIR/todo" <"$RUNS"
  [ -z "$output" ]
  rm "$BATS_TEST_TMPDIR/profile/ccxp-ci-handled.txt" "$CLAUDE_CONFIG_DIR/ccxp-context/r1.md"
  echo '{"rows":[{"title":"CI run 101"}]}' >"$BATS_TEST_TMPDIR/led.json"
  CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/led.json" run bash "$CF" plan <"$RUNS"
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "103 104 " ]
}

@test "same workflow and date in a context file counts as handled" {
  printf 'Nightly failure 2026-12-02\n' >"$CLAUDE_CONFIG_DIR/ccxp-context/r2.md"
  run bash "$CF" plan <"$RUNS"
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "101 104 " ]
}

@test "record makes a run handled; a repeat does not duplicate the line" {
  bash "$CF" record 101; bash "$CF" record 101
  [ "$(wc -l <"$BATS_TEST_TMPDIR/profile/ccxp-ci-handled.txt")" -eq 1 ]
  run bash "$CF" plan <"$RUNS"
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "103 104 " ]
  run bash "$CF" record abc
  [ "$status" -eq 2 ]
}

@test "the cap limits dispatch lines and the rest become next" {
  CCXP_CI_JOB_CAP=2 run bash "$CF" plan <"$RUNS"
  [ "$(grep -c '^dispatch' <<<"$output")" -eq 2 ]
  [ "$(grep '^next' <<<"$output" | cut -f2)" = 104 ]
}

@test "a custom default branch is honoured" {
  run bash "$CF" plan --default-branch feat-y <"$RUNS"
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "103 104 105 " ]
}

@test "no failures or non-array input prints nothing" {
  run bash "$CF" plan <<<'[]'
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "prompt keeps the owner rule, the stops and the credentials stop" {
  run bash "$CF" prompt 101 CI u101
  [ "$status" -eq 0 ]
  [[ "$output" == *"immediately started investigation and create new task, top it, and drive it right away"* ]]
  [[ "$output" == *"/rca 101"* ]]
  [[ "$output" == *"/task new"* && "$output" == *"/task queue <id> top"* && "$output" == *"/drive"* ]]
  [[ "$output" == *"never publish, promote, tag or release"* ]]
  [[ "$output" == *"NEEDS INPUT"* ]]
  [[ "$output" == *"/ci alert"* ]]
  [[ "$output" == *"Never use the autopilot dispatch clone"* ]]
}

@test "usage error exits 2" {
  run bash "$CF"
  [ "$status" -eq 2 ]
}

@test "workflow plus date must share a line; a tag-like feature branch is not a tag; empty fields do not shift columns" {
  printf 'CI failure job\nunrelated 2026-12-01\n' >"$CLAUDE_CONFIG_DIR/ccxp-context/r3.md"
  run bash "$CF" plan <"$RUNS"
  [ "$(cut -f2 <<<"$output" | head -1)" = 101 ]
  run bash "$CF" plan <<<'[{"databaseId":7,"workflowName":"X","event":"push","headBranch":"1.0-hotfix","createdAt":"2026-12-01T00:00:00Z","url":"u"}]'
  [ -z "$output" ]
  run bash "$CF" plan <<<'[{"databaseId":8,"workflowName":"","event":"schedule","headBranch":"main","createdAt":"","url":"u8"}]'
  [ "$output" = "$(printf 'dispatch\t8\t-\tu8')" ]
}

@test "prompt carries the evidence rule: cited log lines before any task or fix (T20261207-514966)" {
  run bash "$CF" prompt 101 CI u101
  [[ "$output" == *"Evidence line"* ]]
  [[ "$output" == *"failing job, step and the first meaningful error"* ]]
  [[ "$output" == *"Unconfirmed"* ]]
  # the evidence rule must not become a consent question or a stop before investigating
  [[ "$output" == *"Do not ask first"* ]]
  [[ "$output" == *"never a reason to wait"* ]]
}

@test "prompt carries the per-run cap, default 2 fix PRs, overridable, and reports to the owner when hit" {
  run bash "$CF" prompt 101 CI u101
  [[ "$output" == *"at most 2 fix PRs for run 101"* ]]
  [[ "$output" == *"NEEDS INPUT"* ]]
  CCXP_CI_RUN_FIX_CAP=3 run bash "$CF" prompt 101 CI u101
  [[ "$output" == *"at most 3 fix PRs for run 101"* ]]
  CCXP_CI_RUN_FIX_CAP=abc run bash "$CF" prompt 101 CI u101
  [[ "$output" == *"at most 2 fix PRs for run 101"* ]]
}

@test "a capped failure is never silent: next lines plus a stderr notice naming the count and the cap" {
  CCXP_CI_JOB_CAP=2 run --separate-stderr bash "$CF" plan <"$RUNS"
  [ "$(grep -c '^next' <<<"$output")" -eq 1 ]
  [[ "$stderr" == *"1 failure(s) over the cap of 2"* ]]
  [[ "$stderr" == *"Next"* ]]
  # under the cap: no notice
  CCXP_CI_JOB_CAP=9 run --separate-stderr bash "$CF" plan <"$RUNS"
  [ -z "$stderr" ]
}

@test "with isolation on, a run id in any session slot's ledger counts as handled (T20261212-295227)" {
  mkdir -p "$BATS_TEST_TMPDIR/profile/ccxp-sessions/alpha"
  echo '{"running":[{"job":1,"title":"CI run 101"}]}' >"$BATS_TEST_TMPDIR/profile/ccxp-sessions/alpha/ledger.json"
  run bash "$CF" plan <"$RUNS"
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "103 104 " ]
}

@test "prompt ends with a post-merge manual run: dispatch, bounded poll, green or NEEDS INPUT, never release (T20261218-839823)" {
  run bash "$CF" prompt 101 CI u101
  [[ "$output" == *"gh workflow run"* ]]
  [[ "$output" == *"default branch"* ]]
  [[ "$output" == *"bounded wait"* ]]
  [[ "$output" == *"A green manual run closes the task"* ]]
  [[ "$output" == *"stop with NEEDS INPUT naming the run URL"* ]]
  [[ "$output" == *"same cap of 2 fix PRs for run 101"* ]]
  [[ "$output" == *"never a release or publish one"* ]]
  CCXP_CI_RUN_FIX_CAP=3 run bash "$CF" prompt 101 CI u101
  [[ "$output" == *"same cap of 3 fix PRs for run 101"* ]]
}

@test "a workflow is started again only when rerun-gate.sh says rerun=ok (T20261230-160769)" {
  run bash "$REPO_ROOT/agent-pairing/scripts/ci-failures.sh" prompt 42 nightly
  [ "$status" -eq 0 ]
  local gate
  gate="$(grep -o 'bash [^ `]*/rca/scripts/rerun-gate.sh file' <<<"$output" | head -1 | awk '{print $2}')"
  [ -f "$gate" ] || { echo "no rerun gate in the job prompt"; return 1; }
  [[ "$output" == *"rerun=ok"* && "$output" == *"start nothing"* ]]
  grep -q 'rca/scripts/rerun-gate.sh file' "$REPO_ROOT/agent-pairing/ci-failure.md"
}

@test "a run /ci check only reported still gets its job (T20261231-959746)" {
  printf '101\n103\n' >"$CLAUDE_CONFIG_DIR/ccxp-context/nightly-check-handled.txt"
  printf 'Nightly 2026-12-02\n' >>"$CLAUDE_CONFIG_DIR/ccxp-context/nightly-check-handled.txt"
  run bash "$CF" plan <"$RUNS"
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "101 103 104 " ]
}

@test "a run /ci nightly only wrote a briefing for still gets its job (T20261231-959746)" {
  printf '# RCA 101\nrun 101 CI 2026-12-01\n' >"$CLAUDE_CONFIG_DIR/ccxp-context/nightly-rca-101.md"
  run bash "$CF" plan <"$RUNS"
  [ "$(cut -f2 <<<"$output" | tr '\n' ' ')" = "101 103 104 " ]
}
