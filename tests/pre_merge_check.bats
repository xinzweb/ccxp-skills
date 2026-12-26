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
case "$*" in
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
    cat <<'JSON'
{"data":{"repository":{"pullRequest":{
  "reviews":{"nodes":[]},
  "commits":{"nodes":[{"commit":{"pushedDate":"2025-01-01T00:00:00Z"}}]},
  "reviewThreads":{"nodes":[]}
}}}}
JSON
    ;;
  "api /repos/acme-org/acme-repo/issues/42/comments")
    echo '[{"user":{"login":"Copilot"},"created_at":"2026-01-02T00:00:00Z"}]' ;;
  "pr view")
    printf '### Pre-merge\n- [x] done\n' ;;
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
