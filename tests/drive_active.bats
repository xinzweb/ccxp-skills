#!/usr/bin/env bats
# /drive follows the session's active repo (T20261214-565295): drive/scripts/preflight.sh looks the id up in the active repo's
# origin/<default> snapshot and says where the work happens; the repo is never written. Hermetic: temp profile and session
# registry, real git repos, no network.

load test_helper

REPOS="$REPO_ROOT/_repos/repos.sh"
ACTIVE="$REPO_ROOT/_repos/active.sh"
PREFLIGHT="$REPO_ROOT/drive/scripts/preflight.sh"

mkrepo() {
  local d="$1"
  mkdir -p "$d/dev/TODO" "$d/dev/JOURNAL"
  git -C "$d" init -q .
  git_identity "$d"
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# %s: %s\n' "$2" "$3" >"$d/dev/TODO/$2-$4.md"
  printf -- '---\nstatus: Done\n---\n\n# T20260101-000009: Old\n' >"$d/dev/JOURNAL/2026-01-01-T20260101-000009-old.md"
  printf '# Queue\n\n- [%s](%s-%s.md): %s\n' "$2" "$2" "$4" "$3" >"$d/dev/TODO/queue.md"
  git -C "$d" add -A
  git -C "$d" commit -q -m init
  git -C "$d" branch -M main
  git clone -q --bare "$d" "$BATS_TEST_TMPDIR/$(basename "$d").git"
  git -C "$d" remote add origin "$BATS_TEST_TMPDIR/$(basename "$d").git"
  git -C "$d" fetch -q origin
  git -C "$d" remote set-head origin main >/dev/null 2>&1 || true
}

setup() {
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  export CCXP_SNAPSHOT_DIR="$BATS_TEST_TMPDIR/snaps"
  unset CCXP_REPO CCXP_PROFILE_DIR TODO_QUEUE_DIR CCXP_ACTIVE_REPO_FILE DRIVE_NO_ACTIVE
  soft_switch_allow_all
  mkrepo "$ROOT/here" T20260101-000001 "Task here" here
  mkrepo "$ROOT/there" T20260101-000002 "Task there" there
  bash "$REPOS" scan "$ROOT" >/dev/null
}

teardown() { [ -z "${SPID:-}" ] || kill "$SPID" 2>/dev/null || true; }

anchored_session() {
  unset CCXP_ACTIVE_SESSION_OFF
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/reg"
  unset CCXP_SESSION
  spawn_sleeper 300; SPID=$SPAWNED_PID
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid "$SPID" --cwd "$ROOT/here" --anchor pointer </dev/null
  export CCXP_SESSION=pointer
}

switched() { anchored_session; (cd "$ROOT/here" && bash "$REPOS" switch there >/dev/null); }

@test "an id that lives in the active repo is a go with the repo to work in, and the claim gate reads that task" {
  switched
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 0 ]
  [[ "$output" == "verdict=go phase0=skip repo=$ROOT/there detail="*"work in a fresh clone of it" ]]
}

# T20261230-204727: the snapshot holds only dev/; whether CI runs the task lint is asked of the repo itself.
@test "a task of the active repo is lint-frozen only when that repo's workflows run the task lint" {
  command -v python3 >/dev/null || skip "python3 unavailable"
  local t="$ROOT/there"
  sed -i.bak 's/^estimation: 1$/estimation: 1-2h/' "$t"/dev/TODO/T20260101-000002-*.md
  grep -q '1-2h' "$t"/dev/TODO/T20260101-000002-there.md
  git -C "$t" add dev/TODO/T20260101-000002-there.md; git -C "$t" commit -qm bad; git -C "$t" push -q origin main
  switched
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 0 ]
  mkdir -p "$t/.github/workflows"
  echo 'uses: acme/x/actions/lint-tasks@main' > "$t/.github/workflows/tests.yml"
  git -C "$t" add .github; git -C "$t" commit -qm ci; git -C "$t" push -q origin main
  run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 11 ]
  [[ "$output" == "verdict=frozen "* ]]
}

@test "a bare auto-pick says where the work happens too" {
  switched
  cd "$ROOT/here"
  run bash "$PREFLIGHT" -
  [ "$status" -eq 0 ]
  [[ "$output" == "verdict=go phase0=run repo=$ROOT/there detail="* ]]
}

@test "an id only in the cwd repo is judged as before, with no repo field" {
  switched
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000001
  [ "$status" -eq 0 ]
  [[ "$output" == "verdict=go phase0=skip detail="* ]]
  [[ "$output" != *"repo="* ]]
}

@test "an id closed in the active repo is closed (13)" {
  switched
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000009
  [ "$status" -eq 13 ]
  [[ "$output" == "verdict=closed "*"closed in the active repo $ROOT/there"* ]]
}

@test "--no-active and DRIVE_NO_ACTIVE keep the cwd repo (autopilot's own clone)" {
  switched
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000002 --no-active
  [ "$status" -eq 12 ]
  DRIVE_NO_ACTIVE=1 run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 12 ]
}

@test "no session record, no active repo: output is unchanged" {
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000001
  [ "$status" -eq 0 ]
  [[ "$output" != *"repo="* ]]
  run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 12 ]
}

@test "a dirty active clone is never written: no file, no branch, no index change" {
  switched
  printf 'wip\n' >"$ROOT/there/dev/TODO/scratch.txt"
  printf 'edit\n' >>"$ROOT/there/dev/TODO/T20260101-000002-there.md"
  before="$(git -C "$ROOT/there" status --porcelain; git -C "$ROOT/there" branch -a; git -C "$ROOT/there" stash list; cat "$ROOT/there/dev/TODO/T20260101-000002-there.md")"
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 0 ]
  run bash "$PREFLIGHT" T20260101-000009
  after="$(git -C "$ROOT/there" status --porcelain; git -C "$ROOT/there" branch -a; git -C "$ROOT/there" stash list; cat "$ROOT/there/dev/TODO/T20260101-000002-there.md")"
  [ "$before" = "$after" ]
  [ -f "$ROOT/there/dev/TODO/scratch.txt" ]
}

@test "another clone or worktree of the session's own repo counts as here (no repo field)" {
  switched
  git -C "$ROOT/there" worktree add -q "$BATS_TEST_TMPDIR/there-wt" -b wt >/dev/null
  cd "$BATS_TEST_TMPDIR/there-wt"
  run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 0 ]
  [[ "$output" != *"repo="* ]]
  # a second clone of the same origin
  git -C "$ROOT/there" remote set-url origin git@example.test:Acme/There.git
  git clone -q "$ROOT/there" "$BATS_TEST_TMPDIR/there-clone"
  git -C "$BATS_TEST_TMPDIR/there-clone" remote set-url origin https://example.test/acme/there
  cd "$BATS_TEST_TMPDIR/there-clone"
  run bash -c 'source "$1"; active-differs-from-cwd "$2"' _ "$ACTIVE" "$ROOT/there"
  [ "$status" -ne 0 ]
  cd "$ROOT/here"
  run bash -c 'source "$1"; active-differs-from-cwd "$2"' _ "$ACTIVE" "$ROOT/there"
  [ "$status" -eq 0 ]
}

@test "a claim by another session on a task in the active repo is held (10), not judged stale from here" {
  switched
  f="$ROOT/there/dev/TODO/T20260101-000002-there.md"
  sed -i.bak 's/^status: Open/status: In Progress\nclaimed_by: cc1-otherhost:0123456789abcdef/' "$f" && mv "$f.bak" "$BATS_TEST_TMPDIR/bak.md"
  git -C "$ROOT/there" add -A && git -C "$ROOT/there" commit -q -m claim && git -C "$ROOT/there" push -q origin main
  cd "$ROOT/here"
  run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 10 ]
  [[ "$output" == "verdict=held "*"in the active repo"* ]]
}

@test "DRIVE_STRICT_CLONE=1 keeps the old verdicts: never the fresh-clone route" {
  switched
  cd "$ROOT/here"
  DRIVE_STRICT_CLONE=1 run bash "$PREFLIGHT" T20260101-000002
  [ "$status" -eq 14 ]
}

@test "same-origin rule: same owner/name on the same host or through an ssh alias; other hosts and owners differ" {
  run bash -c 'source "$1"
    s() { active-same-origin "$1" "$2"; }
    s "github.com|acme/tool" "github.com|acme/tool" &&
    s "github.com|acme/tool" "github-work|acme/tool" &&
    s "github-a|acme/tool" "github-b|acme/tool" &&
    ! s "github.com|acme/tool" "gitlab.com|acme/tool" &&
    ! s "github.com|acme/tool" "github.com|acme/other" &&
    ! s "" "github.com|acme/tool" &&
    ! s "github.com|acme/tool" ""' _ "$ACTIVE"
  [ "$status" -eq 0 ]
  git -C "$ROOT/there" remote set-url origin git@github.com:Acme/Tool.git
  [ "$(bash -c 'source "$1"; active-origin-slug "$2"' _ "$ACTIVE" "$ROOT/there")" = "github.com|acme/tool" ]
  git -C "$ROOT/there" remote set-url origin https://user:tok@gitlab.example.com/acme/tool/
  [ "$(bash -c 'source "$1"; active-origin-slug "$2"' _ "$ACTIVE" "$ROOT/there")" = "gitlab.example.com|acme/tool" ]
  git -C "$ROOT/there" remote set-url origin /tmp/some/local/tool.git
  [ -z "$(bash -c 'source "$1"; active-origin-slug "$2"' _ "$ACTIVE" "$ROOT/there")" ]
}

@test "/drive's docs name the active-repo route, the fresh-clone default and the repo= field" {
  grep -q 'repo=<path>' "$REPO_ROOT/drive/SKILL.md"
  grep -q 'fresh clone' "$REPO_ROOT/drive/SKILL.md"
  grep -q -- '--no-active' "$REPO_ROOT/drive/SKILL.md"
  grep -q 'Phase 1.5' "$REPO_ROOT/drive/SKILL.md"
}
