#!/usr/bin/env bats
# autopilot/scripts/ap-data.sh and the data directory it names (T20261214-220182; d100000034): where the autopilot's state,
# config and history live, keyed by the repo and never by a clone. Hermetic: temp profile, temp git repos.

load test_helper
APD="$REPO_ROOT/autopilot/scripts/ap-data.sh"
AP="$REPO_ROOT/autopilot/scripts/autopilot-state.sh"

mkrepo() { # <dir> <owner/name|-> : git repo with dev/TODO and an optional origin
  mkdir -p "$1/dev/TODO"; git -C "$1" init -q .; git_identity "$1"
  : > "$1/dev/TODO/queue.md"; git -C "$1" add -A; git -C "$1" commit -q -m init
  if [ "$2" != - ]; then git -C "$1" remote add origin "git@github.com:$2.git"; fi
}

setup() {
  umask 022
  WS="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"; mkdir -p "$WS"
  export HOME="$BATS_TEST_TMPDIR/home"; mkdir -p "$HOME"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"; mkdir -p "$CLAUDE_CONFIG_DIR"
  unset CCXP_PROFILE_DIR CCXP_SESSIONS_DIR CCXP_SESSION AUTOPILOT_STATE_FILE AUTOPILOT_CONFIG_FILE AUTOPILOT_HISTORY_FILE AUTOPILOT_DATA_DIR AUTOPILOT_TARGET_ROOT AUTOPILOT_REPO_ROOT
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/pointer"
  export AUTOPILOT_NOW="2026-12-14T10:00:00Z" AUTOPILOT_TODAY="2026-12-14"
  unset SLACK_WEBHOOK_URL SLACK_WEBHOOK_URL_DEV
  mkrepo "$WS/one" acme/widget
  mkrepo "$WS/two" acme/widget            # a second clone of the same repo
  mkrepo "$WS/other" acme/gadget
  mkrepo "$WS/plain" -
  D="$CLAUDE_CONFIG_DIR/ccxp-autopilot"
}

_ap() { AUTOPILOT_TARGET_ROOT="$1" bash "$AP" "${@:2}"; }

# --- ap-data.sh -------------------------------------------------------------------------------

@test "ap-data-dir: <profile>/ccxp-autopilot/<owner>--<repo>, the same for every clone of a repo" {
  run bash -c "source '$APD'; ap-data-dir '$WS/one'"
  [ "$output" = "$D/acme--widget" ]
  run bash -c "source '$APD'; ap-data-dir '$WS/two'"
  [ "$output" = "$D/acme--widget" ]
  run bash -c "source '$APD'; ap-data-dir '$WS/other'"
  [ "$output" = "$D/acme--gadget" ]
}

@test "ap-data-dir: no origin gives local-<folder>-<8 hex>, and an https origin gives the same key as ssh" {
  run bash -c "source '$APD'; ap-data-dir '$WS/plain'"
  [[ "$output" =~ ^"$D"/local-plain-[0-9a-f]{8}$ ]]
  git -C "$WS/two" remote set-url origin https://github.com/acme/widget.git
  run bash -c "source '$APD'; ap-data-dir '$WS/two'"
  [ "$output" = "$D/acme--widget" ]
}

@test "ap-data-dir: case and ssh alias do not split a repo; subgroups stay in the key" {
  git -C "$WS/one" remote set-url origin git@github-work:Acme/Widget.git
  run bash -c "source '$APD'; ap-data-dir '$WS/one'"
  [ "$output" = "$D/acme--widget" ]
  git -C "$WS/other" remote set-url origin ssh://git@gitlab.com:2222/g1/sub/repo.git
  run bash -c "source '$APD'; ap-data-dir '$WS/other'"
  [ "$output" = "$D/g1--sub--repo" ]
}

@test "ap-data-key: slashes become --, odd characters _, never a dot-leading or traversal name" {
  run bash -c "source '$APD'; ap-data-key 'a/b'; echo; ap-data-key 'a b/c\$d'; echo; ap-data-key '../x'"
  [ "${lines[0]}" = "a--b" ]; [ "${lines[1]}" = "a_b--c_d" ]
  [[ "${lines[2]}" != .* ]]; [[ "${lines[2]}" != */* ]]
}

@test "ap-data-dir: AUTOPILOT_DATA_DIR overrides, no profile and no root print nothing and fail" {
  AUTOPILOT_DATA_DIR="$BATS_TEST_TMPDIR/d" run bash -c "source '$APD'; ap-data-dir '$WS/one'"
  [ "$output" = "$BATS_TEST_TMPDIR/d" ]
  run bash -c "source '$APD'; ap-data-dir ''"
  [ "$status" -ne 0 ]; [ -z "$output" ]
}

@test "ap-mkdir creates mode 700 and sourcing ap-data.sh creates nothing" {
  run bash -c "source '$APD'; ap-mkdir '$BATS_TEST_TMPDIR/x/y'"
  [ "$status" -eq 0 ]
  [ "$(stat -c %a "$BATS_TEST_TMPDIR/x/y" 2>/dev/null || stat -f %Lp "$BATS_TEST_TMPDIR/x/y")" = 700 ]
  [ ! -e "$D" ]
}

# --- autopilot-state.sh -----------------------------------------------------------------------

@test "a run writes state, config and history to the data directory, modes 600/700, nothing under any clone" {
  run _ap "$WS/one" start; [[ "$output" == *started* ]]
  _ap "$WS/one" record progress 1 T20260101-000001 >/dev/null
  _ap "$WS/one" config-set daily_cycle_cap 7 >/dev/null
  for f in state.json config.json history.jsonl; do
    [ -f "$D/acme--widget/$f" ] || { echo "missing $f"; ls -la "$D/acme--widget"; false; }
    [ "$(stat -c %a "$D/acme--widget/$f" 2>/dev/null || stat -f %Lp "$D/acme--widget/$f")" = 600 ] || { echo "mode of $f"; false; }
  done
  [ "$(stat -c %a "$D/acme--widget" 2>/dev/null || stat -f %Lp "$D/acme--widget")" = 700 ]
  [ -z "$(git -C "$WS/one" status --porcelain)" ]
  [ ! -e "$WS/one/dev/.autopilot-state.json" ] && [ ! -e "$WS/one/dev/.autopilot-config.json" ] && [ ! -e "$WS/one/dev/.autopilot-history.jsonl" ]
}

@test "two clones of one repo share state, config, history, the visit log, cursors and the dispatch clone path; two repos share nothing" {
  _ap "$WS/one" start >/dev/null
  _ap "$WS/one" config-set daily_cycle_cap 9 >/dev/null
  _ap "$WS/one" record progress 1 T20260101-000001 >/dev/null
  _ap "$WS/one" visit T20260101-000002 stalled "wait" snap >/dev/null
  run _ap "$WS/two" status; [ "$output" = on ]
  [ "$(_ap "$WS/two" config-show --json | jq -r '.daily_cycle_cap.value // .daily_cycle_cap')" = 9 ] || _ap "$WS/two" config-show | grep -q "9"
  run _ap "$WS/two" report; [[ "$output" == *"stalled: T20260101-000002 — wait"* ]]
  [ "$(wc -l < "$D/acme--widget/history.jsonl" | tr -d ' ')" = 1 ]
  [ "$(_ap "$WS/one" clone-path)" = "$(_ap "$WS/two" clone-path)" ]
  run _ap "$WS/other" status; [ "$output" = off ]
  run _ap "$WS/other" report; [[ "$output" != *T20260101-000002* ]]
  [ "$(_ap "$WS/other" clone-path)" != "$(_ap "$WS/one" clone-path)" ]
}

@test "the dispatch clone path hashes the slug: stable across clones, a slot suffix on slots above 1" {
  a="$(_ap "$WS/one" clone-path)"
  [[ "$a" =~ ^/tmp/autopilot-clone-widget-[0-9a-f]{8}$ ]]
  [ "$(_ap "$WS/one" clone-path --slot 2)" = "$a-s2" ]
  [ "$(_ap "$WS/one" clone-path "$WS/two")" = "$a" ]
}

@test "overdue and report read the data directory" {
  _ap "$WS/one" start >/dev/null
  jq '.next_wake_at = "2026-12-14T09:00:00Z"' "$D/acme--widget/state.json" > "$BATS_TEST_TMPDIR/s" && mv "$BATS_TEST_TMPDIR/s" "$D/acme--widget/state.json"
  run _ap "$WS/two" overdue; [ "$output" = 3600 ]
  run _ap "$WS/two" report; [[ "$output" == *"overdue: no wake fired since 2026-12-14T09:00:00Z"* ]]
}

@test "AUTOPILOT_DATA_DIR relocates all three files" {
  export AUTOPILOT_DATA_DIR="$BATS_TEST_TMPDIR/dd"
  _ap "$WS/one" start >/dev/null
  _ap "$WS/one" record progress 0 "" >/dev/null
  [ -f "$AUTOPILOT_DATA_DIR/state.json" ] && [ -f "$AUTOPILOT_DATA_DIR/history.jsonl" ]
  [ ! -e "$D" ]
}

@test "the per-file overrides still win and the history sits next to the state file under its legacy name" {
  export AUTOPILOT_STATE_FILE="$BATS_TEST_TMPDIR/st/state.json"
  mkdir -p "$BATS_TEST_TMPDIR/st"
  _ap "$WS/one" start >/dev/null
  _ap "$WS/one" record progress 0 "" >/dev/null
  [ -f "$BATS_TEST_TMPDIR/st/.autopilot-history.jsonl" ]
  [ ! -e "$D" ]
}

@test "the docs name the data directory and the migration" {
  grep -q 'ccxp-autopilot/<owner>--<repo>' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q 'ccxp-autopilot/<owner>--<repo>' "$REPO_ROOT/hud/README.md"
  ! grep -q 'dev/.autopilot-state.json' "$REPO_ROOT/autopilot/SKILL.md"
}

@test "with only AUTOPILOT_STATE_FILE set, config-set stays beside it and never reaches the profile data dir" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile2"; mkdir -p "$CLAUDE_CONFIG_DIR"
  export AUTOPILOT_STATE_FILE="$BATS_TEST_TMPDIR/st/state.json"; mkdir -p "$BATS_TEST_TMPDIR/st"
  unset AUTOPILOT_CONFIG_FILE
  run bash "$REPO_ROOT/autopilot/scripts/autopilot-state.sh" config-set max_dop 3
  [ -z "$(find "$CLAUDE_CONFIG_DIR" -name config.json 2>/dev/null)" ]
}

@test "a bound repo whose folder is gone: off still reaches its data directory" {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile3" CCXP_PROFILE_DIR="$BATS_TEST_TMPDIR/profile3"
  export CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/sessions3" CCXP_SESSION=sx
  mkdir -p "$CCXP_PROFILE_DIR/ccxp-autopilot/own--gone" "$CCXP_SESSIONS_DIR"
  printf '{"schema":2,"status":"paused","holds":{}}\n' > "$CCXP_PROFILE_DIR/ccxp-autopilot/own--gone/state.json"
  printf '{"session":"sx","autopilot_bind":{"slug":"own/gone","path":"%s/vanished"}}\n' "$BATS_TEST_TMPDIR" > "$CCXP_SESSIONS_DIR/sx.json"
  run bash "$AP" off
  [ "$(jq -r .status "$CCXP_PROFILE_DIR/ccxp-autopilot/own--gone/state.json")" = off ]
}
