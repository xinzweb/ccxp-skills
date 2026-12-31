#!/usr/bin/env bats
# Tests for address-pr/scripts/pre-merge-check.sh's GH_SH resolution — pins
# T20260914-384424's fix (no hardcoded ~/.claude/skills wrapper path that broke under a
# plugin-only install (confirmed failing with "could not determine repo"
# before this fix).

load test_helper

SCRIPT_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SCRIPT="$REPO_ROOT/address-pr/scripts/pre-merge-check.sh"

setup() {
  fakebin="$BATS_TEST_TMPDIR/fakebin"
  mkdir -p "$fakebin"
  export STUB_DIR="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUB_DIR"
  printf 'Markdown Lint\tpass\t1s\thttp://example.com\n' > "$STUB_DIR/checks"
  cat > "$fakebin/gh-stub.sh" <<'STUB'
#!/usr/bin/env bash
# $STUB_DIR/checks: the `pr checks` rows; checks_rc: its exit; workflow: the one workflow file
# of the repo (absent: no workflows, HTTP 404); broken: the workflows cannot be read.
# body: the PR description; body_broken: reading it fails; nodate: no push date and no Copilot comment;
# threads2: a second page of review threads exists.
case "$*" in
  *"api graphql"*"after=CUR1"*) cat "$STUB_DIR/threads2"; exit 0 ;;
  *"--json baseRefName,headRefOid"*) printf 'main\nabc123\n'; exit 0 ;;
  *"contents/.github/workflows/tests.yml"*) cat "$STUB_DIR/workflow"; exit 0 ;;
  *"contents/.github/workflows"*)
    if [ -e "$STUB_DIR/broken" ]; then echo "gh: Bad gateway (HTTP 502)" >&2; exit 1; fi
    if [ -e "$STUB_DIR/workflow" ]; then echo ".github/workflows/tests.yml"; exit 0; fi
    echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
esac
case "$1 $2" in
  "repo view")
    echo "acme-org/acme-repo" ;;
  "pr checks")
    cat "$STUB_DIR/checks"; exit "$(cat "$STUB_DIR/checks_rc" 2>/dev/null || echo 0)" ;;
  "api graphql")
    date='"2025-01-01T00:00:00Z"'; [ -e "$STUB_DIR/nodate" ] && date=null
    page='{"hasNextPage":false,"endCursor":null}'; [ -e "$STUB_DIR/threads2" ] && page='{"hasNextPage":true,"endCursor":"CUR1"}'
    printf '{"data":{"repository":{"pullRequest":{"reviews":{"nodes":[]},"commits":{"nodes":[{"commit":{"pushedDate":%s}}]},"reviewThreads":{"pageInfo":%s,"nodes":[]}}}}}\n' "$date" "$page" ;;
  "api /repos/acme-org/acme-repo/issues/42/comments")
    if [ -e "$STUB_DIR/nodate" ]; then echo '[]'; else echo '[{"user":{"login":"Copilot"},"created_at":"2026-01-02T00:00:00Z"}]'; fi ;;
  "pr view")
    if [ -e "$STUB_DIR/body_broken" ]; then echo "gh: Bad gateway (HTTP 502)" >&2; exit 1; fi
    if [ -e "$STUB_DIR/body" ]; then cat "$STUB_DIR/body"; else printf '### Pre-merge\n- [x] done\n'; fi ;;
  *)
    echo "unhandled gh-stub invocation: $*" >&2
    exit 1 ;;
esac
STUB
  chmod +x "$fakebin/gh-stub.sh"
}

@test "resolves gh via GH_SH override, not a hardcoded ~/.claude/skills path" {
  run env GH_SH="$fakebin/gh-stub.sh" bash "$SCRIPT" 42
  [ "$status" -eq 0 ]
  [[ "$output" == *"ALL CHECKS PASSED"* ]]
}

@test "default GH_SH is bare gh, no hardcoded ~/.claude/skills path" {
  ! grep -q '\~/\.claude/skills' "$SCRIPT"
  grep -q '^GH_SH="${GH_SH:-gh}"' "$SCRIPT"
}

_gate() { run env GH_SH="$fakebin/gh-stub.sh" bash "$SCRIPT" 42; }
_pipeline() { printf 'on:\n  pull_request:\njobs:\n  all-tests:\n    runs-on: x\n' > "$STUB_DIR/workflow"; }
_none() { echo "no checks reported on the 'topic' branch" > "$STUB_DIR/checks"; echo 1 > "$STUB_DIR/checks_rc"; }

@test "all-tests passed: ready" {
  _pipeline
  printf 'all-tests\tpass\t1s\tu\n' >> "$STUB_DIR/checks"
  _gate
  [ "$status" -eq 0 ]
  [[ "$output" == *"all-tests included"* ]]
}

@test "a repo with an all-tests job: no checks at all is not a pass" {
  _pipeline; _none
  _gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"No all-tests check for this head"* ]]
}

@test "a repo with an all-tests job: other checks passed, the test workflow never started" {
  _pipeline
  _gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"No all-tests check for this head"* ]]
}

@test "a repo without workflows, or without an all-tests job, may have no checks" {
  _none
  _gate
  [ "$status" -eq 0 ]
  [[ "$output" == *"No CI checks"* ]]
  printf 'on:\n  pull_request:\njobs:\n  lint:\n    runs-on: x\n' > "$STUB_DIR/workflow"
  _gate
  [ "$status" -eq 0 ]
}

@test "workflows that cannot be read block the merge" {
  _none; : > "$STUB_DIR/broken"
  _gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"Cannot read the workflows"* ]]
}

@test "a cancelled check blocks the merge" {
  printf 'all-tests\tcancel\t1s\tu\n' >> "$STUB_DIR/checks"
  _gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"cancelled"* ]]
}

@test "a skipped all-tests is not a pass" {
  printf 'all-tests\tskipping\t0\tu\n' >> "$STUB_DIR/checks"
  _gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"all-tests did not pass"* ]]
}

@test "an error instead of a check list blocks the merge" {
  echo "HTTP 502: Bad Gateway" > "$STUB_DIR/checks"; echo 1 > "$STUB_DIR/checks_rc"
  _gate
  [ "$status" -eq 1 ]
  [[ "$output" == *"Failed to get CI status"* ]]
}

# ── could not read, could not run or did not look is never a pass (T20261230-204727) ──

_body() { printf -- "$1" > "$STUB_DIR/body"; }
_blocked() { _gate; [ "$status" -eq 1 ] && [[ "$output" == *"$1"* ]]; }
_passes() { _gate; [ "$status" -eq 0 ] || { echo "$output"; return 1; }; }

@test "a PR description that cannot be read blocks the merge" {
  : > "$STUB_DIR/body_broken"
  _blocked "Cannot read the PR description"
}

@test "a passing check whose name or link says fail or pending does not block" {
  printf 'test-failover\tpass\t1s\thttps://x/failover\npending-queue-test\tpass\t1s\thttps://x/pending\nfail-fast\tskipping\t0\thttps://x/y\n' > "$STUB_DIR/checks"
  _passes
}

@test "the state column blocks: fail, pending, and a state the gate does not know" {
  printf 'unit\tfail\t1s\tu\n' > "$STUB_DIR/checks"; echo 1 > "$STUB_DIR/checks_rc"
  _blocked "CI has failures"
  printf 'unit\tpending\t0\tu\n' > "$STUB_DIR/checks"; echo 8 > "$STUB_DIR/checks_rc"
  _blocked "CI still pending"
  printf 'unit\tmystery\t0\tu\n' > "$STUB_DIR/checks"; echo 0 > "$STUB_DIR/checks_rc"
  _blocked "unknown check state"
}

@test "an empty check list with exit 0 is not a pass" {
  : > "$STUB_DIR/checks"
  _blocked "Failed to get CI status"
}

@test "gh pr checks failing although every row passed is not a pass" {
  echo 1 > "$STUB_DIR/checks_rc"
  _blocked "gh pr checks exited 1"
}

@test "unchecked items count when indented, numbered, or written with * or +" {
  local item
  for item in '- [x] a\n  - [ ] nested' '* [ ] star' '+ [ ] plus' '1. [ ] numbered' '\t- [ ] tabbed' '- [ ] plain'; do
    _body "### Pre-merge\n$item\n"
    _blocked "1 unchecked pre-merge item" || { echo "passed: $item"; return 1; }
  done
}

@test "an unchecked item after a mere mention of a section heading still counts" {
  _body '- [ ] to do\n\nsee the ### Pre-merge part below\n'
  _blocked "1 unchecked pre-merge item"
  _body '### Pre-merge\n- [x] a\n\nnothing goes under ### Post-merge here\n- [ ] still to do\n### Post-merge\n- [ ] later\n'
  _blocked "1 unchecked pre-merge item"
}

@test "post-merge items do not block" {
  _body '### Pre-merge\n- [x] a\n### Post-merge\n- [ ] later\n  * [ ] later too\n'
  _passes
}

# Today's gate blocked a top-level box wherever it stood; the other forms are read the same way.
@test "a box in fenced code or a comment counts too, and the refusal says how to write an example" {
  _body '### Pre-merge\r\n- [x] a\r\n\r\n```md\r\n  * [ ] example\r\n```\r\n'
  _blocked "1 unchecked pre-merge item"
  [[ "$output" == *"write an example as [_]"* ]]
  _body '### Pre-merge\n<!--\n  - [ ] template hint\n-->\n'
  _blocked "1 unchecked pre-merge item"
  _body '### Pre-merge\n- [x] a\n```\n[_] example\n```\n'
  _passes
}

@test "a heading in a comment moves nothing" {
  _body '### Pre-merge\n<!--\n### Post-merge\n-->\n- [ ] still to do\n'
  _blocked "1 unchecked pre-merge item"
  _body '- [ ] to do\n<!--\n### Pre-merge\n-->\n- [x] a\n'
  _blocked "1 unchecked pre-merge item"
}

@test "a fenced heading does not end the pre-merge part" {
  _body '### Pre-merge\n```\n### Post-merge\n```\n- [ ] still to do\n'
  _blocked "1 unchecked pre-merge item"
}

@test "an unclosed fence or comment hides nothing from the gate" {
  _body '### Pre-merge\n```\n- [ ] hidden\n'
  _blocked "1 unchecked pre-merge item"
  _body '### Pre-merge\n<!--\n- [ ] hidden\n'
  _blocked "1 unchecked pre-merge item"
  _body '### Pre-merge\nthe marker <!-- starts a comment\n- [ ] to do\n-->\n'
  _blocked "1 unchecked pre-merge item"
}

# Bodies in which GitHub shows the box although a fence or a comment seems to stand before it.
@test "what looks like a fence or a comment hides no item" {
  local body
  for body in \
    '## Intro\n\n    ```\n\n### Pre-merge\n- [ ] MUSTBLOCK\n\n```bash\ncmd\n```\n' \
    '### Pre-merge\n1. run\n   ```\n   cmd\n- [ ] MUSTBLOCK\n\n```bash\nx\n```\n' \
    '### Pre-merge\n<!-->\n- [ ] MUSTBLOCK\n<!-- end -->\n' \
    '### Pre-merge\n<pre>\n```\n</pre>\n- [ ] MUSTBLOCK\n\n```\ny\n```\n' \
    '### Pre-merge\n<details>\n```\n</details>\n\n- [ ] MUSTBLOCK\n\n```\ny\n```\n' \
    '### Pre-merge\n  ```\ncmd\n  ```\n  - [ ] MUSTBLOCK\n\ndone\n' \
    '### Pre-merge\n1. step\n\n- next\n  ```make\n  all:\n\techo hi\n  ```\n  - [ ] MUSTBLOCK\n\ndone\n' \
    '### Pre-merge\n<b>Output:</b>\n```\na\n\nb\n```\n- [ ] MUSTBLOCK\n\n```\ny\n```\n'; do
    _body "$body"
    _blocked "1 unchecked pre-merge item" || { echo "passed: $body"; return 1; }
  done
}

@test "without a push date the gate does not claim Copilot reviewed" {
  : > "$STUB_DIR/nodate"
  _passes
  [[ "$output" != *"Copilot Coding Agent"* ]]
  [[ "$output" == *"No unresolved review threads"* ]]
}

@test "review threads past the first page are read" {
  printf '{"data":{"repository":{"pullRequest":{"reviewThreads":{"pageInfo":{"hasNextPage":false},"nodes":[{"isResolved":false}]}}}}}\n' > "$STUB_DIR/threads2"
  _blocked "1 unresolved comment"
  echo 'not json' > "$STUB_DIR/threads2"
  _gate
  [ "$status" -ne 0 ]
}
