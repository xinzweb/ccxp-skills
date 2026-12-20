#!/usr/bin/env bats
# T20261220-264787: `/repo sync` (repo/scripts/repo-sync.sh) and the SessionStart autosync mode (on by default since T20261220-263280).
# Hermetic: temp bare origins and clones, a temp registry, stubbed profile/account checks. No network.

load test_helper

setup() {
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  unset CCXP_AUTO_SYNC
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
  SYNC="$REPO_ROOT/repo/scripts/repo-sync.sh"
  REPOSH="$REPO_ROOT/repo/scripts/repo.sh"
  # gate stubs: a path containing "foreign" is another account
  printf '#!/usr/bin/env bash\ncase "$1" in *foreign*) echo "other -";; *) echo "same -";; esac\n' > "$BATS_TEST_TMPDIR/gate.sh"
  export CCXP_REPO_PROFILE_SH="$BATS_TEST_TMPDIR/gate.sh" CCXP_REPO_ACCOUNT_SH="$BATS_TEST_TMPDIR/gate.sh"
  mkdir -p "$BATS_TEST_TMPDIR/ws"
}

# mk <name>: bare origin + owner clone on main with one commit, pushed; echoes nothing
mk() {
  local n="$1" o="$BATS_TEST_TMPDIR/$1.git" c="$BATS_TEST_TMPDIR/ws/$1"
  git init -q --bare -b main "$o"
  git clone -q "$o" "$c" 2>/dev/null
  git -C "$c" checkout -q -b main 2>/dev/null || true
  git_identity "$c"
  mkdir -p "$c/dev/TODO"; echo a > "$c/f.txt"; echo k > "$c/dev/TODO/.gitkeep"
  git -C "$c" add -A; git -C "$c" commit -q -m one
  git -C "$c" push -q origin main 2>/dev/null
  git -C "$c" remote set-head origin main >/dev/null 2>&1 || true
}

# advance <name> [n]: a second clone pushes n commits to the origin
advance() {
  local n="$1" k="${2:-1}" t="$BATS_TEST_TMPDIR/adv-$1" i
  rm -rf "$t"; git clone -q "$BATS_TEST_TMPDIR/$n.git" "$t" 2>/dev/null
  git_identity "$t"
  for i in $(seq 1 "$k"); do echo "$i" >> "$t/g.txt"; git -C "$t" add -A; git -C "$t" commit -q -m "up$i"; done
  git -C "$t" push -q origin HEAD:main 2>/dev/null
}

register() {
  local json='{"repos":[' sep="" n
  for n in "$@"; do json="$json$sep{\"path\":\"$BATS_TEST_TMPDIR/ws/$n\",\"name\":\"$n\"}"; sep=","; done
  echo "$json]}" > "$CLAUDE_CONFIG_DIR/ccxp-repos.json"
}

@test "success: a clean clone on main is fast-forwarded, line shows old..new and the count" {
  mk alpha; advance alpha 2; register alpha
  old=$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse --short=7 HEAD)
  run bash "$SYNC" --all
  [ "$status" -eq 0 ]
  [[ "$output" == "alpha: synced $old.."*" (2 commits)" ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$(git -C "$BATS_TEST_TMPDIR/adv-alpha" rev-parse HEAD)" ]
}

@test "up to date: current, nothing changes" {
  mk alpha; register alpha
  run bash "$REPOSH" sync
  [ "$status" -eq 0 ]
  [ "$output" = "alpha: current" ]
}

@test "dirty clone (modified tracked file) is skipped and left as is" {
  mk alpha; advance alpha; register alpha
  echo changed >> "$BATS_TEST_TMPDIR/ws/alpha/f.txt"
  head=$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)
  run bash "$SYNC" --all
  [ "$status" -eq 0 ]
  [ "$output" = "alpha: skipped: modified or staged tracked files" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$head" ]
  grep -q changed "$BATS_TEST_TMPDIR/ws/alpha/f.txt"
}

@test "staged tracked change is skipped too; untracked files do not block the sync" {
  mk alpha; mk beta; advance alpha; advance beta; register alpha beta
  echo s >> "$BATS_TEST_TMPDIR/ws/alpha/f.txt"; git -C "$BATS_TEST_TMPDIR/ws/alpha" add f.txt
  echo u > "$BATS_TEST_TMPDIR/ws/beta/untracked.txt"
  run bash "$SYNC" --all
  [[ "$output" == *"alpha: skipped: modified or staged tracked files"* ]]
  [[ "$output" == *"beta: synced "* ]]
  [ -f "$BATS_TEST_TMPDIR/ws/beta/untracked.txt" ]
}

@test "non-default branch is skipped, branch and HEAD stay" {
  mk alpha; advance alpha; register alpha
  git -C "$BATS_TEST_TMPDIR/ws/alpha" checkout -q -b feature
  head=$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)
  run bash "$SYNC" --all
  [ "$output" = "alpha: skipped: on branch feature, not main" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" branch --show-current)" = feature ]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$head" ]
}

@test "diverged history is skipped, no merge or reset" {
  mk alpha; register alpha
  git -C "$BATS_TEST_TMPDIR/ws/alpha" commit -q --allow-empty -m local-only
  advance alpha
  head=$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)
  run bash "$SYNC" --all
  [ "$status" -eq 0 ]
  [[ "$output" == "alpha: skipped: diverged from origin/main (1 ahead, 1 behind)" ]]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$head" ]
}

@test "repo of another account is not touched by --all and refused by name" {
  mk alpha; mk foreign; advance alpha; advance foreign; register alpha foreign
  fhead=$(git -C "$BATS_TEST_TMPDIR/ws/foreign" rev-parse HEAD)
  run bash "$SYNC" --all
  [[ "$output" == *"alpha: synced "* ]]
  [[ "$output" != *"foreign:"* ]]
  [[ "$output" == *"1 registered repo(s) of another profile or GitHub account not touched"* ]]
  run bash "$SYNC" foreign
  [ "$status" -eq 7 ]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/foreign" rev-parse HEAD)" = "$fhead" ]
  # origin refs of the foreign clone were not even fetched
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/foreign" rev-parse origin/main)" = "$fhead" ]
}

@test "named repo: unknown name exits 4" {
  mk alpha; register alpha
  run bash "$SYNC" nosuchrepo
  [ "$status" -eq 4 ]
}

@test "it never deletes branches, tags or stashes and leaves other local branches alone" {
  mk alpha; advance alpha; register alpha
  c="$BATS_TEST_TMPDIR/ws/alpha"
  git -C "$c" branch side; git -C "$c" tag keep
  run bash "$SYNC" --all
  [[ "$output" == *"synced"* ]]
  git -C "$c" rev-parse -q --verify refs/heads/side
  git -C "$c" rev-parse -q --verify refs/tags/keep
}

@test "fetch failure is reported as failed with exit 1" {
  mk alpha; register alpha
  git -C "$BATS_TEST_TMPDIR/ws/alpha" remote set-url origin "$BATS_TEST_TMPDIR/missing.git"
  run bash "$SYNC" --all
  [ "$status" -eq 1 ]
  [ "$output" = "alpha: failed: fetch of origin failed" ]
}

@test "hook: on by default (CCXP_AUTO_SYNC unset), a stale clone is fast-forwarded quietly" {
  mk alpha; advance alpha
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/alpha\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' autosync"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$(git -C "$BATS_TEST_TMPDIR/adv-alpha" rev-parse HEAD)" ]
}

@test "hook: only the exact value 0 turns it off; empty, false, off and 1 leave it on" {
  for v in "" false off 1; do
    mk "a$v"; advance "a$v"
    CCXP_AUTO_SYNC="$v" run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/a$v\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' autosync"
    [ "$status" -eq 0 ]
    [ "$(git -C "$BATS_TEST_TMPDIR/ws/a$v" rev-parse HEAD)" = "$(git -C "$BATS_TEST_TMPDIR/adv-a$v" rev-parse HEAD)" ]
  done
}

@test "hook: a default-on skip still prints the one line naming the off switch" {
  mk alpha; advance alpha; echo x >> "$BATS_TEST_TMPDIR/ws/alpha/f.txt"
  run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/alpha\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' freshness"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep 'Repo sync')" = "Repo sync (CCXP_AUTO_SYNC=0 turns it off): alpha: skipped: modified or staged tracked files" ]
}

@test "hook: CCXP_AUTO_SYNC=0 is the off switch" {
  mk alpha; advance alpha
  head=$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)
  CCXP_AUTO_SYNC=0 run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/alpha\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' autosync"
  [ -z "$output" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$head" ]
}

@test "hook: CCXP_AUTO_SYNC=1 fast-forwards quietly and prints a line only on skip" {
  mk alpha; advance alpha
  CCXP_AUTO_SYNC=1 run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/alpha\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' autosync"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$(git -C "$BATS_TEST_TMPDIR/adv-alpha" rev-parse HEAD)" ]
  advance alpha; echo x >> "$BATS_TEST_TMPDIR/ws/alpha/f.txt"
  CCXP_AUTO_SYNC=1 run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/alpha\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' autosync"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$output")" = "Repo sync (CCXP_AUTO_SYNC=0 turns it off): alpha: skipped: modified or staged tracked files" ]
}

@test "hook: autosync runs inside the freshness mode (after its fetch), not in all or alerts" {
  mk alpha; advance alpha
  head=$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)
  for m in all alerts; do
    CCXP_AUTO_SYNC=1 run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/alpha\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' $m"
    [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$head" ]
  done
  CCXP_AUTO_SYNC=1 run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/alpha\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' freshness"
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/alpha" rev-parse HEAD)" = "$(git -C "$BATS_TEST_TMPDIR/adv-alpha" rev-parse HEAD)" ]
  [ "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$output" | grep -c 'Repo sync')" -eq 0 ]
}

@test "path mode (the hook) never touches a repo of another account" {
  mk foreign; advance foreign
  head=$(git -C "$BATS_TEST_TMPDIR/ws/foreign" rev-parse HEAD)
  run bash "$SYNC" --path "$BATS_TEST_TMPDIR/ws/foreign" --quiet
  [ "$status" -eq 0 ]; [ -z "$output" ]
  CCXP_AUTO_SYNC=1 run bash -c "echo '{\"cwd\":\"$BATS_TEST_TMPDIR/ws/foreign\"}' | bash '$REPO_ROOT/hooks/session-brief-hook.sh' freshness"
  [ "$(git -C "$BATS_TEST_TMPDIR/ws/foreign" rev-parse HEAD)" = "$head" ]
}

@test "detached HEAD and a repo without origin are skipped" {
  mk alpha; register alpha
  git -C "$BATS_TEST_TMPDIR/ws/alpha" checkout -q --detach
  run bash "$SYNC" --all
  [[ "$output" == "alpha: skipped: detached HEAD"* ]]
  git -C "$BATS_TEST_TMPDIR/ws/alpha" checkout -q main; git -C "$BATS_TEST_TMPDIR/ws/alpha" remote remove origin
  run bash "$SYNC" --all
  [ "$output" = "alpha: skipped: no origin remote" ]
}

@test "persona: the dispatcher never pulls and points at the hook or /repo sync" {
  f="$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
  grep -q 'or `/repo sync` does it; you never run pull' "$f"
  [ "$(wc -c < "$f")" -le 38738 ]
}
