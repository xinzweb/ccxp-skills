#!/usr/bin/env bats
# Tests for drive/scripts/close-move.sh (T20261124-444596). Temp repo only, offline.

load test_helper
bats_require_minimum_version 1.5.0
CM="$REPO_ROOT/drive/scripts/close-move.sh"
VCLOSE="$REPO_ROOT/drive/scripts/verify-close.sh"
ID="T20000101-000001"

setup() {
  isolate_claimant_state
  unset TASK_CLAIM_DIR TASK_CLAIM_SH EPIC_LINKS_DIR
  HUB="$BATS_TEST_TMPDIR/hub"
  make_fixture_repo "$HUB" >/dev/null
  cd "$HUB"
  mkdir -p dev/TODO dev/JOURNAL
  printf -- '---\nstatus: In Progress\nclaimed_by: someone:abc\n---\n\n# %s\n\nBody.\n' "$ID" > "dev/TODO/$ID-thing.md"
  git add -A && git commit -qm "task"
}

@test "close-move: usage errors exit 2" {
  run bash "$CM"; [ "$status" -eq 2 ]
  run bash "$CM" notanid; [ "$status" -eq 2 ]
  run bash "$CM" "$ID" --date 2026-1-1; [ "$status" -eq 2 ]
  run bash "$CM" "$ID" --bogus; [ "$status" -eq 2 ]
}

@test "close-move: releases to Done, moves, and stages the Done blob (not a bare rename)" {
  run --separate-stderr bash "$CM" "$ID" --date 2026-12-11
  [ "$status" -eq 0 ]
  [ "$output" = "dev/JOURNAL/2026-12-11-$ID-thing.md" ]
  [ ! -e "dev/TODO/$ID-thing.md" ]
  run git show ":$output"
  [[ "$output" == *"status: Done"* ]]
  [[ "$output" != *"claimed_by: someone"* ]]
  git diff --quiet   # nothing unstaged
}

@test "close-move: after the Closed section is added and staged, verify-close passes" {
  bash "$CM" "$ID" --date 2026-12-11 >/dev/null 2>&1
  f="dev/JOURNAL/2026-12-11-$ID-thing.md"
  printf '\n## Closed (2026-12-11)\n\nshipped.\n' >> "$f"
  git add "$f" && git commit -qm close
  run bash "$VCLOSE" "$ID" --base HEAD~1
  [ "$status" -eq 0 ]
}

@test "close-move: idempotent when already in JOURNAL" {
  bash "$CM" "$ID" --date 2026-12-11 >/dev/null 2>&1
  git commit -qm close
  run --separate-stderr bash "$CM" "$ID" --date 2030-01-01
  [ "$status" -eq 0 ]
  [ "$output" = "dev/JOURNAL/2026-12-11-$ID-thing.md" ]
}

@test "close-move: unknown task exits 3" {
  run bash "$CM" T20000101-999999
  [ "$status" -eq 3 ]
}

@test "close-move: a short id never claims a longer id's file" {
  run bash "$CM" T20000101
  [ "$status" -eq 3 ]
  [ -e "dev/TODO/$ID-thing.md" ]
}

@test "close-move: a failing release stops before the move" {
  printf '#!/usr/bin/env bash\nexit 1\n' > "$BATS_TEST_TMPDIR/stub.sh"
  TASK_CLAIM_SH="$BATS_TEST_TMPDIR/stub.sh" run bash "$CM" "$ID"
  [ "$status" -eq 4 ]
  [ -e "dev/TODO/$ID-thing.md" ]
}

@test "close-move: epic member links follow the move" {
  mkdir -p dev/EPICS
  printf '# E1\n\n- [%s](../TODO/%s-thing.md) — thing\n' "$ID" "$ID" > dev/EPICS/E1-x.md
  git add -A && git commit -qm epic
  run bash "$CM" "$ID" --date 2026-12-11
  [ "$status" -eq 0 ]
  grep -q "../JOURNAL/2026-12-11-$ID-thing.md" dev/EPICS/E1-x.md
  git diff --quiet
}
