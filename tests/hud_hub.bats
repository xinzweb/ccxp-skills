#!/usr/bin/env bats
# HUD hub cell data (T20261212-219007): hud/scripts/hud-hub.sh and the `hub` key of hud-data.sh --json.
# Hermetic: fixture repos with a faked origin ref in a temp dir, a temp profile for the registry and the cache;
# nothing touches a real hub, the network or the developer's profile.

load test_helper

HUBH="$REPO_ROOT/hud/scripts/hud-hub.sh"
DATA="$REPO_ROOT/hud/scripts/hud-data.sh"

mkrepo() {
  local d="$ROOT/$1"
  mkdir -p "$d/dev/TODO"
  git -C "$d" init -q -b main .
  git_identity "$d"
  git -C "$d" remote add origin "git@github.com:acme/$1.git"
}
task() { # <repo> <id> <title>
  printf -- '---\nstatus: Open\nestimation: 1\n---\n\n# %s: %s\n\nbody\n' "$2" "$3" >"$ROOT/$1/dev/TODO/$2-slug.md"
}
publish() {
  local d="$ROOT/$1"
  git -C "$d" add -A
  git -C "$d" commit -q -m x --allow-empty
  git -C "$d" update-ref refs/remotes/origin/main HEAD
  git -C "$d" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
}
cell() { bash -c "source '$HUBH'; hud-hub-json '${1:-$ROOT/alpha}'"; }

setup() {
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg" CCXP_PROFILE_DIR="$BATS_TEST_TMPDIR/cfg"
  export HUD_HUB_STATE_DIR="$BATS_TEST_TMPDIR/hud-hub" HUD_HUB_SYNC=1
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/no-active-repo" HUD_BEHIND_STATE_DIR="$BATS_TEST_TMPDIR/hud-behind"
  unset CCXP_HUB_REPO CCXP_REPO TODO_QUEUE_DIR HUD_HUB_TTL
  mkrepo hub; mkrepo alpha; mkrepo beta
  task alpha T20261201-000002 "alpha second"
  task alpha T20261203-000001 "alpha third"
  task beta T20261201-000001 "beta first"
  : >"$ROOT/hub/dev/TODO/.gitkeep"
  cat >"$ROOT/hub/dev/HUB.md" <<'MD'
## Members

- acme/alpha
- acme/beta

## Pins

- alpha:T20261203-000001 — release blocker
- beta:T20261201-000001
- beta:T20261299-999999
MD
  publish hub; publish alpha; publish beta
  bash "$REPO_ROOT/_repos/repos.sh" scan "$ROOT" >/dev/null
}

@test "no hub configured: null, no state written" {
  run cell "$ROOT/alpha"
  [ "$status" -eq 0 ]
  [ "$output" = null ]
  [ ! -d "$HUD_HUB_STATE_DIR" ] || [ -z "$(ls -A "$HUD_HUB_STATE_DIR")" ]
}

@test "a member naming the hub by git config gets open count, pin count and the top pin" {
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  run cell "$ROOT/alpha"
  [ "$status" -eq 0 ]
  [ "$(jq -c . <<<"$output")" = '{"hub":"hub","open":3,"pins":2,"top":{"repo":"alpha","id":"T20261203-000001","title":"alpha third"}}' ]
}

@test "the env var names the hub too, and wins over git config" {
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/nowhere
  CCXP_HUB_REPO=acme/hub run cell "$ROOT/alpha"
  [ "$(jq -r .open <<<"$output")" = 3 ]
}

@test "the hub repo itself (its origin branch carries dev/HUB.md) shows the cell" {
  run cell "$ROOT/hub"
  [ "$(jq -r '[.hub, .open, .pins] | @csv' <<<"$output")" = '"hub",3,2' ]
}

@test "no pin means top is null; a hub not in the registry gives null" {
  git -C "$ROOT/hub" show origin/main:dev/HUB.md | sed '/^- .*:T/d' >"$ROOT/hub/dev/HUB.md"
  git -C "$ROOT/hub" add -A; git -C "$ROOT/hub" commit -q -m nopins; git -C "$ROOT/hub" update-ref refs/remotes/origin/main HEAD
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  run cell "$ROOT/alpha"
  [ "$(jq -c '[.pins, .top]' <<<"$output")" = '[0,null]' ]
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/unregistered
  run cell "$ROOT/alpha"
  [ "$output" = null ]
}

@test "a malformed hub slug is ignored" {
  git -C "$ROOT/alpha" config ccxp.hubRepo 'not a slug'
  run cell "$ROOT/alpha"
  [ "$output" = null ]
}

@test "render path: a missing cache gives null at once and the refresh runs detached; the cache then answers" {
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  unset HUD_HUB_SYNC
  run cell "$ROOT/alpha"
  [ "$output" = null ]
  for _ in $(seq 1 50); do ls "$HUD_HUB_STATE_DIR"/hub-*.json >/dev/null 2>&1 && break; sleep 0.2; done
  run cell "$ROOT/alpha"
  [ "$(jq -r .open <<<"$output")" = 3 ]
}

@test "a fresh cache is served without running the refresh again (TTL), a failing refresh keeps the old cache" {
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  run cell "$ROOT/alpha"
  [ "$(jq -r .open <<<"$output")" = 3 ]
  task beta T20261205-000001 "beta new"; publish beta
  run cell "$ROOT/alpha"                      # within the TTL: unchanged
  [ "$(jq -r .open <<<"$output")" = 3 ]
  HUD_HUB_TTL=0 run cell "$ROOT/alpha"        # expired: refreshed
  [ "$(jq -r .open <<<"$output")" = 4 ]
  rm -rf "$ROOT/hub/.git"
  HUD_HUB_TTL=0 run cell "$ROOT/alpha"        # the refresh fails: the last good cache stays
  [ "$(jq -r .open <<<"$output")" = 4 ]
}

@test "a cache older than HUD_HUB_MAX_AGE is not shown (a refresh that keeps failing must not freeze the cell)" {
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  run cell "$ROOT/alpha"
  [ "$(jq -r .open <<<"$output")" = 3 ]
  touch -t 202001010000 "$HUD_HUB_STATE_DIR"/hub-*.json
  HUD_HUB_TTL=99999999999 run cell "$ROOT/alpha"
  [ "$output" = null ]
}

@test "a cache written for another hub is not shown" {
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  run cell "$ROOT/alpha"
  f=$(ls "$HUD_HUB_STATE_DIR"/hub-*.json)
  jq -c '.slug = "acme/other"' "$f" >"$f.x" && mv "$f.x" "$f"
  run cell "$ROOT/alpha"
  [ "$output" = null ]
}

@test "the helper never touches the repos: members and hub are byte-identical" {
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  before=$(cd "$ROOT" && find . -path '*/.git' -prune -o -type f -print0 | sort -z | xargs -0 cksum; git -C "$ROOT/hub" rev-parse HEAD; git -C "$ROOT/alpha" status --porcelain)
  cell "$ROOT/alpha" >/dev/null
  after=$(cd "$ROOT" && find . -path '*/.git' -prune -o -type f -print0 | sort -z | xargs -0 cksum; git -C "$ROOT/hub" rev-parse HEAD; git -C "$ROOT/alpha" status --porcelain)
  [ "$before" = "$after" ]
}

@test "hud-data.sh --json carries hub; without a hub it is null" {
  run bash -c "echo '{\"cwd\":\"$ROOT/alpha\"}' | bash '$DATA'"
  [ "$(jq -c .hub <<<"$output")" = null ]
  git -C "$ROOT/alpha" config ccxp.hubRepo acme/hub
  run bash -c "echo '{\"cwd\":\"$ROOT/alpha\"}' | bash '$DATA'"
  [ "$(jq -c '[.hub.open, .hub.pins, .hub.top.id]' <<<"$output")" = '[3,2,"T20261203-000001"]' ]
}
