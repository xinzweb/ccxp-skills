#!/usr/bin/env bats
# Tests for task/scripts/todo-hub.sh (T20261210-756563): the read-only cross-repo
# aggregate behind `/task list --hub`. Hermetic: real git repos with a faked origin ref,
# a temp profile dir for the registry, no network.

load test_helper

SCRIPT="$REPO_ROOT/task/scripts/todo-hub.sh"
REPOS="$REPO_ROOT/_repos/repos.sh"

# mkrepo <name> — repo acme/<name> with an origin URL and an origin/main ref at HEAD.
mkrepo() {
  local d="$ROOT/$1"
  mkdir -p "$d/dev/TODO"
  git -C "$d" init -q -b main .
  git_identity "$d"
  git -C "$d" remote add origin "git@github.com:acme/$1.git"
}

# task <name> <id> <title> [status] [extra frontmatter lines...]
task() {
  local d="$ROOT/$1" id="$2" title="$3" status="${4:-Open}"
  shift 4 2>/dev/null || shift $#
  {
    printf -- '---\nstatus: %s\nestimation: 1\n' "$status"
    local l; for l in "$@"; do printf '%s\n' "$l"; done
    printf -- '---\n\n# %s: %s\n\nbody\n' "$id" "$title"
  } >"$d/dev/TODO/$id-slug.md"
}

# publish <name> — commit everything and point origin/main (+ origin/HEAD) at it.
publish() {
  local d="$ROOT/$1"
  git -C "$d" add -A
  git -C "$d" commit -q -m "tasks" --allow-empty
  git -C "$d" update-ref refs/remotes/origin/main HEAD
  git -C "$d" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
}

# json <args> — the script with stderr (warnings) dropped, so stdout stays pure JSON.
json() { bash "$SCRIPT" "$@" 2>/dev/null; }

write_hub() { # members and pins passed as heredoc on stdin
  cat >"$ROOT/hub/dev/HUB.md"
  git -C "$ROOT/hub" add -A
  git -C "$ROOT/hub" commit -q -m hub --allow-empty
  git -C "$ROOT/hub" update-ref refs/remotes/origin/main HEAD
}

setup() {
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  unset CCXP_REPO CCXP_PROFILE_DIR TODO_QUEUE_DIR CCXP_ACTIVE_REPO_FILE
  soft_switch_allow_all
  mkrepo hub; mkrepo alpha; mkrepo beta
  task alpha T20261201-000002 "alpha second" Open
  task alpha T20261203-000001 "alpha third" Open
  task beta T20261201-000001 "beta first" Open
  task beta T20261202-000009 "beta middle" Open
  : >"$ROOT/hub/dev/TODO/.gitkeep"
  publish hub; publish alpha; publish beta
  write_hub <<'MD'
# Hub

Prose is ignored.

## Members

- acme/hub
- acme/alpha
- acme/beta (path: ~/nowhere/beta)

## Pins

MD
  bash "$REPOS" scan "$ROOT" >/dev/null
  cd "$ROOT/hub"
}

@test "parses members, path hint, pins and notes" {
  write_hub <<'MD'
## Members

- acme/alpha
- Acme/Beta (path: ~/code/beta)
- not a member line

```text
- acme/fenced
```

## Notes

- acme/ignored

## Pins

- alpha:T20261203-000001 — urgent for the release
- acme/beta:T20261201-000001
- garbage pin
MD
  run bash -c "source '$SCRIPT'; hub-parse '$ROOT/hub/dev/HUB.md'"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'M\tacme/alpha\t'* ]]
  [[ "$output" == *$'M\tAcme/Beta\t~/code/beta'* ]]
  [[ "$output" == *$'P\talpha\tT20261203-000001\turgent for the release'* ]]
  [[ "$output" == *$'P\tacme/beta\tT20261201-000001\t'* ]]
  [[ "$output" != *fenced* ]]
  [[ "$output" != *acme/ignored* ]]
  [[ "$output" == *"unrecognised member line"* ]]
  [[ "$output" == *"unrecognised pin line"* ]]
}

@test "ranks pins first then ascending id" {
  write_hub <<'MD'
## Members

- acme/alpha
- acme/beta

## Pins

- alpha:T20261203-000001
- beta:T20261202-000009 — pinned note
MD
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  mapfile -t ids < <(grep -oE 'T2026[0-9]{4}-[0-9]{6}' <<<"$output")
  [ "${ids[0]}" = T20261203-000001 ]
  [ "${ids[1]}" = T20261202-000009 ]
  [ "${ids[2]}" = T20261201-000001 ]
  [ "${ids[3]}" = T20261201-000002 ]
  [[ "$output" == *"[pinned note]"* ]]
}

@test "prints the repo name on every line" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  local n=0 line
  while IFS= read -r line; do
    case "$line" in
      "| "[0-9]*)
        n=$((n + 1))
        [[ "$line" == *"| alpha |"* || "$line" == *"| beta |"* ]]
        ;;
    esac
  done <<<"$output"
  [ "$n" -eq 4 ]
}

@test "unpinned tasks rank by ascending id across repos" {
  run json --json
  [ "$status" -eq 0 ]
  run jq -r '[.tasks[].id] | join(" ")' <<<"$output"
  [ "$output" = "T20261201-000001 T20261201-000002 T20261202-000009 T20261203-000001" ]
}

@test "shows gated and claimed state, skips Done and Parked" {
  task alpha T20261204-000001 "legacy status is no longer read" "Blocked by T20261203-000001"
  task alpha T20261204-000002 "waits via depends_on" Open "depends_on: [T20261203-000001]"
  task alpha T20261204-000003 "depends on a closed one" Open "depends_on: [T20261101-000001]"
  task alpha T20261204-000004 "someone has it" "In Progress" "claimed_by: cc1-abc:123"
  task alpha T20261204-000005 "finished" Done
  task alpha T20261204-000006 "parked" Parked
  publish alpha
  run json --json
  [ "$status" -eq 0 ]
  state() { jq -r --arg id "$1" '.tasks[] | select(.id == $id) | .state | join(",")' <<<"$output"; }
  [ "$(state T20261204-000001)" = ready ]
  [ "$(state T20261204-000002)" = gated ]
  [ "$(state T20261204-000003)" = ready ]
  [ "$(state T20261204-000004)" = "claimed:cc1-abc:123" ]
  [ "$(state T20261204-000005)" = "" ]
  [ "$(state T20261204-000006)" = "" ]
  run bash "$SCRIPT"
  [[ "$output" == *"gated"* ]]
  [[ "$output" == *"claimed:cc1-abc:123"* ]]
}

@test "reads origin not the working tree" {
  # a local-only commit, a dirty tracked file and a new untracked task must not show up
  task alpha T20261205-000001 "only in the working tree"
  git -C "$ROOT/alpha" add -A
  git -C "$ROOT/alpha" commit -q -m local-only
  task alpha T20261205-000002 "untracked only"
  git -C "$ROOT/alpha" checkout -q -b scratch
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" != *T20261205-000001* ]]
  [[ "$output" != *T20261205-000002* ]]
  [[ "$output" == *"alpha second"* ]]
}

@test "warns and skips a member without a local clone" {
  write_hub <<'MD'
## Members

- acme/alpha
- acme/ghost

## Pins

- ghost:T20261201-000001
MD
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"warning: member acme/ghost: not in the repo registry"* ]]
  [[ "$output" == *"member acme/ghost was skipped"* ]]
  [[ "$output" == *"alpha second"* ]]
  [[ "$output" == *"members read: 1 of 2"* ]]
}

@test "warns when the registered folder is gone or origin has no ref" {
  git -C "$ROOT/alpha" update-ref -d refs/remotes/origin/main
  git -C "$ROOT/alpha" symbolic-ref --delete refs/remotes/origin/HEAD
  mv "$ROOT/beta" "$ROOT/moved-away"
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"member acme/alpha:"*"no origin/main or origin/master ref"* ]]
  [[ "$output" == *"member acme/beta: registered, but its folder is gone"* ]]
  [[ "$output" == *"members read: 1 of 3"* ]]
}

@test "stale, non-member and duplicate pins warn and are skipped" {
  write_hub <<'MD'
## Members

- acme/alpha

## Pins

- alpha:T20260101-999999
- other:T20261201-000002
- alpha:T20261201-000002
- alpha:T20261201-000002
MD
  run json --json
  [ "$status" -eq 0 ]
  run jq -r '.warnings | join("\n")' <<<"$output"
  [[ "$output" == *"pin 1 alpha:T20260101-999999: not an open task in acme/alpha"* ]]
  [[ "$output" == *"pin 2 other:T20261201-000002: other is not a member"* ]]
  [[ "$output" == *"pin 4 alpha:T20261201-000002: duplicate"* ]]
  run json --json
  run jq -r '.tasks[0] | "\(.id) \(.pinned) \(.pin)"' <<<"$output"
  [ "$output" = "T20261201-000002 true 3" ]
}

@test "json output carries the documented fields" {
  write_hub <<'MD'
## Members

- acme/alpha
- acme/missing

## Pins

- alpha:T20261203-000001 — note one
MD
  run json --json
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '
    (.hub | type == "string")
    and (.members | length == 2)
    and (.members[0].state == "ok") and (.members[1].state == "skipped")
    and (.warnings | length >= 1)
    and (.tasks[0] | .rank == 1 and .repo == "alpha" and .slug == "acme/alpha"
         and .id == "T20261203-000001" and .title == "alpha third" and .status == "Open"
         and .pinned == true and .pin == 1 and .note == "note one" and .state == ["pin"])
    and (.tasks[1].pinned == false) and (.tasks[1].pin == null)' >/dev/null
}

@test "a path hint picks between two clones of the same repo" {
  mkrepo alpha2
  git -C "$ROOT/alpha2" remote set-url origin git@github.com:acme/alpha.git
  task alpha2 T20261206-000001 "second clone task"
  publish alpha2
  bash "$REPOS" scan "$ROOT" >/dev/null
  write_hub <<MD
## Members

- acme/alpha (path: $ROOT/alpha2)
MD
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"second clone task"* ]]
  [[ "$output" != *"alpha second"* ]]
}

@test "--limit truncates the text table only" {
  run bash "$SCRIPT" --limit 2
  [ "$status" -eq 0 ]
  [[ "$output" == *"... 2 more"* ]]
  run json --limit 2 --json
  run jq '.tasks | length' <<<"$output"
  [ "$output" = 4 ]
}

@test "hub lookup: --hub, TODO_QUEUE_DIR and the active pointer" {
  cd "$ROOT/alpha"
  run bash "$SCRIPT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"no dev/HUB.md"* ]]
  run bash "$SCRIPT" --hub "$ROOT/hub"
  [ "$status" -eq 0 ]
  [[ "$output" == *"beta first"* ]]
  TODO_QUEUE_DIR="$ROOT/hub" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  # the session's own record names the hub (another session's pointer file would not)
  unset CCXP_ACTIVE_SESSION_OFF
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/reg-hub" CCXP_SESSION=hubsess
  spawn_sleeper 300; SPID=$SPAWNED_PID
  bash "$REPO_ROOT/_session/session.sh" register --session hs --pid "$SPID" --cwd "$ROOT/alpha" --anchor hubsess </dev/null
  bash "$REPOS" switch hub >/dev/null
  run bash "$SCRIPT"
  kill "$SPID" 2>/dev/null || true
  [ "$status" -eq 0 ]
  [[ "$output" == *"hub: $ROOT/hub"* ]]
}

@test "usage errors exit 2" {
  run bash "$SCRIPT" --bogus
  [ "$status" -eq 2 ]
  run bash "$SCRIPT" --limit x
  [ "$status" -eq 2 ]
  run bash "$SCRIPT" --hub
  [ "$status" -eq 2 ]
}

@test "a member listed twice warns once and is read once" {
  write_hub <<'MD'
## Members

- acme/alpha
- ACME/alpha
MD
  run json --json
  [ "$status" -eq 0 ]
  run jq -r '[.tasks[].id] | length' <<<"$output"
  [ "$output" = 2 ]
  run bash "$SCRIPT"
  [[ "$output" == *"member ACME/alpha: listed twice"* ]]
}

@test "a fence closes only on its own marker and indented fences count" {
  write_hub <<'MD'
## Members

- acme/alpha

  ```text
  - acme/inside-indented
  ~~~
  - acme/still-inside
  ```

- acme/beta
MD
  run bash -c "source '$SCRIPT'; hub-parse '$ROOT/hub/dev/HUB.md'"
  [[ "$output" == *$'M\tacme/alpha'* ]]
  [[ "$output" == *$'M\tacme/beta'* ]]
  [[ "$output" != *inside* ]]
}

@test "claimed_by null is unclaimed, a 'T<id> - ' title prefix is stripped, long status is cut in text" {
  task alpha T20261207-000001 "prefixed" Open "claimed_by: null"
  sed -i.bak 's/^# T20261207-000001: prefixed/# T20261207-000001 - prefixed title/' "$ROOT/alpha/dev/TODO/T20261207-000001-slug.md"
  rm -f "$ROOT/alpha/dev/TODO/"*.bak
  task alpha T20261207-000002 "long" "In Progress — this status text is far longer than forty characters in total"
  publish alpha
  run json --json
  run jq -r '.tasks[] | select(.id == "T20261207-000001") | "\(.title)|\(.state | join(","))"' <<<"$output"
  [ "$output" = "prefixed title|ready" ]
  run bash "$SCRIPT"
  [[ "$output" == *"this status text is far"*"…"* ]]
  [[ "$output" != *"characters in total"* ]]
}

@test "reads HUB.md from origin when the hub working tree is behind" {
  git -C "$ROOT/hub" reset -q --hard HEAD~1
  [ ! -f "$ROOT/hub/dev/HUB.md" ]
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"beta first"* ]]
  run bash "$SCRIPT" --worktree
  [ "$status" -eq 2 ]
  [[ "$output" == *"no dev/HUB.md"* ]]
}

@test "--worktree reads the local file, not origin" {
  printf '## Members\n\n- acme/alpha\n' >"$ROOT/hub/dev/HUB.md"
  run bash "$SCRIPT" --worktree
  [ "$status" -eq 0 ]
  [[ "$output" == *"alpha second"* ]]
  [[ "$output" != *"beta first"* ]]
  run bash "$SCRIPT"
  [[ "$output" == *"beta first"* ]]
}

@test "falls back to the working tree with a note when the hub has no origin ref" {
  git -C "$ROOT/hub" update-ref -d refs/remotes/origin/main
  git -C "$ROOT/hub" symbolic-ref -d refs/remotes/origin/HEAD
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"reading dev/HUB.md from the working tree"* ]]
  [[ "$output" == *"beta first"* ]]
}

@test "a hub that is not a git repo reads the working tree" {
  mkdir -p "$ROOT/plain/dev"
  cp "$ROOT/hub/dev/HUB.md" "$ROOT/plain/dev/HUB.md"
  run bash "$SCRIPT" --hub "$ROOT/plain"
  [ "$status" -eq 0 ]
  [[ "$output" == *"not a git repo"* ]]
}
