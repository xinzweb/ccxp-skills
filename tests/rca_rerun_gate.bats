#!/usr/bin/env bats
# rca/scripts/rerun-gate.sh: which failed runs a skill may run again without the owner's word
# (T20261230-292643). gh is a stub: nothing is read from or sent to GitHub.

load test_helper

GATE="$REPO_ROOT/rca/scripts/rerun-gate.sh"
PLAN="$REPO_ROOT/rca/scripts/action-plan.sh"

# wf <file> [extra lines...]: a test workflow with a read-only token, plus the given lines
wf() {
  local f="$1"; shift
  printf 'name: tests\non:\n  push:\n    branches: [main]\npermissions:\n  contents: read\njobs:\n  unit:\n    runs-on: ubuntu-latest\n    steps:\n      - run: make test\n' > "$f"
  [ $# -eq 0 ] || printf '%s\n' "$@" >> "$f"
}

# stub_run <name> <event> <workflow file>: the two reads the gate makes for run 42
stub_run() {
  FIX="$BATS_TEST_TMPDIR/fix"; mkdir -p "$FIX"
  printf '.github/workflows/w.yml\tabc123\t%s\t%s\n' "$2" "$1" > "$FIX/api_repos_o_r_actions_runs_42.txt"
  cp "$3" "$FIX/api_repos_o_r_contents_github_workflows_w_yml_ref_abc123.txt"
  : > "$FIX/run_rerun_42.txt"
  fake_gh "$FIX"
}

@test "gate: a test workflow with a declared read-only token may be run again" {
  wf "$BATS_TEST_TMPDIR/t.yml"
  run bash "$GATE" file "$BATS_TEST_TMPDIR/t.yml"
  [ "$status" -eq 0 ]
  [ "$output" = "rerun=ok" ]
}

@test "gate: this repo's own test workflow reads as a test workflow" {
  run bash "$GATE" file "$REPO_ROOT/.github/workflows/tests.yml"
  [ "$output" = "rerun=ok" ]
}

@test "gate: every outward sign in the file means the owner" {
  local f="$BATS_TEST_TMPDIR/w.yml" line
  for line in \
      '    permissions: {contents: write}' \
      '      packages: write' \
      'permissions: write-all' \
      '    environment: production' \
      '    uses: org/shared/.github/workflows/x.yml@v1' \
      '    secrets: inherit' \
      '      - run: ./push.sh "${{ secrets.TOKEN }}"' \
      '      - run: git push origin main' \
      '      - run: docker push img' \
      '      - run: npm publish' \
      '      - run: ./scripts/deploy.sh' \
      '      - name: Promote the build' \
      '      - run: git tag v1' \
      '    runs-on: self-hosted' \
      '    runs-on: build-box'; do
    wf "$f" "$line"
    run bash "$GATE" file "$f"
    [ "$status" -eq 10 ] || { echo "accepted: $line"; return 1; }
    [[ "$output" == "rerun=owner reason="* ]]
  done
}

@test "gate: in doubt is the owner: no permissions block, no jobs, no file" {
  local f="$BATS_TEST_TMPDIR/w.yml"
  printf 'name: tests\non: push\njobs:\n  unit:\n    runs-on: ubuntu-latest\n    steps:\n      - run: make test\n' > "$f"
  run bash "$GATE" file "$f"; [ "$status" -eq 10 ]; [[ "$output" == *permissions* ]]
  : > "$f"; run bash "$GATE" file "$f"; [ "$status" -eq 10 ]
  run bash "$GATE" file "$BATS_TEST_TMPDIR/none.yml"; [ "$status" -eq 10 ]
}

@test "gate: a full-line comment that says release does not count" {
  wf "$BATS_TEST_TMPDIR/t.yml" '  # never release from here'
  run bash "$GATE" file "$BATS_TEST_TMPDIR/t.yml"
  [ "$output" = "rerun=ok" ]
}

@test "plan: no RETRY for a release workflow; the owner is asked" {
  wf "$BATS_TEST_TMPDIR/release.yml" '      - run: gh release create v1'
  run bash "$PLAN" --class infrastructure --confidence confirmed --workflow-file "$BATS_TEST_TMPDIR/release.yml"
  [ "$status" -eq 0 ]
  ! grep -qx RETRY <<<"$output"
  grep -q '^ASK_OWNER reason=' <<<"$output"
  grep -qx 'TASK kind=fix' <<<"$output"
}

@test "plan: no RETRY when nothing says the workflow is safe, or the caller re-runs nothing" {
  wf "$BATS_TEST_TMPDIR/t.yml"
  run bash "$PLAN" --class infrastructure --confidence confirmed
  [ "$status" -eq 0 ]; ! grep -qx RETRY <<<"$output"
  run bash "$PLAN" --class infrastructure --confidence confirmed --workflow-file "$BATS_TEST_TMPDIR/t.yml" --no-rerun
  [ "$status" -eq 0 ]; ! grep -qx RETRY <<<"$output"
}

@test "rerun: a test run is run again, a release run is not" {
  wf "$BATS_TEST_TMPDIR/t.yml"
  stub_run tests push "$BATS_TEST_TMPDIR/t.yml"
  run bash "$GATE" rerun 42 --repo o/r
  [ "$status" -eq 0 ]
  assert_calls "$FAKE_GH_LOG" '^run rerun 42 --repo o/r --failed$'

  wf "$BATS_TEST_TMPDIR/p.yml" '      - run: twine upload dist/*'
  stub_run tests push "$BATS_TEST_TMPDIR/p.yml"
  run bash "$GATE" rerun 42 --repo o/r
  [ "$status" -eq 10 ]
  refute_calls "$FAKE_GH_LOG" 'rerun'
}

@test "rerun: the run's own name or event can name a release; an unreadable run is the owner's" {
  wf "$BATS_TEST_TMPDIR/t.yml"
  stub_run "Publish packages" push "$BATS_TEST_TMPDIR/t.yml"
  run bash "$GATE" rerun 42 --repo o/r; [ "$status" -eq 10 ]; refute_calls "$FAKE_GH_LOG" 'rerun'
  stub_run tests release "$BATS_TEST_TMPDIR/t.yml"
  run bash "$GATE" rerun 42 --repo o/r; [ "$status" -eq 10 ]; refute_calls "$FAKE_GH_LOG" 'rerun'
  stub_run tests push "$BATS_TEST_TMPDIR/t.yml"
  FAKE_GH_FAIL='contents' run bash "$GATE" rerun 42 --repo o/r
  [ "$status" -eq 10 ]; refute_calls "$FAKE_GH_LOG" '^run rerun'
}

@test "skills: the gate is the one place that re-runs a workflow" {
  run grep -rlE 'gh run rerun' "$REPO_ROOT/rca" "$REPO_ROOT/ci" "$REPO_ROOT/labrun-rca" "$REPO_ROOT/nightly-rca" "$REPO_ROOT/nightly-check" "$REPO_ROOT/ccxp"
  [ "$output" = "$GATE" ]
}

@test "skills: the read-only ci verbs tell /rca to re-run nothing" {
  grep -q -- '--no-rerun' "$REPO_ROOT/ci/verbs/nightly.md"
  [ "$(grep -c -- '--no-rerun' "$REPO_ROOT/ci/verbs/check.md")" -ge 3 ]
  grep -q -- '--no-rerun' "$REPO_ROOT/ci/verbs/alert.md"
  grep -q -- '--no-rerun' "$REPO_ROOT/rca/SKILL.md"
}

# Found by the independent review of the first version: each of these read as a test workflow.
@test "gate: quoted, flow-style and indirect forms are the owner's too" {
  local f="$BATS_TEST_TMPDIR/w.yml" line
  for line in \
      '      contents: "write"' \
      "      id-token: 'write'" \
      $'    permissions:\n      contents:\n        write' \
      $'    permissions:\n      contents: ${{ inputs.level }}' \
      '    "environment": production' \
      '    environment : production' \
      "      - run: ./x.sh '\${{ toJSON(secrets) }}'" \
      '    "runs-on": build-box' \
      '    runs-on : build-box' \
      '    runs-on: ubuntu-prod-box' \
      '    runs-on: [ubuntu-latest, build-box]' \
      $'    runs-on:\n      - build-box' \
      $'    runs-on:\n      group: prod-runners' \
      '    runs-on: ${{ matrix.os }}' \
      '  b: {runs-on: build-box, steps: []}' \
      '      - run: docker buildx build --push .' \
      '      - run: git -C out push' \
      '      - run: curl -T pkg.tgz https://host/upload' \
      '      - run: rsync -a dist/ host:/srv' \
      '      - run: gh api repos/o/r/dispatches -f event_type=x'; do
    wf "$f" "$line"
    run bash "$GATE" file "$f"
    [ "$status" -eq 10 ] || { echo "accepted: $line"; return 1; }
  done
}

@test "gate: known GitHub labels and read-only permissions in any form still pass" {
  local f="$BATS_TEST_TMPDIR/w.yml"
  wf "$f" '  b:' '    permissions: {contents: read, checks: none}' '    runs-on: [ubuntu-24.04]' \
    '  c:' '    permissions:' '      contents: read' '    runs-on: "macos-15"' \
    '    env:' '      GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}'
  run bash "$GATE" file "$f"
  [ "$output" = "rerun=ok" ] || { echo "$output"; return 1; }
}

@test "rerun: a pull_request_target run is the owner's: its file is not at the run's commit" {
  wf "$BATS_TEST_TMPDIR/t.yml"
  stub_run tests pull_request_target "$BATS_TEST_TMPDIR/t.yml"
  run bash "$GATE" rerun 42 --repo o/r
  [ "$status" -eq 10 ]; refute_calls "$FAKE_GH_LOG" '^run rerun'
}

@test "rerun: clean under the bash that macOS ships" {
  [ -x /bin/bash ] || skip "no /bin/bash"
  wf "$BATS_TEST_TMPDIR/t.yml"
  stub_run tests push "$BATS_TEST_TMPDIR/t.yml"
  run /bin/bash "$GATE" run 42 --repo o/r
  [ "$status" -eq 0 ]
  [ "$output" = "rerun=ok" ]
}

@test "plan: a report-only caller gets nothing to file, top or re-run, only commands to name (T20261231-959746)" {
  local cls
  for cls in our-code upstream configuration infrastructure; do
    run bash "$PLAN" --class "$cls" --confidence unconfirmed --report-only
    [ "$status" -eq 0 ]
    [ "$(grep -cE '^(IF_RETRY_FAILS )?(RETRY|TOP|TASK|PROMOTE)' <<<"$output")" -eq 0 ]
    grep -q '^SUGGEST /task new' <<<"$output"
  done
  run bash "$PLAN" --class our-code --confidence confirmed --kb-task-open T20260101-000001 --report-only
  [ "$output" = "SUGGEST /task queue T20260101-000001 top" ]
}

@test "skills: /ci check and /ci nightly call /rca and /ci alert with --report-only (T20261231-959746)" {
  local line
  while IFS= read -r line; do
    [[ "$line" == *--report-only* ]] || { echo "no --report-only: $line"; return 1; }
  done < <(grep -hoE '`/(rca|ci alert) <[^`]*`' "$REPO_ROOT/ci/verbs/check.md" "$REPO_ROOT/ci/verbs/nightly.md")
  [ "$(grep -c "follow .*/rca.*task filing" "$REPO_ROOT/ci/verbs/check.md")" -eq 0 ]
  grep -q -- '--report-only` also drops step 6' "$REPO_ROOT/ci/verbs/alert.md"
}
