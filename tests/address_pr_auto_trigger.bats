#!/usr/bin/env bats
# approve-dispatch.sh --auto (the §2.d trigger choice) and pr-sync.sh (§1.5).
# Offline: stub gh wrapper, has-lgtm and the _session scripts; nothing touches GitHub.

load test_helper
bats_require_minimum_version 1.5.0

APPROVE="$REPO_ROOT/address-pr/scripts/approve-dispatch.sh"
SYNC="$REPO_ROOT/address-pr/scripts/pr-sync.sh"
SHA=1111111111111111111111111111111111111111

setup() {
  export STUB_DIR="$BATS_TEST_TMPDIR/stub"; mkdir -p "$STUB_DIR"
  export STUB_LOG="$STUB_DIR/calls.log"; : > "$STUB_LOG"
  printf '#!/usr/bin/env bash\necho "gh $*" >> "$STUB_LOG"\ncase "$1 $2" in\n"api repos/{owner}/{repo}/contents/.github/pr-approver") echo "gh: Not Found (HTTP 404)" >&2; exit 1;;\n"workflow view") exit 0;;\n"workflow run") exit 0;;\n"pr view") case "$*" in *url*) echo "https://x/pull/7";; *) echo "{\\"reviews\\":[{\\"state\\":\\"APPROVED\\",\\"commit\\":{\\"oid\\":\\"%s\\"}}]}";; esac;;\nesac\n' "$SHA" > "$STUB_DIR/gh.sh"
  # has-lgtm stub: prints $STUB_LGTM (exit 0) or exits 1; logs its args.
  printf '#!/usr/bin/env bash\necho "has-lgtm $*" >> "$STUB_LOG"\n[ -n "${STUB_LGTM:-}" ] || exit 1\necho "$STUB_LGTM"\n' > "$STUB_DIR/lgtm.sh"
  printf '#!/usr/bin/env bash\necho "status $*" >> "$STUB_LOG"\nexit "${STUB_RC:-0}"\n' > "$STUB_DIR/status.sh"
  printf '#!/usr/bin/env bash\necho "setref $*" >> "$STUB_LOG"\nexit "${STUB_RC:-0}"\n' > "$STUB_DIR/setref.sh"
  printf '#!/usr/bin/env bash\necho "inrepo $*" >> "$STUB_LOG"\nexit 1\n' > "$STUB_DIR/inrepo.sh"
  export GH_SH="$STUB_DIR/gh.sh" HAS_LGTM_SH="$STUB_DIR/lgtm.sh"
  touch "$STUB_DIR/gh.sh"; chmod +x "$STUB_DIR/gh.sh"
  export STATUS_SH="$STUB_DIR/status.sh" SET_PR_REF_SH="$STUB_DIR/setref.sh" IN_THIS_REPO_SH="$STUB_DIR/inrepo.sh"
  export APPROVE_POLL_TRIES=2 APPROVE_POLL_INTERVAL=0
  unset GH_APP_ID GH_APP_PRIVATE_KEY_FILE GH_APP_PRIVATE_KEY
}

@test "--auto with a clean bill dispatches and never asks has-lgtm" {
  run --separate-stderr bash "$APPROVE" 7 "$SHA" --auto --clean-bill
  [ "$status" -eq 0 ]
  [ "$output" = "approved via workflow $SHA" ]
  ! grep -q has-lgtm "$STUB_LOG"
  grep -q 'workflow run pr-approve.yml' "$STUB_LOG"
}

@test "--auto clean bill wins over --findings-open" {
  run --separate-stderr bash "$APPROVE" 7 "$SHA" --auto --clean-bill --findings-open
  [ "$status" -eq 0 ]
}

@test "--auto with an author LGTM dispatches and passes --after through" {
  STUB_LGTM=alice run --separate-stderr bash "$APPROVE" 7 "$SHA" --auto --after 2026-12-01T00:00:00Z
  [ "$status" -eq 0 ]
  grep -q 'has-lgtm 7 --after 2026-12-01T00:00:00Z' "$STUB_LOG"
  [[ "$stderr" == *"approval triggered via LGTM by alice"* ]]
}

@test "--auto LGTM with --findings-open is not-eligible and dispatches nothing" {
  STUB_LGTM=alice run --separate-stderr bash "$APPROVE" 7 "$SHA" --auto --findings-open
  [ "$status" -eq 12 ]
  [ "$output" = "not-eligible" ]
  ! grep -q 'workflow' "$STUB_LOG"
}

@test "--auto with no clean bill and no LGTM is no-trigger (14), nothing dispatched" {
  run --separate-stderr bash "$APPROVE" 7 "$SHA" --auto
  [ "$status" -eq 14 ]
  [ "$output" = "no-trigger" ]
  ! grep -q 'workflow' "$STUB_LOG"
}

@test "--auto is a usage error with --lgtm-by; --after needs --auto" {
  run --separate-stderr bash "$APPROVE" 7 "$SHA" --auto --lgtm-by bob
  [ "$status" -eq 2 ]
  run --separate-stderr bash "$APPROVE" 7 "$SHA" --clean-bill --after 2026-12-01T00:00:00Z
  [ "$status" -eq 2 ]
}

@test "--auto with a clean bill and no workflow stays fail-safe (10)" {
  printf '#!/usr/bin/env bash\n[ "$1" = api ] && echo "gh: Not Found (HTTP 404)"\nexit 1\n' > "$STUB_DIR/gh.sh"
  run --separate-stderr bash "$APPROVE" 7 "$SHA" --auto --clean-bill
  [ "$status" -eq 10 ]
}

@test "old flags unchanged: bare call and both flags still usage errors" {
  run --separate-stderr bash "$APPROVE" 7 "$SHA"
  [ "$status" -eq 2 ]
  run --separate-stderr bash "$APPROVE" 7 "$SHA" --clean-bill --findings-open
  [ "$status" -eq 2 ]
}

@test "pr-sync sets Review, stamps the PR ref, notes locality" {
  run --separate-stderr bash "$SYNC" 7 T20261211-134169
  [ "$status" -eq 0 ]
  [ "$output" = "synced T20261211-134169" ]
  grep -q 'status T20261211-134169 Review' "$STUB_LOG"
  grep -q 'setref T20261211-134169 https://x/pull/7' "$STUB_LOG"
  grep -q 'inrepo T20261211-134169' "$STUB_LOG"
}

@test "pr-sync skips every write on an empty task id" {
  run --separate-stderr bash "$SYNC" 7 ""
  [ "$status" -eq 0 ]
  [ "$output" = "skipped: no task id" ]
  [ ! -s "$STUB_LOG" ]
}

@test "pr-sync is best-effort: failing steps never fail the call" {
  STUB_RC=1 run --separate-stderr bash "$SYNC" 7 T1
  [ "$status" -eq 0 ]
  [ "$output" = "synced T1" ]
}

@test "pr-sync skips the ref when the PR url is unreadable" {
  printf '#!/usr/bin/env bash\nexit 1\n' > "$STUB_DIR/gh.sh"
  run --separate-stderr bash "$SYNC" 7 T1
  [ "$status" -eq 0 ]
  ! grep -q setref "$STUB_LOG"
}

@test "pr-sync usage error on a bad PR number" {
  run --separate-stderr bash "$SYNC" abc T1
  [ "$status" -eq 2 ]
}

@test "SKILL.md calls pr-sync.sh and approve-dispatch.sh --auto, no inline trigger block" {
  S="$REPO_ROOT/pr/verbs/address.md"
  grep -q 'address-pr/scripts/pr-sync.sh' "$S"
  grep -q 'approve-dispatch.sh <NUMBER> "$HEAD_SHA" --auto' "$S"
  ! grep -q 'TRIGGER=(' "$S"
  ! grep -q 'set-pr-ref.sh" "$TASK_ID"' "$S"
}

@test "pr-sync accepts a PR url" {
  run --separate-stderr bash "$SYNC" https://github.com/o/r/pull/7 T1
  [ "$status" -eq 0 ]
  grep -q 'gh pr view 7 ' "$STUB_LOG"
}

@test "SKILL.md trigger snippet counts CLEAN_BILL only when exactly 1" {
  grep -q 'CLEAN_BILL:-0}" = 1' "$REPO_ROOT/pr/verbs/address.md"
  ! grep -q 'CLEAN_BILL:+' "$REPO_ROOT/pr/verbs/address.md"
}
