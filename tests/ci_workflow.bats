#!/usr/bin/env bats
# The test pipeline itself (T20261226-408699): every PR runs all tests, all-tests sums them up,
# no test file is forgotten, and new tests are repeated under load before the merge.

load test_helper

SCRIPTS="$REPO_ROOT/.github/scripts"
WORKFLOW="$REPO_ROOT/.github/workflows/tests.yml"

_yml() { python3 -c 'import sys, yaml; w = yaml.safe_load(open(sys.argv[1])); exec(sys.argv[2])' "$WORKFLOW" "$1"; }

# ── the workflow ────────────────────────────────────────────────────────────

@test "tests.yml starts on every pull request and every push to main, with no path filter" {
  _yml 'on = w[True]; assert on["pull_request"] is None, on; assert on["push"] == {"branches": ["main"]}, on'
}

@test "all-tests always runs and needs every other job" {
  _yml 'j = w["jobs"]; a = j["all-tests"]; assert a["if"] == "${{ always() }}"; assert sorted(a["needs"]) == sorted(set(j) - {"all-tests"}), a["needs"]'
}

@test "only the slow jobs are skipped, and only by the answer of the changes job" {
  _yml '
always = {"changes", "sync-tasks", "lint-tasks", "notes-tests", "all-tests"}
for name, job in w["jobs"].items():
    if name in always:
        if name != "all-tests": assert "if" not in job and "needs" not in job, name
        continue
    want = "needs.changes.outputs.run != \x27false\x27"
    if name == "repeat-changed-tests": want = "github.event_name != \x27push\x27 && " + want
    assert job["needs"] == "changes" and job["if"] == "${{ !cancelled() && " + want + " }}", (name, job.get("if"))'
}

# A skipped run must not hide a test that a task note alone can turn red.
@test "a bats file that scans the tree or reads a task note is marked, so it is never skipped" {
  run python3 - "$REPO_ROOT" <<'PY'
import glob, os, re, sys
os.chdir(sys.argv[1])
ignored = r"\$\{?REPO_ROOT\}?/(dev/(TODO|JOURNAL|PARKING|EPICS|ROADMAP)|LICENSE)"
for path in sorted(glob.glob("tests/*.bats") + glob.glob("_docs/*.bats") + glob.glob("_slack/*.bats")):
    text = open(path, encoding="utf-8", errors="replace").read()
    at_root = re.search(r"cd [\"\x27]?\$\{?REPO_ROOT", text)
    scans = [r"git -C \"?\$\{?REPO_ROOT\}?\"? +(grep|ls-files)", r"\bgrep +-\w*r\w* .*\$\{?REPO_ROOT\}?[\"\x27]?( |$)", ignored]
    if at_root:
        scans += [r"\bgit +(grep|ls-files)\b", r"\bgrep +-\w*r\w* .* \.( |$)"]
    lines = [l for l in text.split("\n") if not l.lstrip().startswith("#")]
    if any(re.search(s, l) for s in scans for l in lines) and "\n# reads-task-notes" not in text:
        print(path)
PY
  echo "add '# reads-task-notes' to: $output"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# ── which changes need the tests ────────────────────────────────────────────

# A repo whose HEAD is a merge of a branch that adds the named files (a PR's merge commit).
_pr() {
  local repo="$BATS_TEST_TMPDIR/pr-$RANDOM" f
  git init -q -b main "$repo" && cd "$repo" && git_identity "$repo"
  mkdir -p dev/JOURNAL && echo code > code.sh && git add . && git commit -qm base
  git checkout -qb topic
  for f in "$@"; do mkdir -p "$(dirname "$f")" && echo x > "$f"; done
  git add -A && git commit -qm change --allow-empty
  git checkout -q main && git merge -q --no-ff topic -m merge
}
_needs() { bash "$SCRIPTS/needs-tests.sh" "$@" 2>/dev/null; }

@test "task notes and plain docs alone skip the test jobs" {
  _pr dev/TODO/a.md dev/JOURNAL/b.md dev/PARKING/c.md dev/EPICS/E1.md dev/ROADMAP.md LICENSE
  [ "$(_needs pull_request)" = run=false ]
}

@test "any path off the ignore list runs everything" {
  local f
  for f in _queue/queue.sh _taskid/new.sh tools/x.ts .claude-plugin/plugin.json README.md dev/docs/a.md new-folder/a.md; do
    _pr dev/TODO/a.md "$f"
    [ "$(_needs pull_request)" = run=true ] || { echo "skipped for $f"; return 1; }
  done
}

@test "code moved into an ignored folder runs everything" {
  _pr
  git checkout -q topic && git mv code.sh dev/JOURNAL/code.sh && git commit -qm move
  git checkout -q main && git merge -q --no-ff topic -m merge
  [ "$(_needs pull_request)" = run=true ]
}

@test "a push is compared with the commit before it" {
  _pr dev/TODO/a.md
  [ "$(_needs push "$(git rev-parse HEAD^1)")" = run=false ]
}

@test "when the look fails, or changes nothing, everything runs" {
  _pr dev/TODO/a.md
  [ "$(_needs push 0000000000000000000000000000000000000000)" = run=true ]
  [ "$(_needs push "")" = run=true ]
  [ "$(_needs workflow_dispatch)" = run=true ]
  git checkout -q topic                              # not a merge commit
  [ "$(_needs pull_request)" = run=true ]
  [ "$(_needs push HEAD)" = run=true ]               # no changed file
  cd "$BATS_TEST_TMPDIR"                             # not a repository
  [ "$(GIT_CEILING_DIRECTORIES="$BATS_TEST_TMPDIR" _needs pull_request)" = run=true ]
}

# ── all-tests ───────────────────────────────────────────────────────────────

# _all <event> <run> <job=result>... : the verdict on a needs object
_all() {
  local event="$1" run="$2" json='{}' pair; shift 2
  for pair in "$@"; do
    json=$(jq -c --arg j "${pair%=*}" --arg r "${pair#*=}" '.[$j] = {result: $r, outputs: {}}' <<<"$json")
  done
  json=$(jq -c --arg run "$run" 'if .changes then .changes.outputs.run = $run else . end' <<<"$json")
  NEEDS="$json" EVENT="$event" run bash "$SCRIPTS/all-tests.sh"
}

@test "all-tests is green when every job succeeded" {
  _all pull_request true changes=success bats=success repeat-changed-tests=success
  [ "$status" -eq 0 ]
}

@test "all-tests is red for a failed, cancelled, wrongly skipped or missing result" {
  local r
  for r in failure cancelled skipped ""; do
    _all pull_request true changes=success bats=success hud-ts="$r"
    [ "$status" -eq 1 ] || { echo "green for '$r'"; return 1; }
    [[ "$output" == *"RED hud-ts"* ]]
  done
  _all pull_request true bats=success; [ "$status" -eq 1 ]        # no changes job
  _all pull_request "" changes=failure bats=success; [ "$status" -eq 1 ]
  _all pull_request "" changes=failure bats=skipped; [ "$status" -eq 1 ]
  NEEDS='' run bash "$SCRIPTS/all-tests.sh"; [ "$status" -eq 1 ]
  NEEDS='{}' run bash "$SCRIPTS/all-tests.sh"; [ "$status" -eq 1 ]
}

@test "all-tests accepts the two skips the rules allow" {
  _all pull_request false changes=success bats=skipped repeat-changed-tests=skipped
  [ "$status" -eq 0 ]
  _all push true changes=success bats=success repeat-changed-tests=skipped
  [ "$status" -eq 0 ]
  _all pull_request true changes=success repeat-changed-tests=skipped
  [ "$status" -eq 1 ]
  _all workflow_dispatch true changes=success repeat-changed-tests=skipped
  [ "$status" -eq 1 ]
  _all pull_request false changes=success bats=failure
  [ "$status" -eq 1 ]
}

# ── no test file is forgotten ───────────────────────────────────────────────

@test "every test file in the tree is run by a job all-tests needs" {
  run python3 "$SCRIPTS/unrun-tests.py" "$REPO_ROOT"
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "a forgotten test file is named" {
  local repo="$BATS_TEST_TMPDIR/forgot" f
  git init -q "$repo"
  mkdir -p "$repo/.github/workflows" "$repo/.github/scripts"
  cp "$WORKFLOW" "$repo/.github/workflows/"
  cp "$SCRIPTS/bats-shard.sh" "$repo/.github/scripts/"
  for f in tests/a.bats other/b.bats pkg/test_c.py pkg/d_test.go web/e.spec.js tests/fixtures/test_data.py; do
    mkdir -p "$repo/$(dirname "$f")" && : > "$repo/$f"
  done
  run python3 "$SCRIPTS/unrun-tests.py" "$repo"
  [ "$status" -eq 1 ]
  [ "$(sed 's/.*: //' <<<"$output" | LC_ALL=C sort | tr '\n' ' ')" = "other/b.bats pkg/d_test.go pkg/test_c.py web/e.spec.js " ]
}

# ── repeat new and changed tests ────────────────────────────────────────────

# Inside a bats test, `bats` on PATH is its internal script: give the nested run the real command.
_repeat() {
  PATH="$(tr ':' '\n' <<<"$PATH" | grep -v '/libexec/bats-core$' | paste -sd: -)" \
    run python3 "$SCRIPTS/repeat-tests.py" --jobs 1 "$@"
}

@test "a test that fails once is red, with the pass number and its output" {
  local f="$BATS_TEST_TMPDIR/third.bats"
  printf '@test "fails on the third run" {\n  echo x >> "%s"\n  [ "$(wc -l < "%s")" -ne 3 ]\n}\n' \
    "$BATS_TEST_TMPDIR/n" "$BATS_TEST_TMPDIR/n" > "$f"
  _repeat --max-passes 5 "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED on pass 3"* ]]
  [[ "$output" == *"not ok 1 fails on the third run"* ]]
  [ "$(wc -l < "$BATS_TEST_TMPDIR/n")" -eq 3 ]   # no rerun after the failure
}

@test "a stable test runs up to the pass limit and is green" {
  local f="$BATS_TEST_TMPDIR/ok.bats"
  printf '@test "ok" {\n  echo x >> "%s"\n}\n' "$BATS_TEST_TMPDIR/n" > "$f"
  _repeat --min-passes 2 --max-passes 4 "$f"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$BATS_TEST_TMPDIR/n")" -eq 4 ]
  [[ "$output" == *"4 passes"* ]]
}

@test "the time budget ends the repeats and says which file got too few" {
  local f="$BATS_TEST_TMPDIR/slow.bats"
  printf '@test "slow" {\n  sleep 1\n}\n' > "$f"
  _repeat --budget 0.5 "$f"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 passes"*"under 20: time budget"* ]]
}

@test "every changed test gets a pass even when the budget is used up" {
  local a="$BATS_TEST_TMPDIR/a.bats" b="$BATS_TEST_TMPDIR/b.bats"
  printf '@test "a" {\n  true\n}\n' > "$a"
  printf '@test "b" {\n  false\n}\n' > "$b"
  _repeat --budget 0 "$a" "$b"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAILED on pass 1 of $b"* ]]
}

# The rule itself, called directly: no clock decides this test.
@test "the budget is shared by time: a quick file catches up in passes, a changed test comes first" {
  run env PYTHONDONTWRITEBYTECODE=1 python3 -c 'import importlib.util, sys
spec = importlib.util.spec_from_file_location("r", sys.argv[1]); r = importlib.util.module_from_spec(spec)
spec.loader.exec_module(r)
files = [(1, "slow"), (1, "quick"), (2, "other")]
passes, spent, last = dict.fromkeys(("slow", "quick", "other"), 0), {}, {}
spent.update(slow=0.0, quick=0.0, other=0.0); last.update(spent)
cost = {"slow": 10.0, "quick": 1.0, "other": 1.0}
left, order = 40.0, []
while (p := r.choose(files, passes, spent, last, left, 20, 200)) is not None:
    passes[p] += 1; spent[p] += cost[p]; last[p] = cost[p]; left -= cost[p]; order.append(p)
print(order[:3], passes["quick"] >= 18, passes["slow"] <= 3, passes["other"])' "$SCRIPTS/repeat-tests.py"
  [ "$status" -eq 0 ]
  [ "$output" = "['slow', 'quick', 'quick'] True True 0" ]
}

@test "it picks the changed bats files first, then those that name a changed script" {
  local repo="$BATS_TEST_TMPDIR/pick"
  git init -q -b main "$repo" && cd "$repo" && git_identity "$repo"
  mkdir -p tests _queue
  echo a > _queue/queue.sh
  printf '@test "q" { [ -n _queue/queue.sh ]; }\n' > tests/uses.bats
  printf '@test "n" { true; }\n' > tests/unrelated.bats
  printf 'S="$R/_queue"\n@test "v" { [ -n "$S/queue.sh" ]; }\n' > tests/variable.bats
  git add . && git commit -qm base && git checkout -qb topic
  echo b > _queue/queue.sh && echo doc > README.md
  printf '@test "new" { true; }\n' > tests/new.bats
  git add . && git commit -qm change
  git checkout -q main && git merge -q --no-ff topic -m merge
  run env PYTHONDONTWRITEBYTECODE=1 python3 -c 'import importlib.util, sys
spec = importlib.util.spec_from_file_location("r", sys.argv[1]); r = importlib.util.module_from_spec(spec)
spec.loader.exec_module(r); print(r.pick("HEAD^1"))' "$SCRIPTS/repeat-tests.py"
  [ "$status" -eq 0 ]
  [ "$output" = "[(1, 'tests/new.bats'), (2, 'tests/uses.bats'), (2, 'tests/variable.bats')]" ]
}

@test "nothing to repeat is green" {
  _pr README.md
  run python3 "$SCRIPTS/repeat-tests.py"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no new or changed bats file"* ]]
}
