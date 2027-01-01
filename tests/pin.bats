#!/usr/bin/env bats
# Tests for pin/scripts/pin.sh (T20261212-183657): `/pin` and `/task queue ... top --hub` edit dev/HUB.md
# in a fresh clone of the hub and open a PR. Hermetic: the "hub" is a local bare repo,
# the PR step is a stub, nothing leaves the temp dir.

load test_helper

SCRIPT="$REPO_ROOT/pin/scripts/pin.sh"

pin() { run bash "$SCRIPT" "$@"; }

# branch_file — HUB.md as pushed on the (single) pin/* branch of the fixture hub.
branch_file() {
  local b
  b="$(git -C "$ROOT/hub.git" for-each-ref --format='%(refname:short)' 'refs/heads/pin/*' | head -1)"
  [ -n "$b" ] || return 1
  git -C "$ROOT/hub.git" show "$b:dev/HUB.md"
}

pins_of() { branch_file | awk '/^## Pins/{p=1;next} /^#/{p=0} p && /^- /'; }

setup() {
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT" "$BATS_TEST_TMPDIR/tmp"
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  unset CCXP_HUB_REPO
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  export PIN_GIT=git LAND_GIT=git
  printf '#!/bin/sh\necho https://github.com/acme/hub/pull/1\n' >"$BATS_TEST_TMPDIR/gh-stub.sh"
  export LAND_GH="sh $BATS_TEST_TMPDIR/gh-stub.sh"
  # hub: bare origin seeded from a work clone
  git init -q --bare -b main "$ROOT/hub.git"
  git init -q -b main "$ROOT/seed"; git_identity "$ROOT/seed"
  mkdir -p "$ROOT/seed/dev"
  cat >"$ROOT/seed/dev/HUB.md" <<'MD'
# Hub

Prose stays.

## Members

- acme/hub
- acme/alpha
- acme/beta

## Pins

- alpha:T20261201-000001 — first
- beta:T20261202-000009

## Notes

tail text
MD
  git -C "$ROOT/seed" add -A; git -C "$ROOT/seed" commit -q -m seed
  git -C "$ROOT/seed" remote add origin "$ROOT/hub.git"; git -C "$ROOT/seed" push -q origin main
  # cwd repo: member alpha
  git init -q -b main "$ROOT/alpha"; git_identity "$ROOT/alpha"
  git -C "$ROOT/alpha" remote add origin git@github.com:acme/alpha.git
  echo x >"$ROOT/alpha/f"; git -C "$ROOT/alpha" add -A; git -C "$ROOT/alpha" commit -q -m init
  cd "$ROOT/alpha"
  H=(--hub-repo acme/hub --clone-url "$ROOT/hub.git")
}

@test "pin appends a bullet with a note, one file changed" {
  pin pin beta:T20261203-000004 --note "customer ask" "${H[@]}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"https://github.com/acme/hub/pull/1"* ]]
  run pins_of
  [ "${lines[2]}" = "- beta:T20261203-000004 — customer ask" ]
  [ "$(git -C "$ROOT/hub.git" diff --name-only main "$(git -C "$ROOT/hub.git" for-each-ref --format='%(refname:short)' 'refs/heads/pin/*')")" = "dev/HUB.md" ]
  run branch_file
  [[ "$output" == *"tail text"* && "$output" == *"Prose stays."* ]]
}

@test "before inserts above the target" {
  pin pin beta:T20261203-000004 --before alpha:T20261201-000001 "${H[@]}"
  [ "$status" -eq 0 ]
  run pins_of
  [ "${lines[0]}" = "- beta:T20261203-000004" ]
  [ "${lines[1]}" = "- alpha:T20261201-000001 — first" ]
}

@test "re-pin moves and keeps the old note" {
  pin pin alpha:T20261201-000001 --before beta:T20261202-000009 "${H[@]}"
  # already directly above the target: nothing to change
  [ "$status" -eq 3 ]
  pin pin beta:T20261202-000009 --before alpha:T20261201-000001 "${H[@]}"
  [ "$status" -eq 0 ]
  run pins_of
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "- beta:T20261202-000009" ]
  [ "${lines[1]}" = "- alpha:T20261201-000001 — first" ]
}

@test "unpin removes, absent unpin exits 3" {
  pin unpin alpha:T20261201-000001 "${H[@]}"
  [ "$status" -eq 0 ]
  run pins_of
  [ "${#lines[@]}" -eq 1 ]
  [ "${lines[0]}" = "- beta:T20261202-000009" ]
  pin unpin beta:T20261299-000001 "${H[@]}"
  [ "$status" -eq 3 ]
}

@test "top puts the ref first; a bare id takes the cwd repo name" {
  pin top T20261203-000004 "${H[@]}"
  [ "$status" -eq 0 ]
  run pins_of
  [ "${lines[0]}" = "- alpha:T20261203-000004" ]
  [ "${#lines[@]}" -eq 3 ]
}

@test "creates the Pins section when absent" {
  git -C "$ROOT/seed" rm -q -f dev/HUB.md
  mkdir -p "$ROOT/seed/dev"
  printf '# Hub\n\n## Members\n\n- acme/alpha\n' >"$ROOT/seed/dev/HUB.md"
  git -C "$ROOT/seed" add -A; git -C "$ROOT/seed" commit -q -m nopins; git -C "$ROOT/seed" push -q origin main
  pin pin alpha:T20261203-000004 "${H[@]}"
  [ "$status" -eq 0 ]
  run pins_of
  [ "${lines[0]}" = "- alpha:T20261203-000004" ]
}

@test "refuses a non-member and a malformed id" {
  pin pin gamma:T20261203-000004 "${H[@]}"
  [ "$status" -eq 4 ]
  pin pin alpha:nonsense "${H[@]}"
  [ "$status" -eq 2 ]
  [ -z "$(git -C "$ROOT/hub.git" for-each-ref 'refs/heads/pin/*')" ]
}

@test "leaves cwd and members untouched, temp clone removed" {
  before="$(git -C "$ROOT/alpha" status --porcelain; git -C "$ROOT/alpha" rev-parse HEAD; git -C "$ROOT/alpha" branch --list)"
  pin pin beta:T20261203-000004 "${H[@]}"
  [ "$status" -eq 0 ]
  after="$(git -C "$ROOT/alpha" status --porcelain; git -C "$ROOT/alpha" rev-parse HEAD; git -C "$ROOT/alpha" branch --list)"
  [ "$before" = "$after" ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "dry-run prints the pins and pushes nothing" {
  pin pin beta:T20261203-000004 --dry-run "${H[@]}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"- beta:T20261203-000004"* ]]
  [ -z "$(git -C "$ROOT/hub.git" for-each-ref 'refs/heads/pin/*')" ]
}

@test "hub resolution: flag, env, git config, own HUB.md, else exit 2" {
  # none: cwd repo carries no origin HUB.md and nothing is set
  pin pin beta:T20261203-000004 --clone-url "$ROOT/hub.git"
  [ "$status" -eq 2 ]
  [[ "$output" == *"hub"* ]]
  CCXP_HUB_REPO=acme/hub pin pin beta:T20261203-000004 --clone-url "$ROOT/hub.git" --dry-run
  [ "$status" -eq 0 ]
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  pin pin beta:T20261203-000004 --clone-url "$ROOT/hub.git" --dry-run
  [ "$status" -eq 0 ]
  git -C "$ROOT/alpha" config --unset ccxp.hubRepo
  mkdir -p "$ROOT/alpha/dev"; cp "$ROOT/seed/dev/HUB.md" "$ROOT/alpha/dev/HUB.md"
  git -C "$ROOT/alpha" add -A; git -C "$ROOT/alpha" commit -q -m hub
  git -C "$ROOT/alpha" update-ref refs/remotes/origin/main HEAD
  pin pin beta:T20261203-000004 --clone-url "$ROOT/hub.git" --dry-run
  [ "$status" -eq 0 ]
}

@test "usage errors exit 2" {
  pin
  [ "$status" -eq 2 ]
  pin frobnicate alpha:T20261203-000004 "${H[@]}"
  [ "$status" -eq 2 ]
}

@test "pins into an empty Pins section that is followed by another heading" {
  mkdir -p "$ROOT/seed/dev"
  printf '# Hub\n\n## Members\n\n- acme/alpha\n\n## Pins\n\n## Notes\n\ntext\n' >"$ROOT/seed/dev/HUB.md"
  git -C "$ROOT/seed" add -A; git -C "$ROOT/seed" commit -q -m empty; git -C "$ROOT/seed" push -q origin main
  pin pin alpha:T20261203-000004 "${H[@]}"
  [ "$status" -eq 0 ]
  run branch_file
  [ "$output" = "$(printf '# Hub\n\n## Members\n\n- acme/alpha\n\n## Pins\n\n- alpha:T20261203-000004\n\n## Notes\n\ntext')" ]
}

@test "warns when the pinned task is not open in the registered member" {
  mkdir -p "$ROOT/alpha/dev/TODO"
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20261201-000001: x\n' >"$ROOT/alpha/dev/TODO/T20261201-000001-x.md"
  git -C "$ROOT/alpha" add -A; git -C "$ROOT/alpha" commit -q -m t
  git -C "$ROOT/alpha" update-ref refs/remotes/origin/main HEAD
  git -C "$ROOT/alpha" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  bash "$REPO_ROOT/_repos/repos.sh" scan "$ROOT" >/dev/null
  pin pin alpha:T20261299-000009 "${H[@]}"
  [ "$status" -eq 0 ]
  [[ "$output" == *"pin: warning:"*"not an open task"* ]]
  pin pin alpha:T20261201-000001 --note again "${H[@]}"
  [ "$status" -eq 0 ]
  [[ "$output" != *"not an open task"* ]]
}

@test "re-pinning the only pin is a no-op, unpinning it leaves no double blank" {
  mkdir -p "$ROOT/seed/dev"
  printf '# Hub\n\n## Members\n\n- acme/alpha\n\n## Pins\n\n- alpha:T20261201-000001\n\n## Next\n\nx\n' >"$ROOT/seed/dev/HUB.md"
  git -C "$ROOT/seed" add -A; git -C "$ROOT/seed" commit -q -m one; git -C "$ROOT/seed" push -q origin main
  pin pin alpha:T20261201-000001 "${H[@]}"
  [ "$status" -eq 3 ]
  pin unpin alpha:T20261201-000001 "${H[@]}"
  [ "$status" -eq 0 ]
  run branch_file
  [ "$output" = "$(printf '# Hub\n\n## Members\n\n- acme/alpha\n\n## Pins\n\n## Next\n\nx')" ]
}

@test "a CRLF HUB.md keeps its line endings" {
  mkdir -p "$ROOT/seed/dev"
  printf '## Members\r\n\r\n- acme/alpha\r\n\r\n## Pins\r\n\r\n- alpha:T20261201-000001\r\n' >"$ROOT/seed/dev/HUB.md"
  git -C "$ROOT/seed" add -A; git -C "$ROOT/seed" commit -q -m crlf; git -C "$ROOT/seed" push -q origin main
  pin pin alpha:T20261203-000004 "${H[@]}"
  [ "$status" -eq 0 ]
  b="$(git -C "$ROOT/hub.git" for-each-ref --format='%(refname:short)' 'refs/heads/pin/*' | head -1)"
  [ "$(git -C "$ROOT/hub.git" diff --numstat main "$b" | cut -f1,2)" = "$(printf '1\t0')" ]
}

@test "a multi-line note, a self-referencing --before and an unpinned --before target are refused" {
  pin pin beta:T20261203-000004 --note $'x\n## Evil' "${H[@]}"
  [ "$status" -eq 2 ]
  pin pin beta:T20261203-000004 --before beta:T20261203-000004 "${H[@]}"
  [ "$status" -eq 2 ]
  pin pin beta:T20261203-000004 --before alpha:T20261299-000001 "${H[@]}"
  [ "$status" -eq 5 ]
  pin pin beta:T20261203-000004 --note
  [ "$status" -eq 2 ]
  pin pin beta:T20261203-000004 --bogus
  [ "$status" -eq 2 ]
}
