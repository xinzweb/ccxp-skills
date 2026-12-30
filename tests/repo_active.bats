#!/usr/bin/env bats
# Tests for the active-repo pointer (T20261209-117117): _repos/active.sh, the
# `repos.sh switch|active` verbs, and the read-only consumers that follow it
# (queue-op dry runs, todo-list, todo-next, HUD queue cell). Hermetic: temp
# profile dir, real git repos, no network.

load test_helper
bats_require_minimum_version 1.5.0

REPOS="$REPO_ROOT/_repos/repos.sh"
ACTIVE="$REPO_ROOT/_repos/active.sh"

mkrepo() {
  local d="$1"
  mkdir -p "$d/dev/TODO"
  git -C "$d" init -q .
  git_identity "$d"
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# %s: %s\n' "$2" "$3" >"$d/dev/TODO/$2-$4.md"
  printf '# Queue\n\n- [%s](%s-%s.md): %s\n' "$2" "$2" "$4" "$3" >"$d/dev/TODO/queue.md"
  git -C "$d" add -A
  git -C "$d" commit -q -m init
}

setup() {
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  unset CCXP_REPO CCXP_PROFILE_DIR TODO_QUEUE_DIR CCXP_ACTIVE_REPO_FILE
  soft_switch_allow_all
  PTR="$CLAUDE_CONFIG_DIR/state/ccxp-active-repo"
  mkrepo "$ROOT/here" T20260101-000001 "Task here" here
  mkrepo "$ROOT/there" T20260101-000002 "Task there" there
  bash "$REPOS" scan "$ROOT" >/dev/null
}

anchored_session() {
  unset CCXP_ACTIVE_SESSION_OFF
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/reg"
  unset CCXP_SESSION
  spawn_sleeper 300; SPID=$SPAWNED_PID
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid "$SPID" --cwd "$ROOT/here" --anchor pointer </dev/null
  REC="$CCXP_SESSIONS_DIR/s1.json"
  export CCXP_SESSION=pointer
}

teardown() { [ -z "${SPID:-}" ] || kill "$SPID" 2>/dev/null || true; }

# an origin/<default> ref for a fixture repo, so the readers have a snapshot source (no network: the bare copy is local)
with_origin() {
  local d="$1"
  git -C "$d" branch -M main
  git clone -q --bare "$d" "$BATS_TEST_TMPDIR/$(basename "$d").git"
  git -C "$d" remote add origin "$BATS_TEST_TMPDIR/$(basename "$d").git"
  git -C "$d" fetch -q origin
  git -C "$d" remote set-head origin main >/dev/null 2>&1 || true
}

@test "bare active reports none, then the pointer after a switch" {
  cd "$ROOT/here"
  run bash "$REPOS" active
  [[ "$output" == "Active repo: none (lookups use the current repo $ROOT/here)" ]]
  bash "$REPOS" switch there >/dev/null
  run bash "$REPOS" active
  [ "$output" = "Active repo: $ROOT/there" ]
}

@test "switch with no target and --clear both reset the pointer" {
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  [ -f "$PTR" ]
  run bash "$REPOS" switch
  [ "$status" -eq 0 ]
  [[ "$output" == "Active repo cleared"* ]]
  [ ! -e "$PTR" ]
  bash "$REPOS" switch there >/dev/null
  run bash "$REPOS" switch --clear
  [ "$status" -eq 0 ]
  [ ! -e "$PTR" ]
}

@test "switch never moves cwd, HEAD or branch of either repo" {
  cd "$ROOT/here"
  h1="$(git -C "$ROOT/here" rev-parse HEAD)"; h2="$(git -C "$ROOT/there" rev-parse HEAD)"
  b2="$(git -C "$ROOT/there" symbolic-ref --short HEAD)"
  bash "$REPOS" switch there >/dev/null
  [ "$(pwd -P)" = "$ROOT/here" ]
  [ "$(git -C "$ROOT/here" rev-parse HEAD)" = "$h1" ]
  [ "$(git -C "$ROOT/there" rev-parse HEAD)" = "$h2" ]
  [ "$(git -C "$ROOT/there" symbolic-ref --short HEAD)" = "$b2" ]
  [ -z "$(git -C "$ROOT/there" status --porcelain)" ]
}

@test "bare list ends with the active pointer" {
  cd "$ROOT/here"
  run bash "$REPOS" list
  [[ "$output" != *"Active repo:"* ]]
  bash "$REPOS" switch there >/dev/null
  run bash "$REPOS" list
  [ "$(printf '%s\n' "$output" | tail -n1)" = "Active repo: $ROOT/there" ]
}

@test "a stale pointer is ignored with a note, readers fall back to cwd" {
  cd "$ROOT/here"
  mkdir -p "$(dirname "$PTR")"; printf '%s\n' "$ROOT/gone" >"$PTR"
  run bash "$ACTIVE" get
  [ "$status" -eq 3 ]
  [ -z "$(bash "$ACTIVE" get 2>/dev/null || true)" ]
  run bash -c "source '$ACTIVE'; active-queue-dir"
  [ "$output" = "." ]
}

@test "set refuses a folder that is not a repo with dev/TODO" {
  mkdir -p "$ROOT/plain"
  run bash "$ACTIVE" set "$ROOT/plain"
  [ "$status" -eq 5 ]
  [ ! -e "$PTR" ]
}

@test "todo-list and todo-next read the pointed-at backlog" {
  anchored_session
  cd "$ROOT/here"
  run bash "$REPO_ROOT/task/scripts/todo-list.sh"
  [[ "$output" == *"T20260101-000001"* ]] && [[ "$output" != *"T20260101-000002"* ]]
  bash "$REPOS" switch there >/dev/null
  run bash "$REPO_ROOT/task/scripts/todo-list.sh"
  [[ "$output" == *"T20260101-000002"* ]] && [[ "$output" != *"T20260101-000001"* ]]
  run bash "$REPO_ROOT/task/scripts/todo-next.sh"
  [[ "$output" == *"T20260101-000002"* ]]
}

@test "an explicit TODO_QUEUE_DIR beats the pointer" {
  anchored_session
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  TODO_QUEUE_DIR="$ROOT/here" run bash "$REPO_ROOT/task/scripts/todo-list.sh"
  [[ "$output" == *"T20260101-000001"* ]]
}

@test "todo-next picking flags (drive/autopilot) follow the session's repo like the listing" {
  anchored_session
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  run bash "$REPO_ROOT/task/scripts/todo-next.sh" --skip-gated
  [[ "$output" == *"T20260101-000002"* ]] && [[ "$output" != *"T20260101-000001"* ]]
  ids="$(bash "$REPO_ROOT/task/scripts/todo-next.sh" --ids 2>/dev/null)"
  [[ "$ids" == T20260101-000002* ]]
}

@test "another session's pointer file does not move this session: no record, no switch" {
  cd "$ROOT/here"
  printf '%s\n' "$ROOT/there" > "$PTR"; mkdir -p "$(dirname "$PTR")"; printf '%s\n' "$ROOT/there" > "$PTR"
  run bash "$REPO_ROOT/task/scripts/todo-list.sh"
  [[ "$output" == *"T20260101-000001"* ]] && [[ "$output" != *"T20260101-000002"* ]]
  run bash "$REPO_ROOT/task/scripts/todo-next.sh" --skip-gated
  [[ "$output" == *"T20260101-000001"* ]] && [[ "$output" != *"T20260101-000002"* ]]
  out="$(printf '{"cwd":"%s","session_id":"s1","queue_source":"working-tree"}' "$ROOT/here" | bash "$REPO_ROOT/hud/scripts/hud-data.sh")"
  [ "$(printf '%s' "$out" | jq -r '.active_repo')" = "null" ]
}

@test "list and next read origin/<default> of the pointed-at repo: a dirty working tree is invisible" {
  anchored_session
  with_origin "$ROOT/there"
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  head_there="$(git -C "$ROOT/there" rev-parse HEAD)"
  # uncommitted edits in the pointed clone: a new task file, a queue line, a changed title
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000077: Dirty only\n' >"$ROOT/there/dev/TODO/T20260101-000077-dirty.md"
  printf -- '- [T20260101-000077](T20260101-000077-dirty.md): Dirty only\n' >>"$ROOT/there/dev/TODO/queue.md"
  run bash "$REPO_ROOT/task/scripts/todo-list.sh"
  [[ "$output" == *"T20260101-000002"* ]] && [[ "$output" != *"T20260101-000077"* ]]
  [[ "$output" == *"origin/main"* ]]
  run bash "$REPO_ROOT/task/scripts/todo-next.sh"
  [[ "$output" == *"T20260101-000002"* ]] && [[ "$output" != *"T20260101-000077"* ]]
  # read-only: HEAD and the dirty files stay as they were
  [ "$(git -C "$ROOT/there" rev-parse HEAD)" = "$head_there" ]
  [ -f "$ROOT/there/dev/TODO/T20260101-000077-dirty.md" ]
  # a new commit on origin/main shows up (the snapshot is keyed by commit)
  git -C "$ROOT/there" add -A && git -C "$ROOT/there" commit -q -m more && git -C "$ROOT/there" push -q origin main
  run bash "$REPO_ROOT/task/scripts/todo-list.sh"
  [[ "$output" == *"T20260101-000077"* ]]
}

@test "queue-op dry run reads the pointed-at repo; a real run with --repo uses its own worktree of that repo" {
  anchored_session
  with_origin "$ROOT/there"
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  run bash "$REPO_ROOT/task/scripts/stage.sh" --dry-run T20260101-000002
  [ "$status" -eq 3 ]
  # a task that exists on the pointed-at repo's origin/main but is not queued there
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000006: Unqueued\n' >"$ROOT/there/dev/TODO/T20260101-000006-unq.md"
  git -C "$ROOT/there" add -A && git -C "$ROOT/there" commit -q -m unq && git -C "$ROOT/there" push -q origin main
  run bash "$REPO_ROOT/task/scripts/stage.sh" --repo "$ROOT/there" T20260101-000006
  [ "$status" -eq 0 ]
  [[ "$output" == *"real run in the worktree"* ]]
  wt="$(printf '%s\n' "$ROOT"/there/.claude/worktrees/t20260101-000006-queue-stage-* | head -1)"
  [ -d "$wt" ]
  # a second run gets its own worktree off the current origin/main, never a stale resumed branch
  sleep 1
  git -C "$ROOT/there" checkout -q -b scratch-x && git -C "$ROOT/there" checkout -q main
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000008: Later\n' >"$ROOT/there/dev/TODO/T20260101-000008-later.md"
  git -C "$ROOT/there" add -A && git -C "$ROOT/there" commit -q -m later && git -C "$ROOT/there" push -q origin main
  run bash "$REPO_ROOT/task/scripts/stage.sh" --repo "$ROOT/there" T20260101-000006
  [ "$status" -eq 0 ]
  [ "$(ls -d "$ROOT"/there/.claude/worktrees/t20260101-000006-queue-stage-* | wc -l | tr -d ' ')" = 2 ]
  grep -q T20260101-000006 "$wt/dev/TODO/queue.md"
  # the pointed-at clone's own working tree and the cwd repo are untouched
  ! grep -q T20260101-000006 "$ROOT/there/dev/TODO/queue.md"
  [ -z "$(git -C "$ROOT/there" status --porcelain)" ]
  ! grep -q T20260101-000006 "$ROOT/here/dev/TODO/queue.md"
}

@test "queue-op without a session record acts on the cwd repo, whatever the pointer file says" {
  cd "$ROOT/here"
  mkdir -p "$(dirname "$PTR")"; printf '%s\n' "$ROOT/there" > "$PTR"
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000005: Fresh\n' >dev/TODO/T20260101-000005-fresh.md
  run bash "$REPO_ROOT/task/scripts/stage.sh" T20260101-000005
  [ "$status" -eq 0 ]
  grep -q T20260101-000005 "$ROOT/here/dev/TODO/queue.md"
  ! grep -q T20260101-000005 "$ROOT/there/dev/TODO/queue.md"
}

@test "queue-op with an explicit --repo writes there even with a pointer set" {
  anchored_session
  cd "$ROOT/here"
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000003: New\n' >dev/TODO/T20260101-000003-new.md
  run bash "$REPO_ROOT/task/scripts/stage.sh" T20260101-000003
  [ "$status" -eq 0 ]
  bash "$REPOS" switch there >/dev/null
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000004: Newer\n' >dev/TODO/T20260101-000004-newer.md
  run bash "$REPO_ROOT/task/scripts/stage.sh" --repo "$ROOT/here" T20260101-000004
  [ "$status" -eq 0 ]
}

@test "HUD queue cell follows the pointer and tags active_repo" {
  command -v jq >/dev/null || skip "jq"
  anchored_session
  cd "$ROOT/here"
  out="$(printf '{"cwd":"%s","session_id":"s1","queue_source":"working-tree"}' "$ROOT/here" | bash "$REPO_ROOT/hud/scripts/hud-data.sh")"
  [ "$(printf '%s' "$out" | jq -r '.queue.total')" = "1" ]
  [ "$(printf '%s' "$out" | jq -r '.queue.active_repo // "none"')" = "none" ]
  bash "$REPOS" switch there >/dev/null
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000009: Extra\n' >"$ROOT/there/dev/TODO/T20260101-000009-extra.md"
  printf -- '- [T20260101-000009](T20260101-000009-extra.md): Extra\n' >>"$ROOT/there/dev/TODO/queue.md"
  out="$(printf '{"cwd":"%s","session_id":"s1","queue_source":"working-tree"}' "$ROOT/here" | bash "$REPO_ROOT/hud/scripts/hud-data.sh")"
  [ "$(printf '%s' "$out" | jq -r '.queue.total')" = "2" ]
  [ "$(printf '%s' "$out" | jq -r '.queue.active_repo')" = "there" ]
}

@test "HUD identity cells follow the pointer (read-only) and fall back to cwd when it is cleared or stale" {
  command -v jq >/dev/null || skip "jq"
  anchored_session
  git -C "$ROOT/there" checkout -q -b other-branch
  git -C "$ROOT/here" checkout -q -b here-branch
  printf 'x\n' >>"$ROOT/there/dev/TODO/queue.md"   # one dirty tracked file in the pointed clone
  head_there="$(git -C "$ROOT/there" rev-parse HEAD)"
  cd "$ROOT/here"
  hud() { printf '{"cwd":"%s","session_id":"s1","queue_source":"working-tree"}' "$ROOT/here" | bash "$REPO_ROOT/hud/scripts/hud-data.sh"; }
  out="$(hud)"
  [ "$(printf '%s' "$out" | jq -r '.active_repo')" = "null" ]
  [ "$(printf '%s' "$out" | jq -r '.branch')" = "here-branch" ]
  [ "$(printf '%s' "$out" | jq -r '.repo')" = "here" ]
  [ "$(printf '%s' "$out" | jq -r '.dirty')" = "0" ]
  bash "$REPOS" switch there >/dev/null
  out="$(hud)"
  [ "$(printf '%s' "$out" | jq -r '.active_repo')" = "there" ]
  [ "$(printf '%s' "$out" | jq -r '.branch')" = "other-branch" ]
  [ "$(printf '%s' "$out" | jq -r '.repo')" = "there" ]
  [ "$(printf '%s' "$out" | jq -r '.repo_root')" = "$ROOT/there" ]
  [ "$(printf '%s' "$out" | jq -r '.dirty')" = "1" ]
  [ "$(printf '%s' "$out" | jq -r '.cwd')" = "$ROOT/here" ]
  # read-only: neither clone moved
  [ "$(git -C "$ROOT/there" rev-parse HEAD)" = "$head_there" ]
  [ "$(git -C "$ROOT/there" symbolic-ref --short HEAD)" = "other-branch" ]
  [ "$(git -C "$ROOT/here" symbolic-ref --short HEAD)" = "here-branch" ]
  bash "$REPOS" switch --clear >/dev/null
  [ "$(hud | jq -r '.active_repo')" = "null" ]
  bash "$REPOS" switch there >/dev/null
  mv "$ROOT/there" "$ROOT/gone"
  out="$(hud)"
  [ "$(printf '%s' "$out" | jq -r '.active_repo')" = "null" ]
  [ "$(printf '%s' "$out" | jq -r '.branch')" = "here-branch" ]
}

@test "dispatcher and skill docs name the pointer and never tell the user to cd" {
  grep -q 'active.sh resolve' "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
  grep -q 'Active repo' "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
  grep -q 'ccxp-active-repo' "$REPO_ROOT/repo/SKILL.md"
  ! grep -q 'print the `/cd` line' "$REPO_ROOT/repo/SKILL.md"
  ! grep -q 'prints the `/cd` line' "$REPO_ROOT/dev/guidelines.md"
  ! grep -q 'prints the `/cd` line' "$REPO_ROOT/repo-conventions/templates/guidelines.md"
}

# --- /repo switch writes active_repo into the session record only (T20261212-121402; design T20261212-346166 sections 1, 7) ---


@test "switch sets active_repo in the session record; anchor, label, slot and the rest stay byte-identical" {
  anchored_session
  cd "$ROOT/here"
  [ "$(jq -r '.active_repo' "$REC")" = "" ]
  before="$(jq -S 'del(.active_repo, .active_repo_path)' "$REC")"; folders="$(ls -A "$CCXP_SESSIONS_DIR")"
  bash "$REPOS" switch there >/dev/null
  [ "$(jq -r '.active_repo' "$REC")" = "there" ]
  [ "$(jq -r '.active_repo_path' "$REC")" = "$ROOT/there" ]
  [ "$(jq -S 'del(.active_repo, .active_repo_path)' "$REC")" = "$before" ]
  [ "$(jq -r '.anchor' "$REC")" = pointer ]; [ "$(jq -r '.label' "$REC")" = pointer ]
  [ "$(ls -A "$CCXP_SESSIONS_DIR")" = "$folders" ]
  [ "$(bash "$REPO_ROOT/_session/session.sh" whoami --field active_repo)" = there ]
  # the pointer file still works for the other readers
  [ "$(cat "$PTR")" = "$ROOT/there" ]
  kill "$SPID" 2>/dev/null || true
}

@test "switch --clear and switching to the cwd repo empty active_repo again" {
  anchored_session
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  [ "$(jq -r '.active_repo' "$REC")" = there ]
  bash "$REPOS" switch --clear >/dev/null
  [ "$(jq -r '.active_repo' "$REC")" = "" ]
  bash "$REPOS" switch there >/dev/null
  bash "$REPOS" switch here >/dev/null
  [ "$(jq -r '.active_repo' "$REC")" = "" ]
  kill "$SPID" 2>/dev/null || true
}

@test "switch without a resolvable session record still works and creates no record" {
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/reg-none"; unset CCXP_SESSION
  cd "$ROOT/here"
  run bash "$REPOS" switch there
  [ "$status" -eq 0 ]
  [ "$(cat "$PTR")" = "$ROOT/there" ]
  [ ! -e "$CCXP_SESSIONS_DIR" ]
}

@test "session.sh active-repo rejects a path-like name and changes nothing" {
  anchored_session
  run bash "$REPO_ROOT/_session/session.sh" active-repo "../x"
  [ "$status" -eq 2 ]
  [ "$(jq -r '.active_repo' "$REC")" = "" ]
  kill "$SPID" 2>/dev/null || true
}

@test "switch to a folder name the registry would reject (space) stores a sanitized name, never keeps the old repo" {
  anchored_session
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  mkrepo "$ROOT/my repo" T20260101-000003 "Task spaced" spaced
  bash "$REPOS" scan "$ROOT" >/dev/null
  bash -c "source '$ACTIVE'; active-set '$ROOT/my repo'"
  [ "$(jq -r '.active_repo' "$REC")" = "my-repo" ]
  kill "$SPID" 2>/dev/null || true
}

@test "a linked worktree of the session's own repo counts as here: no snapshot, no second worktree" {
  anchored_session
  with_origin "$ROOT/there"
  git -C "$ROOT/there" worktree add -q "$BATS_TEST_TMPDIR/there-wt" -b wt-branch
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  cd "$BATS_TEST_TMPDIR/there-wt"
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000011: Wt only\n' >dev/TODO/T20260101-000011-wt.md
  printf -- '- [T20260101-000011](T20260101-000011-wt.md): Wt only\n' >>dev/TODO/queue.md
  [ "$(bash -c 'source "$1/_repos/active.sh"; active-queue-dir' _ "$REPO_ROOT")" = "." ]
  run bash "$REPO_ROOT/task/scripts/todo-list.sh"
  [[ "$output" == *"T20260101-000011"* ]]
  [[ "$output" != *"backlog of the active repo"* ]]
  run bash "$REPO_ROOT/task/scripts/stage.sh" --dry-run T20260101-000011
  [[ "$output" != *"worktree"* ]]
}

@test "the autopilot's picks stay in its own dispatch clone, whatever the session's record names" {
  grep -q 'TODO_QUEUE_DIR="$root" bash "$(_ap_dir)/../../task/scripts/todo-next.sh"' "$REPO_ROOT/autopilot/scripts/autopilot-state.sh"
  grep -q 'TODO_QUEUE_DIR="$root" bash "$scripts/todo-next.sh"' "$REPO_ROOT/autopilot/scripts/autopilot-state.sh"
}

@test "the snapshot cache is a private directory, filled once per commit and reused" {
  with_origin "$ROOT/there"
  export CCXP_SNAPSHOT_DIR="$BATS_TEST_TMPDIR/snaps"
  run bash "$ACTIVE" snapshot "$ROOT/there"
  [ "$status" -eq 0 ]
  [ -f "$output/dev/TODO/queue.md" ]
  [ -f "$output/.ccxp-snapshot-of" ]
  [ "$(ls -ld "$CCXP_SNAPSHOT_DIR" | cut -c1-10)" = "drwx------" ]
  snap="$output"
  run bash "$ACTIVE" snapshot "$ROOT/there"
  [ "$output" = "$snap" ]
}

@test "the snapshot carries dev/EPICS when the repo has it (T20261229-187730)" {
  mkdir -p "$ROOT/there/dev/EPICS"; echo "- T20261229-000001" > "$ROOT/there/dev/EPICS/E1-x.md"
  git -C "$ROOT/there" add -A; git -C "$ROOT/there" -c user.email=t@t -c user.name=t commit -q -m epics
  with_origin "$ROOT/there"
  export CCXP_SNAPSHOT_DIR="$BATS_TEST_TMPDIR/snaps3"
  run bash "$ACTIVE" snapshot "$ROOT/there"
  [ "$status" -eq 0 ]
  [ -f "$output/dev/EPICS/E1-x.md" ]
}

@test "the snapshot prune touches only snapshots (their note file), nothing else a CCXP_SNAPSHOT_DIR override holds" {
  with_origin "$ROOT/there"
  export CCXP_SNAPSHOT_DIR="$BATS_TEST_TMPDIR/snaps2"
  mkdir -p "$CCXP_SNAPSHOT_DIR/keep-me" "$CCXP_SNAPSHOT_DIR/old-snap/dev/TODO"
  : > "$CCXP_SNAPSHOT_DIR/keep-me/file"; : > "$CCXP_SNAPSHOT_DIR/old-snap/.ccxp-snapshot-of"
  touch -t 202001010000 "$CCXP_SNAPSHOT_DIR/keep-me" "$CCXP_SNAPSHOT_DIR/keep-me/file" "$CCXP_SNAPSHOT_DIR/old-snap" "$CCXP_SNAPSHOT_DIR/old-snap/.ccxp-snapshot-of"
  run bash "$ACTIVE" snapshot "$ROOT/there"
  [ "$status" -eq 0 ]
  [ -f "$CCXP_SNAPSHOT_DIR/keep-me/file" ]
  [ ! -e "$CCXP_SNAPSHOT_DIR/old-snap" ]
}

@test "/drive's auto-pick follows the session's repo and --no-active pins it to the clone" {
  grep -q 'it follows the session.s active repo' "$REPO_ROOT/drive/SKILL.md"
  grep -q 'TODO_QUEUE_DIR=.' "$REPO_ROOT/drive/SKILL.md"
}

# T20261214-821921: CI stays with the session's clone, so its repository name must not follow the pointer.
@test "HUD CI cell names the session's clone after a switch, while the repo cells describe the pointed one" {
  command -v jq >/dev/null || skip "jq"
  anchored_session
  export HUD_CI_STATE_DIR="$BATS_TEST_TMPDIR/hud-ci" CCXP_HUD_CI_SYNC=1
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\ncase "$1 $2" in "repo view") echo main ;; "run list") echo %s ;; esac\n' \
    "'[{\"status\":\"completed\",\"conclusion\":\"success\",\"createdAt\":\"2026-10-26T03:00:00Z\"}]'" >"$BATS_TEST_TMPDIR/bin/gh"
  chmod +x "$BATS_TEST_TMPDIR/bin/gh"
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  out="$(printf '{"cwd":"%s","session_id":"s1","queue_source":"working-tree","ci":{"workflow":"w.yml"}}' "$ROOT/here" \
    | PATH="$BATS_TEST_TMPDIR/bin:$PATH" bash "$REPO_ROOT/hud/scripts/hud-data.sh")"
  [ "$(printf '%s' "$out" | jq -r '.repo')" = "there" ]
  [ "$(printf '%s' "$out" | jq -r '.ci.repo')" = "here" ]
}

# --- write verbs never write into the active repo from another repo's clone (T20261217-350760) ---------------------------------
# The incident: a job in an ephemeral clone of repo B (cwd) ran `/task stage` without --repo while repo A was the session's active
# repo; the stage step opened a worktree and a branch in A. `here` is the job's clone (B), `there` the active repo (A).

untouched_there() {
  [ ! -e "$ROOT/there/.claude/worktrees" ]
  [ "$(git -C "$ROOT/there" worktree list | wc -l | tr -d ' ')" = 1 ]
  [ "$(git -C "$ROOT/there" branch --list | wc -l | tr -d ' ')" = 1 ]
  [ -z "$(git -C "$ROOT/there" status --porcelain)" ]
}

guard_setup() {
  anchored_session
  with_origin "$ROOT/here"; with_origin "$ROOT/there"
  cd "$ROOT/here"
  bash "$REPOS" switch there >/dev/null
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000020: Fresh\n' >"$ROOT/here/dev/TODO/T20260101-000020-fresh.md"
}

@test "incident: stage without --repo in a clone of B, A active: refused, nothing created in A or B" {
  guard_setup
  run --separate-stderr bash "$REPO_ROOT/task/scripts/stage.sh" T20260101-000020
  [ "$status" -eq 7 ]
  [[ "$stderr" == *"refusing to write"* ]]
  [[ "$stderr" == *"$ROOT/there"* ]] && [[ "$stderr" == *"$ROOT/here"* ]]
  [[ "$stderr" == *"--repo"* ]]
  untouched_there
  ! grep -q T20260101-000020 "$ROOT/here/dev/TODO/queue.md"
  [ ! -e "$ROOT/here/.claude/worktrees" ]
}

@test "incident: top and bottom without --repo are refused the same way" {
  guard_setup
  for v in top bottom; do
    run bash "$REPO_ROOT/task/scripts/$v.sh" T20260101-000001
    [ "$status" -eq 7 ]
  done
  untouched_there
}

@test "work-root without --repo is refused (rc 7) from another repo's clone, with both repos named" {
  guard_setup
  run --separate-stderr bash "$ACTIVE" work-root T20260101-000020 new
  [ "$status" -eq 7 ]
  [ -z "$output" ]
  [[ "$stderr" == *"$ROOT/there"* ]] && [[ "$stderr" == *"$ROOT/here"* ]]
  untouched_there
}

@test "work-root --repo: the named repo decides; the cwd repo prints '.', another repo gets a worktree there only" {
  guard_setup
  run bash "$ACTIVE" work-root T20260101-000020 new --repo "$ROOT/here"
  [ "$status" -eq 0 ]; [ "$output" = "." ]
  untouched_there
  run --separate-stderr bash "$ACTIVE" work-root T20260101-000020 new --repo there
  [ "$status" -eq 0 ]
  [ "$output" = "$ROOT/there/.claude/worktrees/t20260101-000020-new" ]
  [ -d "$output" ]
  [ ! -e "$ROOT/here/.claude/worktrees" ]
  # a worktree the caller already holds is used as it is, never a second one
  run --separate-stderr bash "$ACTIVE" work-root T20260101-000020 again --repo "$ROOT/there/.claude/worktrees/t20260101-000020-new"
  [ "$output" = "$ROOT/there/.claude/worktrees/t20260101-000020-new" ]
  [ "$(git -C "$ROOT/there" worktree list | wc -l | tr -d ' ')" = 2 ]
  run bash "$ACTIVE" work-root T20260101-000020 new --repo nosuchrepo-zz
  [ "$status" -ne 0 ]
}

@test "outside any git repo the active repo still applies (a worktree of it)" {
  guard_setup
  mkdir -p "$BATS_TEST_TMPDIR/nogit" && cd "$BATS_TEST_TMPDIR/nogit"
  run --separate-stderr bash "$ACTIVE" work-root T20260101-000020 new
  [ "$status" -eq 0 ]
  [ "$output" = "$ROOT/there/.claude/worktrees/t20260101-000020-new" ]
}

@test "stage --repo of the cwd repo writes it directly; --repo of the active repo goes through a worktree" {
  guard_setup
  run bash "$REPO_ROOT/task/scripts/stage.sh" --repo "$ROOT/here" T20260101-000020
  [ "$status" -eq 0 ]
  grep -q T20260101-000020 "$ROOT/here/dev/TODO/queue.md"
  untouched_there
}

@test "DRIVE_NO_ACTIVE=1 and CCXP_NO_ACTIVE=1 make every resolver answer the cwd repo, whatever the record says" {
  guard_setup
  [ "$(bash "$ACTIVE" resolve)" = "$ROOT/there" ]
  for v in DRIVE_NO_ACTIVE CCXP_NO_ACTIVE; do
    [ "$(env "$v=1" bash "$ACTIVE" resolve)" = "$ROOT/here" ]
    [ "$(env "$v=1" bash "$ACTIVE" work-root T20260101-000020 new)" = "." ]
    [ "$(env "$v=1" bash -c 'source "$1"; active-queue-dir' _ "$ACTIVE")" = "." ]
    run env "$v=1" bash "$REPO_ROOT/task/scripts/stage.sh" T20260101-000020
    [ "$status" -eq 0 ]
    git -C "$ROOT/here" checkout -q -- dev/TODO/queue.md
  done
  # anything but 1 leaves the pointer on
  [ "$(env CCXP_NO_ACTIVE=0 bash "$ACTIVE" resolve)" = "$ROOT/there" ]
  untouched_there
}

@test "work-root --repo also runs under the system bash (3.2): the re-source of repos.sh must not re-enter the run-directly guard" {
  guard_setup
  [ -x /bin/bash ] || skip "no /bin/bash"
  run --separate-stderr /bin/bash "$ACTIVE" work-root T20260101-000020 sys --repo "$ROOT/here"
  [ "$status" -eq 0 ]; [ "$output" = "." ]
  run --separate-stderr /bin/bash "$ACTIVE" work-root T20260101-000020 sys --repo there
  [ "$status" -eq 0 ]
  [ "$output" = "$ROOT/there/.claude/worktrees/t20260101-000020-sys" ]
}

@test "work-root: an empty --repo value is an error, never the session's repo" {
  guard_setup
  run bash "$ACTIVE" work-root T20260101-000020 x --repo ""
  [ "$status" -eq 2 ]
  run bash "$ACTIVE" work-root T20260101-000020 x --repo=
  [ "$status" -eq 2 ]
  untouched_there
}

@test "stage --repo of another repo with an unknown id leaves no worktree or branch behind" {
  guard_setup
  run bash "$REPO_ROOT/task/scripts/stage.sh" --repo "$ROOT/there" T20269999-000001
  [ "$status" -eq 1 ]
  untouched_there
}

@test "--repo naming another clone of the SAME origin means that clone: a worktree there, never '.' (the cwd clone)" {
  guard_setup
  git clone -q "$ROOT/here" "$ROOT/here2"
  git_identity "$ROOT/here2"
  # both clones carry one github-style origin slug: the implicit rule counts them as one repo, --repo must not
  run --separate-stderr bash -c 'source "$1"; active-origin-slug() { printf "github.com|o/r"; }
    cd "$2"; [ "$(active-differs-from-cwd "$3"; echo $?)" = 1 ] || exit 90
    active-work-root T20260101-000020 same --repo "$3"' _ "$ACTIVE" "$ROOT/here" "$ROOT/here2"
  [ "$status" -eq 0 ]
  [ "$output" = "$ROOT/here2/.claude/worktrees/t20260101-000020-same" ]
  [ ! -e "$ROOT/here/.claude/worktrees" ]
  untouched_there
}

@test "stage --repo of another repo with a task that exists only locally releases the worktree it opened" {
  guard_setup
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# T20260101-000030: Local only\n' >"$ROOT/there/dev/TODO/T20260101-000030-local.md"
  git -C "$ROOT/there" add -A && git -C "$ROOT/there" commit -q -m "local only, not pushed"
  run --separate-stderr bash "$REPO_ROOT/task/scripts/stage.sh" --repo "$ROOT/there" T20260101-000030
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"not on origin's default branch"* ]]
  [ ! -e "$ROOT/there/.claude/worktrees"/* ] 2>/dev/null || [ -z "$(ls -A "$ROOT/there/.claude/worktrees" 2>/dev/null)" ]
  [ "$(git -C "$ROOT/there" worktree list | wc -l | tr -d ' ')" = 1 ]
  [ -z "$(git -C "$ROOT/there" status --porcelain)" ]
}
