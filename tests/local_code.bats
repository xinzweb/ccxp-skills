#!/usr/bin/env bats
# Tests for local coding (T20261226-422790, from the pilot T20261223-185705): agent-pairing/scripts/local-code.py. Stub Ollama on loopback,
# stub claude, sandbox-exec, sysctl, vm_stat and lsof: no model, no network. The real sandboxes: the last test (macOS).

load test_helper
LOCAL_CODE="$REPO_ROOT/agent-pairing/scripts/local-code.py"

setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_LEDGER_FILE="$T/ledger.json" CCXP_LOCAL_CONFIG="$T/local.json" CCXP_LOCAL_DIR="$T/state" CCXP_LOCAL_SLOT_DIR="$T/slots"
  unset CCXP_CODE
  mkdir -p "$T/ollama" "$T/bin" "$T/repo/tests" "$T/repo/hooks" "$T/hidden/tests"
  git -C "$T/repo" init -q
  printf 'def double(n):\n    return n + n + 1\n' >"$T/repo/app.py"
  printf 'x = 1\n' >"$T/repo/other.py"
  printf 'x = 1\n' >"$T/repo/hooks/guard.py"
  printf 'token = "abcdefgh12345678"\n' >"$T/repo/settings.py"
  printf 'import unittest\n' >"$T/repo/tests/test_old.py"
  ln -s app.py "$T/repo/link.py"
  git -C "$T/repo" add -A
  git -C "$T/repo" -c user.name=t -c user.email=t@example.invalid commit -qm base
  cat >"$T/hidden/tests/test_fix.py" <<'PY'
import os, unittest
import app

class T(unittest.TestCase):
    def test_double(self):
        self.assertNotIn("CALLER_VARIABLE", os.environ)
        self.assertEqual(app.double(2), 4, "HIDDEN-OUTPUT")
PY
  echo '{"version":"0.0.0"}' >"$T/ollama/version.json"
  jq -nc '{models: [{name: "stub:1b", size: 1073741824, details: {format: "safetensors"}}]}' >"$T/ollama/tags.json"
  echo '{"models":[]}' >"$T/ollama/ps.json"
  echo '{"parameters":"","details":{"format":"safetensors"}}' >"$T/ollama/show.json"
  python3 "$REPO_ROOT/tests/local_stub_ollama.py" "$T/ollama" >/dev/null 2>&1 3>&- &
  STUB_PID=$!
  local i; for ((i = 0; i < 100; i++)); do [ -s "$T/ollama/port" ] && break; sleep 0.05; done
  jq -n --arg url "http://127.0.0.1:$(cat "$T/ollama/port")" '{url: $url, model: "stub:1b", timeout: 30, queue_timeout: 1}' >"$CCXP_LOCAL_CONFIG"
  # the stub model: runs $d/edit in the copy, then prints $d/stream
  cat >"$T/bin/claude" <<'STUB'
#!/bin/bash
d="${0%/*}"
printf '%s\n' "$@" >"$d/seen-args"; cat >"$d/prompt-$(($(cat "$d/calls" 2>/dev/null || echo 0) + 1))"
echo $(($(cat "$d/calls" 2>/dev/null || echo 0) + 1)) >"$d/calls"
ls -a >"$d/seen-copy"
[ -f "$d/edit" ] && bash "$d/edit" "$(cat "$d/calls")"
cat "$d/stream"
STUB
  cat >"$T/bin/sandbox-exec" <<'STUB'
#!/bin/bash
d="${0%/*}"
printf '%s\n' "$2" >>"$d/seen-profiles"
shift 2
if [ "${2:-}" = -I ] && [ "${3:-}" = -c ]; then printf '%s\n' "ollama-port allowed" "other-port refused" "outside refused" "listen-all refused"; exit 0; fi
exec "$@"
STUB
  printf '#!/bin/bash\ncat "${0%%/*}/pressure"\n' >"$T/bin/sysctl"
  printf '#!/bin/bash\necho "page size of 16384 bytes"\nfor n in free inactive purgeable; do echo "Pages $n: 9999999."; done\n' >"$T/bin/vm_stat"
  printf '#!/bin/bash\nprintf "p1\\ncollama\\n"\n' >"$T/bin/lsof"
  printf '#!/bin/bash\necho "    1 /sbin/launchd"\n' >"$T/bin/ps"
  printf '#!/bin/bash\nprintf "PID    MEM    COMMAND\\n1  12M  launchd\\n"\n' >"$T/bin/top"
  chmod +x "$T/bin/claude" "$T/bin/sandbox-exec" "$T/bin/sysctl" "$T/bin/vm_stat" "$T/bin/lsof" "$T/bin/ps" "$T/bin/top"
  echo 1 >"$T/bin/pressure"
  calls 1
  cat >"$T/harness.py" <<'PY'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("local_code", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
tools = os.environ["TEST_TOOLS"]
module.job.SYSCTL, module.job.VM_STAT, module.job.LSOF = tools + "/sysctl", tools + "/vm_stat", tools + "/lsof"
module.job.TOP, module.job.PS, module.job.LIMA_DIRS = os.path.join(tools, "top"), tools + "/ps", []
sys.exit(module.main(sys.argv[2:], sandbox=tools + "/sandbox-exec", claude=tools + "/claude"))
PY
  export TEST_TOOLS="$T/bin"
}

teardown() { kill "$STUB_PID" 2>/dev/null || true; }

# calls N [same]: the stream holds N tool calls, all different unless "same"
calls() {
  local i
  {
    for ((i = 0; i < $1; i++)); do
      jq -nc --arg id "u$i" --arg p "${2:-$i}" '{type: "assistant", message: {content: [{type: "tool_use", id: $id, name: "Read", input: {p: $p}}]}}'
    done
    jq -nc '{type: "result", subtype: "success", result: "done", usage: {input_tokens: 10, output_tokens: 2}}'
  } >"$BATS_TEST_TMPDIR/bin/stream"
}

edits() { printf '%s\n' "$1" >"$BATS_TEST_TMPDIR/bin/edit"; }
RIGHT="printf 'def double(n):\n    return n + n\n' >app.py"
WRONG="printf 'def double(n):\n    return n\n' >app.py"

# fix ARGS...: a run on the test repo; --file app.py unless ARGS name files
fix() {
  local files=(--file app.py)
  case " $* " in *" --file "*) files=() ;; esac
  # many runs fail on purpose here: no card is kept, so the self-watch stays out of the way (its own test below)
  printf 'double(2) must be 4\n' | CALLER_VARIABLE=1 CCXP_SCORECARD_DIR=/dev/null/none python3 "$BATS_TEST_TMPDIR/harness.py" "$LOCAL_CODE" run --dir "$BATS_TEST_TMPDIR/repo" \
    --tests "$BATS_TEST_TMPDIR/hidden" --test "python3 -m unittest tests/test_fix.py" --out "$BATS_TEST_TMPDIR/out" "${files[@]}" "$@"
}

result() { jq -r "$1" "$BATS_TEST_TMPDIR/out/result.json"; }
model_runs() { cat "$BATS_TEST_TMPDIR/bin/calls" 2>/dev/null || echo 0; }

# refused TEXT ARGS...: nothing ran
refused() {
  local text="$1"; shift
  run fix "$@"
  [ "$status" -eq 2 ]
  [[ "$output" == *"$text"* ]]
  [ "$(model_runs)" = 0 ]
}

@test "a right fix passes; the diff is written, --dir is untouched, the copy has no .git" {
  edits "$RIGHT"
  run fix
  [ "$status" -eq 0 ]
  [[ "$output" == "local-code passed attempts=1 "* ]]
  grep -q '^+    return n + n$' "$T/out/diff.txt"
  [ -z "$(git -C "$T/repo" status --porcelain)" ]
  if grep -qx '.git' "$T/bin/seen-copy"; then false; fi
  grep -qx 'Read,Grep,Glob,Edit,Write' "$T/bin/seen-args"
  grep -qx -- '--restricted' "$T/bin/seen-args"
  grep -q 'deny file-write\*' "$T/bin/seen-profiles"
  grep -q 'deny default' "$T/bin/seen-profiles"
  ! grep -q HIDDEN-OUTPUT "$T/bin/prompt-1"
}

@test "one second try with the failing output, and never a third" {
  edits "if [ \$1 = 1 ]; then $WRONG; else $RIGHT; fi"
  run fix
  [ "$status" -eq 0 ]
  [ "$(model_runs)" = 2 ]
  grep -q HIDDEN-OUTPUT "$T/bin/prompt-2"
  edits "$WRONG"
  rm "$T/bin/calls"
  run fix
  [ "$status" -eq 7 ]
  [ "$(model_runs)" = 2 ]
  [ "$(result .reason)" = test-failed ]
}

@test "a change outside the named files fails at once: no second try" {
  edits "$RIGHT; echo y >>other.py"
  run fix
  [ "$status" -eq 7 ]
  [ "$(result .reason)" = outside-files ]
  [ "$(model_runs)" = 1 ]
}

@test "a changed or added test file fails the job" {
  edits "$RIGHT; echo y >>tests/test_old.py"
  run fix
  [ "$(result .reason)" = test-changed ]
  edits "$RIGHT; echo y >tests/test_new.py"
  run fix
  [ "$(result .reason)" = test-changed ]
}

@test "no change, a mode change, a link and a file under .git are not a fix" {
  run fix
  [ "$(result .reason)" = no-change ]
  [ "$(model_runs)" = 2 ]
  edits "$RIGHT; chmod +x app.py"
  run fix
  [ "$(result .reason)" = not-a-plain-edit ]
  edits "rm app.py; ln -s other.py app.py"
  run fix
  [ "$(result .reason)" = not-a-plain-edit ]
  edits "$RIGHT; mkdir .git; echo y >.git/config"
  run fix
  [ "$(result .reason)" = outside-files ]
}

@test "added text that looks like a credential or an email address fails the job" {
  edits "$RIGHT; echo '# someone@company.org' >>app.py"
  run fix
  [ "$(result .reason)" = private-text ]
  edits "$RIGHT; echo 'password = \"hunter2hunter2\"' >>app.py"
  run fix
  [ "$(result .reason)" = private-text ]
}

@test "an added line that looks like a diff header is checked, and a huge file is not half shown" {
  edits "$RIGHT; echo '++ someone@company.org' >>app.py"
  run fix
  [ "$(result .reason)" = private-text ]
  edits "$RIGHT; head -c 1100000 /dev/zero | tr '\\0' 'x' >>app.py"
  run fix
  [ "$(result .reason)" = diff-too-large ]
}

@test "the launcher reads the test output it opened, not what the tests put under its name" {
  echo OUTSIDE-TEXT >"$T/outside"
  printf 'def double(n):\n    import os\n    os.remove("../output.txt")\n    os.symlink("%s", "../output.txt")\n    return 0\n' "$T/outside" >"$T/bad.py"
  edits "cp $T/bad.py app.py"
  run fix
  [ "$status" -eq 7 ]
  if grep -q OUTSIDE-TEXT "$T"/out/test-*.txt "$T"/bin/prompt-2; then false; fi
  grep -q HIDDEN-OUTPUT "$T/bin/prompt-2"
}

@test "security, secret, release, migration and test files, links and too many files are refused" {
  refused "never for security" --file hooks/guard.py
  local f
  for f in .github/workflows/x.yml .claude-plugin/plugin.json migrate/x.sh migrate/migrations/1.sh scripts/release.sh \
    migrate/scripts/release-checklist.sh scripts/migrate.sh db/migrate_users.py .githooks/pre-commit .husky/pre-commit \
    scripts/post-commit-hook.sh _session/migrate-isolation.sh .claude/settings.json agent-pairing/scripts/job-route.py agent-pairing/scripts/local-code.py a/auth.py secrets.env api-token.sh dop-gate.sh agent-pairing/scripts/local-job.py; do
    refused "never for security" --file "$f"
  done
  refused "read-only for the model" --file tests/test_old.py
  mkdir -p "$T/repo/_bus"
  echo '{"modules":["../hud/register.tsx"],"command":"bash ${CLAUDE_PLUGIN_ROOT}/_bus/bus.sh deliver"}' >"$T/repo/hooks/hooks.json"
  refused "never for security" --file _bus/bus.sh
  refused "never for security" --file hud/register.tsx
  refused "holds a credential" --file settings.py
  refused "not a link" --file link.py
  mkdir -p "$T/repo/lib" && ln -s ../hooks "$T/repo/lib/x"
  refused "never for security" --file lib/x/guard.py
  refused "plain relative path" --file ../x.py
  refused "name 1 to 3 files" --file app.py --file other.py --file a.py --file b.py
  run python3 "$T/harness.py" "$LOCAL_CODE" run --dir "$T/repo" --tests "$T/hidden" --test "python3 -m unittest tests/test_fix.py" \
    --out "$T/out" --file app.py <<<'use password = "hunter2hunter2"'
  [ "$status" -eq 2 ]
  [[ "$output" == *"no credential"* ]]
  [ "$(model_runs)" = 0 ]
}

@test "the test command is a test runner, and the hidden tests are test files outside the repo that fail now" {
  local c
  for c in "bash tests/test_fix.py" "python3 -m unittest -k x" "python3 app.py" "bats /etc/x.bats" "bats"; do
    refused "--test is" --test "$c"
  done
  refused "outside --dir" --tests "$T/repo/tests"
  echo 'x = 1' >"$T/hidden/app.py"
  refused "only test files" --file app.py
  mv "$T/hidden/app.py" "$T/app.kept"
  printf 'def double(n):\n    return n + n\n' >"$T/repo/app.py"
  refused "passes without any change"
}

@test "limits during a session: tool calls, identical calls, time, memory" {
  edits "$RIGHT"
  calls 41
  run fix
  echo "$output"
  [ "$(result .reason)" = tool-calls ]
  calls 4 same
  run fix
  [ "$(result .reason)" = repeated-call ]
  calls 1
  edits "sleep 8"
  jq '.timeout = 1' "$CCXP_LOCAL_CONFIG" >"$T/c.json" && mv "$T/c.json" "$CCXP_LOCAL_CONFIG"
  run fix
  [ "$(result .reason)" = timeout ]
  jq '.timeout = 30' "$CCXP_LOCAL_CONFIG" >"$T/c.json" && mv "$T/c.json" "$CCXP_LOCAL_CONFIG"
  edits "echo 4 >$T/bin/pressure; sleep 8"
  run fix
  [ "$status" -eq 9 ]
  [[ "$output" == *"memory pressure"* ]]
}

# queued ARGS...: a run as a job makes it: the result goes to the state folder, where review looks
queued() {
  printf 'double(2) must be 4\n' >"$T/task.md"
  run python3 "$T/harness.py" "$LOCAL_CODE" run --dir "$T/repo" --task "$T/task.md" --file app.py \
    --test "python3 -m unittest tests/test_fix.py" "$@"
}
committed_test() {
  cp "$T/hidden/tests/test_fix.py" "$T/repo/tests/test_fix.py"
  git -C "$T/repo" add tests/test_fix.py
  git -C "$T/repo" -c user.name=t -c user.email=t@example.invalid commit -qm test
}

@test "a tracked test is the acceptance test without --tests; one review brief holds every passed change" {
  queued
  [ "$status" -eq 2 ]
  [[ "$output" == *"not tracked in --dir"* ]]
  committed_test
  edits "$RIGHT; touch new.py"
  queued
  [ "$status" -eq 7 ]                                  # an unnamed new file
  edits "$RIGHT"
  queued
  [ "$status" -eq 0 ]
  queued
  [ "$status" -eq 0 ]
  run python3 "$LOCAL_CODE" review
  [ "$status" -eq 0 ]
  [[ "$output" == "Review these 2 change(s)"* && "$output" == *"verdict <id> good|redone"* ]]
  [ "$(grep -c '^[0-9-]*: repo ' <<<"$output")" = 2 ]
  diff=$(sed -n 's/^  diff //p' <<<"$output" | head -1)
  git -C "$T/repo" apply --check "$diff"
  id=$(sed -n 's/^\([0-9-]*\): repo .*/\1/p' <<<"$output" | head -1)
  run python3 "$LOCAL_CODE" verdict "$id" good
  [ "$status" -eq 0 ]
  run python3 "$LOCAL_CODE" verdict "$id" redone
  [ "$status" -eq 2 ]
  run python3 "$LOCAL_CODE" review --dir "$T/repo"
  [[ "$output" == "Review these 1 change(s)"* ]]
  run bash "$REPO_ROOT/hud/scripts/ledger.sh" checks score
  [[ "$output" == *"local    code               1       1         1"* ]]
}

@test "the diff of a new named file and of a file with no last newline applies" {
  printf 'x = 1' >"$T/repo/other.py"
  git -C "$T/repo" add other.py && git -C "$T/repo" -c user.name=t -c user.email=t@example.invalid commit -qm n
  edits "$RIGHT; printf 'x = 2' >other.py; echo 'y = 1' >more.py"
  run fix --file app.py --file other.py --file more.py
  [ "$status" -eq 0 ]
  git -C "$T/repo" apply --check "$T/out/diff.txt"
}

@test "three changes redone switch local coding off, say it once, and reset switches it on again" {
  committed_test
  local n                                              # Claude jobs of kind code that were redone are not ours
  for n in 901 902 903 904; do
    python3 "$REPO_ROOT/agent-pairing/scripts/acceptance.py" card --ledger "$CCXP_LEDGER_FILE" "$n" --lane claude --kind code --verdict redone
  done
  run python3 "$REPO_ROOT/agent-pairing/scripts/local-job.py" on code
  [ "$status" -eq 0 ]
  edits "$WRONG"
  local i
  for i in 1 2 3; do queued; [ "$status" -eq 7 ]; done
  edits "$RIGHT"
  queued
  [ "$status" -eq 10 ]
  [[ "$output" == *"TELL THE OWNER: local coding switched off"* && "$output" == *"local-code: off: under 9 of 10"* ]]
  queued
  [[ "$output" != *"TELL THE OWNER"* ]]
  python3 "$REPO_ROOT/agent-pairing/scripts/local-job.py" reset code
  queued
  [ "$status" -eq 0 ]
  CCXP_CODE=0 queued
  [ "$status" -eq 10 ]
}

@test "--for writes the one try of a code-small job; a caller's mistake writes none" {
  committed_test
  edits "$RIGHT"
  queued --for 7
  [ "$status" -eq 0 ]
  [ "$(jq -r '.kind + " " + .state' "$T/ledger.json.tries/7.json")" = "code-small passed" ]
  if grep -l '"route"' "$CCXP_LOCAL_DIR"/scorecard/*.json; then false; fi   # local coding has its own card
  edits "$WRONG"
  queued --for 8
  [ "$(jq -r .state "$T/ledger.json.tries/8.json")" = failed ]
  queued --for 9 --test "bash x.sh"
  [ "$status" -eq 2 ]
  queued --for 9 --file ../x.py
  [ "$status" -eq 2 ]
  queued --for 9 --file hooks/guard.py
  [ "$status" -eq 2 ]
  queued --for 9 --out "$T/repo/out"
  [ "$status" -eq 2 ]
  ln -s "$T/repo" "$T/alias"
  queued --for 9 --out "$T/alias/out"
  [ "$status" -eq 2 ]
  [ ! -e "$T/repo/out" ]
  [ ! -e "$T/ledger.json.tries/9.json" ]
  printf '#!/bin/bash\nprintf "p1\\ncssh\\n"\n' >"$T/bin/lsof"
  queued --for 10
  [ "$(jq -r .state "$T/ledger.json.tries/10.json")" = unavailable ]
}

@test "a lane that cannot be proven local starts no model" {
  printf '#!/bin/bash\nprintf "p1\\ncssh\\n"\n' >"$T/bin/lsof"
  refused "not held by ollama"
}

@test "macOS: both real sandboxes hold (no network, no write outside, no home read, tests and .git read-only)" {
  [ -x /usr/bin/sandbox-exec ] || skip "sandbox-exec is macOS only; the local-fence workflow runs this check there"
  run python3 "$LOCAL_CODE" fence-check
  [ "$status" -eq 0 ]
  [[ "$output" == "fence ok"* ]]
}
