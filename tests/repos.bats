#!/usr/bin/env bats
# Tests for _repos/repos.sh — repo registry: scan, list, paths (T20261031-139856).
# Hermetic: temp roots with real git repos, a real linked worktree and a real
# submodule; CLAUDE_CONFIG_DIR points at a temp dir so no developer registry
# is read or written. No network.

load test_helper

REPOS="$REPO_ROOT/_repos/repos.sh"

setup() {
  ROOT="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"
  mkdir -p "$ROOT"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  export REPOS_CACHE_TTL=600
  REG="$CLAUDE_CONFIG_DIR/ccxp-repos.json"
  CACHE="$CLAUDE_CONFIG_DIR/state/ccxp-repos.json"
}

# mkrepo <dir> [marker=1] — git repo with a first commit and optionally dev/TODO.
mkrepo() {
  local d="$1" marker="${2:-1}"
  mkdir -p "$d"
  git -C "$d" init -q .
  git_identity "$d"
  if [ "$marker" = 1 ]; then
    mkdir -p "$d/dev/TODO"
    : >"$d/dev/TODO/.gitkeep"
  fi
  : >"$d/README"
  git -C "$d" add -A
  git -C "$d" commit -q -m init
}

reg_paths() { jq -r '.repos[].path' "$REG" | sort; }

@test "guidelines-only folder is not listed" {
  mkrepo "$ROOT/real"
  mkrepo "$ROOT/docsonly" 0
  mkdir -p "$ROOT/docsonly/dev"
  : >"$ROOT/docsonly/dev/guidelines.md"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 added, 0 removed, 0 unchanged"* ]]
  [ "$(reg_paths)" = "$ROOT/real" ]
}

@test "a plain folder with dev/TODO but no git is not a repo" {
  mkdir -p "$ROOT/nogit/dev/TODO"
  mkrepo "$ROOT/real"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$ROOT/real" ]
}

@test "depth 1 vs owner/repo depth 2" {
  mkrepo "$ROOT/top"
  mkrepo "$ROOT/org/nested"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$(printf '%s\n%s\n' "$ROOT/org/nested" "$ROOT/top")" ]
  run bash "$REPOS" scan "$ROOT" --depth 1
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$ROOT/top" ]
  [[ "$output" == *"1 removed"* ]]
}

@test "never descends into a repo or symlink" {
  mkrepo "$ROOT/outer"
  mkrepo "$ROOT/outer/inner"
  mkrepo "$BATS_TEST_TMPDIR/elsewhere/linked"
  ln -s "$BATS_TEST_TMPDIR/elsewhere/linked" "$ROOT/linkedrepo"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$ROOT/outer" ]
  [[ "$output" == *"1 symlink(s) skipped"* ]]
}

@test "linked worktree collapses under main" {
  mkrepo "$ROOT/main"
  git -C "$ROOT/main" worktree add -q "$ROOT/main-wt-x" -b wt-x
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$ROOT/main" ]
  [[ "$output" == *"main (wt main-wt-x)"* ]]
}

@test "a linked worktree outside the root still adds its qualifying main" {
  mkrepo "$BATS_TEST_TMPDIR/home-of-main"
  mkdir -p "$ROOT"
  git -C "$BATS_TEST_TMPDIR/home-of-main" worktree add -q "$ROOT/wt-only" -b other
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$(cd "$BATS_TEST_TMPDIR/home-of-main" && pwd -P)" ]
}

@test "submodule root is skipped" {
  mkrepo "$BATS_TEST_TMPDIR/subsrc"
  mkrepo "$ROOT/host"
  git -C "$ROOT/host" -c protocol.file.allow=always submodule add -q "$BATS_TEST_TMPDIR/subsrc" sub
  [ -f "$ROOT/host/sub/.git" ]
  run bash "$REPOS" scan "$ROOT/host/sub"
  [ "$status" -eq 0 ]
  [[ "$output" == *"0 added, 0 removed, 0 unchanged"* ]]
  [ -z "$(reg_paths)" ]
}

@test "--all is display-only" {
  mkrepo "$ROOT/real"
  mkrepo "$ROOT/plain" 0
  run bash "$REPOS" scan "$ROOT" --all
  [ "$status" -eq 0 ]
  [[ "$output" == *"plain"* ]]
  [[ "$output" == *"display-only"* ]]
  [ ! -e "$REG" ]
  [ ! -e "$CACHE" ]
}

@test "aliases survive rescan" {
  mkrepo "$ROOT/real"
  bash "$REPOS" scan "$ROOT" >/dev/null
  jq '.repos[0].aliases = ["rl"]' "$REG" >"$REG.new" && mv "$REG.new" "$REG"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.repos[0].aliases[0]' "$REG")" = "rl" ]
  [[ "$output" == *"0 added, 0 removed, 1 unchanged"* ]]
}

@test "slug comes from origin, ssh alias included" {
  mkrepo "$ROOT/real"
  git -C "$ROOT/real" remote add origin git@my-alias:some-org/real-repo.git
  bash "$REPOS" scan "$ROOT" >/dev/null
  [ "$(jq -r '.repos[0].slug' "$REG")" = "some-org/real-repo" ]
}

@test "stale path pruned by scan, omitted by list" {
  mkrepo "$ROOT/keep"
  mkrepo "$ROOT/gone"
  bash "$REPOS" scan "$ROOT" >/dev/null
  mkdir -p "$BATS_TEST_TMPDIR/graveyard"
  mv "$ROOT/gone" "$BATS_TEST_TMPDIR/graveyard/gone"
  run bash "$REPOS" list --fresh
  [ "$status" -eq 0 ]
  [[ "$output" != *" gone "* ]]
  [[ "$output" == *"1 stale path(s) skipped"* ]]
  [ "$(jq '.repos | length' "$REG")" -eq 2 ]
  run bash "$REPOS" scan "$ROOT"
  [[ "$output" == *"0 added, 1 removed, 1 unchanged"* ]]
  [ "$(jq '.repos | length' "$REG")" -eq 1 ]
}

@test "malformed registry is not overwritten" {
  mkrepo "$ROOT/real"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  printf '{not json' >"$REG"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 6 ]
  [ "$(cat "$REG")" = "{not json" ]
  run bash "$REPOS" list
  [ "$status" -eq 6 ]
}

@test "zero-arg scan stores the sibling root with depth 1" {
  mkrepo "$ROOT/me"
  mkrepo "$ROOT/sibling"
  mkrepo "$ROOT/deeper/inner"
  cd "$ROOT/me"
  run bash "$REPOS" scan
  [ "$status" -eq 0 ]
  [ "$(jq -r '.roots[0].depth' "$REG")" = "1" ]
  [ "$(jq -r '.roots[0].path' "$REG")" = "$ROOT" ]
  [ "$(reg_paths)" = "$(printf '%s\n%s\n' "$ROOT/me" "$ROOT/sibling")" ]
}

@test "scan with nothing to scan exits 2" {
  mkdir -p "$BATS_TEST_TMPDIR/not-git"
  cd "$BATS_TEST_TMPDIR/not-git"
  run env GIT_CEILING_DIRECTORIES="$BATS_TEST_TMPDIR" bash "$REPOS" scan
  [ "$status" -eq 2 ]
  [[ "$output" == *"nothing to scan"* ]]
}

@test "--roots is not remembered" {
  mkrepo "$ROOT/real"
  run bash "$REPOS" scan --roots "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(jq '.roots | length' "$REG")" -eq 0 ]
  [ "$(reg_paths)" = "$ROOT/real" ]
  run env CCXP_REPO_ROOTS="$ROOT" bash "$REPOS" scan
  [ "$status" -eq 0 ]
  [ "$(jq '.roots | length' "$REG")" -eq 0 ]
}

@test "a path scan remembers the root and a bare scan reuses it" {
  mkrepo "$ROOT/real"
  bash "$REPOS" scan "$ROOT" >/dev/null
  [ "$(jq -r '.roots[0].path' "$REG")" = "$ROOT" ]
  mkrepo "$ROOT/late"
  cd "$BATS_TEST_TMPDIR"
  run env GIT_CEILING_DIRECTORIES="$BATS_TEST_TMPDIR" bash "$REPOS" scan
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 added"* ]]
}

@test "exclude glob" {
  mkrepo "$ROOT/real"
  mkrepo "$ROOT/real-wt-old"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  printf '{"exclude":["*-wt-*"]}' >"$REG"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$ROOT/real" ]
  [ "$(jq -r '.exclude[0]' "$REG")" = "*-wt-*" ]
}

@test "scan and list never write into a scanned repo" {
  mkrepo "$ROOT/real"
  : >"$ROOT/real/tracked"
  git -C "$ROOT/real" add tracked
  git -C "$ROOT/real" commit -q -m t
  sleep 1
  touch "$ROOT/real/tracked"      # stat-dirty file: a plain `git status` would rewrite .git/index
  marker="$BATS_TEST_TMPDIR/marker"
  : >"$marker"
  sleep 1
  bash "$REPOS" scan "$ROOT" >/dev/null
  bash "$REPOS" list --fresh >/dev/null
  run find "$ROOT/real" -newer "$marker"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "list does not change .git" {
  mkrepo "$ROOT/real"
  bash "$REPOS" scan "$ROOT" >/dev/null
  before="$(find "$ROOT/real/.git" -type f | LC_ALL=C sort | xargs cksum)"
  bash "$REPOS" list --fresh >/dev/null
  after="$(find "$ROOT/real/.git" -type f | LC_ALL=C sort | xargs cksum)"
  [ "$before" = "$after" ]
}

@test "list with no registry says to scan and exits 0" {
  run bash "$REPOS" list
  [ "$status" -eq 0 ]
  [[ "$output" == *"/repo scan"* ]]
  run bash "$REPOS" list --json
  [ "$status" -eq 0 ]
  [ "$output" = "[]" ]
}

@test "list shows fields and marks the current repo" {
  mkrepo "$ROOT/real"
  : >"$ROOT/real/dev/TODO/T20260101-000001-first.md"
  : >"$ROOT/real/dev/TODO/T20260101-000002-second.md"
  printf '# Q\n\n- [T20260101-000002](T20260101-000002-second.md): the second thing\n- [T20260101-000001](T20260101-000001-first.md): first\n' >"$ROOT/real/dev/TODO/queue.md"
  echo dirty >>"$ROOT/real/README"
  mkrepo "$ROOT/other"
  bash "$REPOS" scan "$ROOT" >/dev/null
  cd "$ROOT/real"
  run bash "$REPOS" list --fresh
  [ "$status" -eq 0 ]
  [[ "$output" == *"REPO"*"BRANCH"*"DIRTY"*"TASKS"*"TOP"* ]]
  real_line="$(printf '%s\n' "$output" | grep -E '^\*[[:space:]]+real ')"
  [[ "$real_line" == *"dirty"* ]]
  [[ "$real_line" == *" 2 "* ]]
  [[ "$real_line" == *"T20260101-000002 the second thing"* ]]
  other_line="$(printf '%s\n' "$output" | grep -E '^ [[:space:]]+other ')"
  [[ "$other_line" == *"clean"* ]]
}

@test "list names a current repo that is not registered" {
  mkrepo "$ROOT/real"
  bash "$REPOS" scan "$ROOT" >/dev/null
  mkrepo "$BATS_TEST_TMPDIR/unregistered"
  cd "$BATS_TEST_TMPDIR/unregistered"
  run bash "$REPOS" list
  [ "$status" -eq 0 ]
  [[ "$output" == *"Current repo:"*"unregistered"*"not in the registry"* ]]
}

@test "list --json" {
  mkrepo "$ROOT/real"
  bash "$REPOS" scan "$ROOT" >/dev/null
  cd "$ROOT/real"
  run bash "$REPOS" list --json
  [ "$status" -eq 0 ]
  [ "$(printf '%s' "$output" | jq -r '.[0].name')" = "real" ]
  [ "$(printf '%s' "$output" | jq -r '.[0].current')" = "true" ]
  [ "$(printf '%s' "$output" | jq -r '.[0].open_tasks')" = "0" ]
  [ "$(printf '%s' "$output" | jq -r '.[0].dirty')" = "false" ]
}

@test "queue top skips struck-through" {
  mkrepo "$ROOT/real"
  printf '# Q\n\n- [T20260101-000008](a.md): ~~already shipped~~\n- [T20260101-000009](a.md): live one\n' >"$ROOT/real/dev/TODO/queue.md"
  bash "$REPOS" scan "$ROOT" >/dev/null
  run bash "$REPOS" list --json
  [ "$(printf '%s' "$output" | jq -r '.[0].top_task')" = "T20260101-000009 live one" ]
}

@test "worktree has its own row" {
  mkrepo "$ROOT/main"
  git -C "$ROOT/main" worktree add -q "$ROOT/main-wt-x" -b wt-x
  bash "$REPOS" scan "$ROOT" >/dev/null
  cd "$ROOT/main-wt-x"
  run bash "$REPOS" list --fresh
  [ "$status" -eq 0 ]
  wt_line="$(printf '%s\n' "$output" | grep -F '(wt main-wt-x)')"
  [[ "$wt_line" == "*"* ]]
  [[ "$wt_line" == *"wt-x"* ]]
}

@test "cache reused then invalidated (registry, dir mtime, --fresh)" {
  mkrepo "$ROOT/real"
  bash "$REPOS" scan "$ROOT" >/dev/null
  # New task file: not visible while the cache is fresh, visible with --fresh.
  : >"$ROOT/real/dev/TODO/T20260101-000005-new.md"
  run bash "$REPOS" list --json
  [ "$(printf '%s' "$output" | jq -r '.[0].open_tasks')" = "0" ]
  run bash "$REPOS" list --json --fresh
  [ "$(printf '%s' "$output" | jq -r '.[0].open_tasks')" = "1" ]
  # Registry change (explicit mtime) invalidates.
  : >"$ROOT/real/dev/TODO/T20260101-000006-new.md"
  touch -t 203001010000 "$REG"
  run bash "$REPOS" list --json
  [ "$(printf '%s' "$output" | jq -r '.[0].open_tasks')" = "2" ]
  # TTL 0 invalidates.
  : >"$ROOT/real/dev/TODO/T20260101-000007-new.md"
  REPOS_CACHE_TTL=0 run bash "$REPOS" list --json
  [ "$(printf '%s' "$output" | jq -r '.[0].open_tasks')" = "3" ]
  # A scanned folder that changed prints the rescan hint and recomputes.
  : >"$ROOT/real/dev/TODO/T20260101-000008-new.md"
  touch -t 203001010000 "$ROOT"
  run bash "$REPOS" list
  [[ "$output" == *"Scanned folders changed"* ]]
  run bash "$REPOS" list --json
  [ "$(printf '%s' "$output" | jq -r '.[0].open_tasks')" = "4" ]
}

@test "path with spaces" {
  mkrepo "$ROOT/with space/repo one"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ "$(reg_paths)" = "$ROOT/with space/repo one" ]
  run bash "$REPOS" list --fresh
  [ "$status" -eq 0 ]
  [[ "$output" == *"repo one"* ]]
}

@test "paths lists registry plus siblings, no worktrees" {
  mkrepo "$ROOT/me"
  mkrepo "$ROOT/sibling"
  mkrepo "$BATS_TEST_TMPDIR/elsewhere/reg"
  git -C "$ROOT/me" worktree add -q "$ROOT/me-wt" -b mywt
  bash "$REPOS" scan "$BATS_TEST_TMPDIR/elsewhere" >/dev/null
  cd "$ROOT/me"
  run bash "$REPOS" paths
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '%s\n%s\n%s\n' "$BATS_TEST_TMPDIR/elsewhere/reg" "$ROOT/me" "$ROOT/sibling" | sed "s#^$BATS_TEST_TMPDIR#$(cd "$BATS_TEST_TMPDIR" && pwd -P)#" | LC_ALL=C sort)" ]
}

@test "usage: unknown verb exits 2, help exits 0" {
  run bash "$REPOS" bogus
  [ "$status" -eq 2 ]
  run bash "$REPOS" help
  [ "$status" -eq 0 ]
  [[ "$output" == *"repos.sh scan"* ]]
}

@test "sourcing the script has no side effects" {
  run bash -c "source '$REPOS'; type repos-scan >/dev/null && echo ok"
  [ "$status" -eq 0 ]
  [ "$output" = "ok" ]
}

@test "repo.sh forwards scan and list and rejects unknown verbs" {
  RS="$REPO_ROOT/repo/scripts/repo.sh"
  mkrepo "$ROOT/real"
  run bash "$RS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 added"* ]]
  run bash "$RS" list --fresh
  [ "$status" -eq 0 ]
  [[ "$output" == *"real"* ]]
  run bash "$RS"
  [ "$status" -eq 0 ]
  [[ "$output" == *"real"* ]]
  run bash "$RS" frobnicate
  [ "$status" -eq 2 ]
}

@test "bare scan keeps a remembered depth-2 root" {
  mkrepo "$ROOT/me"
  mkrepo "$ROOT/org/nested"
  bash "$REPOS" scan "$ROOT" >/dev/null
  [ "$(jq -r '.roots[0].depth' "$REG")" = "2" ]
  cd "$ROOT/me"
  run bash "$REPOS" scan
  [ "$status" -eq 0 ]
  [[ "$output" == *"0 added, 0 removed, 2 unchanged"* ]]
  [ "$(jq -r '.roots[0].depth' "$REG")" = "2" ]
}

@test "list does not invoke a configured fsmonitor" {
  mkrepo "$ROOT/real"
  mkdir -p "$BATS_TEST_TMPDIR/fsm-calls"
  cat >"$BATS_TEST_TMPDIR/fsm.sh" <<HOOK
#!/bin/sh
touch "$BATS_TEST_TMPDIR/fsm-calls/called.\$\$"
HOOK
  chmod +x "$BATS_TEST_TMPDIR/fsm.sh"
  git -C "$ROOT/real" config core.fsmonitor "$BATS_TEST_TMPDIR/fsm.sh"
  # Precondition: a plain `git status` does call the hook, so the test can fail.
  git -C "$ROOT/real" status --porcelain >/dev/null 2>&1 || true
  [ "$(ls "$BATS_TEST_TMPDIR/fsm-calls" | wc -l | tr -d ' ')" -ge 1 ]
  before="$(ls "$BATS_TEST_TMPDIR/fsm-calls" | wc -l | tr -d ' ')"
  bash "$REPOS" scan "$ROOT" >/dev/null
  bash "$REPOS" list --fresh >/dev/null
  [ "$(ls "$BATS_TEST_TMPDIR/fsm-calls" | wc -l | tr -d ' ')" = "$before" ]
}

@test "CDPATH does not break a relative scan path" {
  mkrepo "$ROOT/real"
  cd "$BATS_TEST_TMPDIR"
  run env CDPATH="$BATS_TEST_TMPDIR:/" bash "$REPOS" scan ws
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 added"* ]]
}

@test "scan --depth or --roots without a value exits 2" {
  run bash "$REPOS" scan --depth
  [ "$status" -eq 2 ]
  run bash "$REPOS" scan --roots
  [ "$status" -eq 2 ]
}

@test "paths honours the registry exclude globs" {
  mkrepo "$ROOT/me"
  mkrepo "$ROOT/me-wt-skipme"
  mkrepo "$ROOT/sibling"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  printf '{"exclude":["*-wt-*"]}' >"$REG"
  cd "$ROOT/me"
  run bash "$REPOS" paths
  [ "$status" -eq 0 ]
  [[ "$output" == *"$ROOT/sibling"* ]]
  [[ "$output" != *"skipme"* ]]
}

# --- soft switch gate (T20261214-664125) -------------------------------------
# `repos.sh switch` is allowed only into a repo with the same CLAUDE_CONFIG_DIR and GitHub account.
# The two checks are stubbed through CCXP_REPO_PROFILE_SH / CCXP_REPO_ACCOUNT_SH (their own tests:
# repo_profile.bats, repo_account.bats).

# gate_stub <name> <verdict>: a check script printing "<verdict> -"
gate_stub() {
  mkdir -p "$BATS_TEST_TMPDIR/stubs"
  printf '#!/bin/sh\necho "%s -"\n' "$2" >"$BATS_TEST_TMPDIR/stubs/$1.sh"
  printf '%s' "$BATS_TEST_TMPDIR/stubs/$1.sh"
}

gate_setup() {
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/active"
  unset CCXP_REPO CCXP_PROFILE_DIR
  mkrepo "$ROOT/here"
  mkrepo "$ROOT/Other Repo.With_Odd Chars-and-a-very-long-folder-name-over-32"
  bash "$REPOS" scan "$ROOT" >/dev/null
  cd "$ROOT/here"
  # the bus clause reads other profiles' bus configs and the registry: keep the developer's own out
  export HOME="$BATS_TEST_TMPDIR/home" CCXP_BUS_ROOT="$BATS_TEST_TMPDIR/busroot"
  unset CCXP_BUS_NAME CCXP_BUS_PROFILE_DIRS CCXP_BUS_AUTO
}

@test "soft switch matrix: only profile same + account same switches" {
  gate_setup
  local p a
  for p in same other unknown; do
    for a in same other unknown; do
      rm -f "$CCXP_ACTIVE_REPO_FILE"
      CCXP_REPO_PROFILE_SH="$(gate_stub "p-$p" "$p")" CCXP_REPO_ACCOUNT_SH="$(gate_stub "a-$a" "$a")" \
        run bash "$REPOS" switch Other
      if [ "$p" = same ] && [ "$a" = same ]; then
        [ "$status" -eq 0 ] || { echo "p=$p a=$a status=$status $output"; false; }
        [ -f "$CCXP_ACTIVE_REPO_FILE" ]
      else
        [ "$status" -eq 7 ] || { echo "p=$p a=$a status=$status $output"; false; }
        [[ "$output" == *"soft switch refused:"*"(profile: $p, gh account: $a)"* ]]
        [ ! -e "$CCXP_ACTIVE_REPO_FILE" ]
      fi
    done
  done
}

@test "refusal prints cd <path> && ccx --anchor <anchor> with a valid anchor" {
  gate_setup
  CCXP_REPO_PROFILE_SH="$(gate_stub p other)" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  local dir="$ROOT/Other Repo.With_Odd Chars-and-a-very-long-folder-name-over-32"
  # the path is shell-quoted so the printed command pastes safely (spaces, metacharacters)
  [[ "$output" == *"open it yourself: cd $(printf '%q' "$dir") && ccx --anchor "* ]]
  local anchor="${output##*--anchor }"
  [[ "$anchor" =~ ^[a-z0-9][a-z0-9-]{0,31}$ ]]
  [ "$anchor" = "other-repo-with-odd-chars-and-a-" ]
}

@test "repos.sh and bus.sh parse under /bin/bash (3.2 on macOS)" {
  # bash 3.2 reads quotes inside comments in $( ), so a comment there can break the whole file
  run /bin/bash -n "$REPOS"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  run /bin/bash -n "$REPO_ROOT/_bus/bus.sh"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
}

# profile_stub <verdict> <profile dir>: a repo-profile check printing "<verdict> <dir>"
profile_stub() {
  mkdir -p "$BATS_TEST_TMPDIR/stubs"
  printf '#!/bin/sh\necho "%s %s"\n' "$1" "$2" >"$BATS_TEST_TMPDIR/stubs/pdir.sh"
  printf '%s' "$BATS_TEST_TMPDIR/stubs/pdir.sh"
}

@test "refusal names the bus address <profile>/<anchor>: sanitised anchor, profile from the folder name" {
  gate_setup
  CCXP_REPO_PROFILE_SH="$(profile_stub other "$ROOT/.claude-work")" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  [[ "$output" == *"reachable on the bus as work/other-repo-with-odd-chars-and-a-;"* ]]
  # the clause sits before the command, which still ends the line
  [[ "$output" == *"; open it yourself: cd "*" && ccx --anchor other-repo-with-odd-chars-and-a-" ]]
}

@test "refusal bus address for a plain anchor, the profile name from the target's bus config when it has one" {
  gate_setup
  mkrepo "$ROOT/plainrepo"
  bash "$REPOS" scan "$ROOT" >/dev/null
  mkdir -p "$ROOT/.claude-lab/ccxp-bus"
  printf '{"name":"labbench"}' >"$ROOT/.claude-lab/ccxp-bus/config.json"
  CCXP_REPO_PROFILE_SH="$(profile_stub other "$ROOT/.claude-lab")" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch plainrepo
  [ "$status" -eq 7 ]
  [[ "$output" == *"reachable on the bus as labbench/plainrepo;"* ]]
}

@test "refusal bus address says <profile> when the target profile is not known" {
  gate_setup
  CCXP_REPO_PROFILE_SH="$(gate_stub p unknown)" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  [[ "$output" == *"reachable on the bus as <profile>/other-repo-with-odd-chars-and-a-;"* ]]
}

# no_bus_clause <profile dir>: the refusal for a target in that profile promises no bus address
no_bus_clause() {
  CCXP_REPO_PROFILE_SH="$(profile_stub other "$1")" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [ "$status" -eq 7 ] && [[ "$output" != *"on the bus"* ]] && [[ "$output" == *"gh account: same); open it yourself: cd "* ]]
}

@test "refusal leaves the bus clause out when the target profile gives no bus name" {
  gate_setup
  no_bus_clause "$ROOT/me@example.com"
  [[ "$output" != *"@example.com/"* ]]
  mkdir -p "$ROOT/.claude-bad/ccxp-bus"
  printf '{"name":"Not A Name"}' >"$ROOT/.claude-bad/ccxp-bus/config.json"
  no_bus_clause "$ROOT/.claude-bad"
}

@test "refusal leaves the bus clause out when another profile already uses the target's folder name" {
  gate_setup
  mkdir -p "$ROOT/.claude-lab/ccxp-bus"
  printf '{"name":"work"}' >"$ROOT/.claude-lab/ccxp-bus/config.json"
  no_bus_clause "$ROOT/.claude-work"
}

@test "refusal with CCXP_BUS_AUTO=0 names an address only for an owner-made bus config" {
  gate_setup
  export CCXP_BUS_AUTO=0
  no_bus_clause "$ROOT/.claude-work"
  mkdir -p "$ROOT/.claude-lab/ccxp-bus"
  printf '{"name":"labbench","auto":true}' >"$ROOT/.claude-lab/ccxp-bus/config.json"
  no_bus_clause "$ROOT/.claude-lab"
  printf '{"name":"labbench"}' >"$ROOT/.claude-lab/ccxp-bus/config.json"
  CCXP_REPO_PROFILE_SH="$(profile_stub other "$ROOT/.claude-lab")" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [[ "$output" == *"reachable on the bus as labbench/"* ]]
}

@test "refusal leaves the bus clause out when the target profile turned the bus off" {
  gate_setup
  mkdir -p "$ROOT/.claude-off/ccxp-bus"
  printf '{"name":"off","auto":false}' >"$ROOT/.claude-off/ccxp-bus/config.json"
  no_bus_clause "$ROOT/.claude-off"
}

@test "refusal writes nothing: neither the pointer nor the session active_repo" {
  gate_setup
  export CCXP_PROFILE_DIR="$BATS_TEST_TMPDIR/prof"; mkdir -p "$CCXP_PROFILE_DIR"
  CCXP_REPO_PROFILE_SH="$(gate_stub p unknown)" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  [ ! -e "$CCXP_ACTIVE_REPO_FILE" ]
  [ -z "$(find "$CCXP_PROFILE_DIR" -type f 2>/dev/null)" ]
}

@test "a missing or failing check script counts as unknown (refused)" {
  gate_setup
  CCXP_REPO_PROFILE_SH="$BATS_TEST_TMPDIR/nope.sh" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  [[ "$output" == *"(profile: unknown, gh account: same)"* ]]
}

@test "the cwd repo, -, --clear and --reset always pass the gate" {
  gate_setup
  export CCXP_REPO_PROFILE_SH="$(gate_stub p other)" CCXP_REPO_ACCOUNT_SH="$(gate_stub a other)"
  run bash "$REPOS" switch here
  [ "$status" -eq 0 ]
  local arg
  for arg in - --clear --reset; do
    run bash "$REPOS" switch "$arg"
    [ "$status" -eq 0 ]
  done
  run bash "$REPOS" switch
  [ "$status" -eq 0 ]
}

@test "no member-repo or dev/HUB.md gate in the switch path" {
  ! grep -n "HUB" "$REPO_ROOT/_repos/repos.sh" | grep -v "^[0-9]*:[[:space:]]*#"
  gate_setup
  mkdir -p "$ROOT/Other Repo.With_Odd Chars-and-a-very-long-folder-name-over-32/dev"
  # no dev/HUB.md anywhere: a same+same switch still works
  CCXP_REPO_PROFILE_SH="$(gate_stub p same)" CCXP_REPO_ACCOUNT_SH="$(gate_stub a same)" run bash "$REPOS" switch Other
  [ "$status" -eq 0 ]
}

@test "docs: glossary has the Repos & sessions terms and repo/SKILL.md describes the soft switch gate" {
  local t
  for t in "active repo" "autopilot binding" "hard switch" "soft switch" "target repo"; do
    grep -q "^- \*\*$t\*\*" "$REPO_ROOT/glossary.md"
  done
  grep -q '^## Repos & sessions' "$REPO_ROOT/glossary.md"
  grep -q 'Soft switch gate' "$REPO_ROOT/repo/SKILL.md"
  grep -q 'ccx --anchor' "$REPO_ROOT/repo/SKILL.md"
  grep -q 'gh-config.sh' "$REPO_ROOT/_repos/README.md"
}

@test "the default gate uses the real repo-profile.sh and repo-account.sh" {
  gate_setup
  local other="$ROOT/Other Repo.With_Odd Chars-and-a-very-long-folder-name-over-32"
  export HOME="$BATS_TEST_TMPDIR/home"; mkdir -p "$HOME"
  export CLAUDE_CONFIG_DIR="$HOME/.claude-a" CCXP_PROFILE_DIR="$HOME/.claude-a"
  unset GH_CONFIG_DIR CCXP_REPO_PROFILE_SH CCXP_REPO_ACCOUNT_SH
  mkdir -p "$BATS_TEST_TMPDIR/nobin"; printf '#!/bin/sh\nexit 1\n' >"$BATS_TEST_TMPDIR/nobin/direnv"; chmod +x "$BATS_TEST_TMPDIR/nobin/direnv"
  PATH="$BATS_TEST_TMPDIR/nobin:$PATH"
  # same profile, no gh assignment on either side: switches
  printf 'export CLAUDE_CONFIG_DIR=$HOME/.claude-a\n' >"$other/.envrc"
  run bash "$REPOS" switch Other
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ -f "$CCXP_ACTIVE_REPO_FILE" ]
  rm -f "$CCXP_ACTIVE_REPO_FILE"
  # another gh account: refused, nothing written
  printf 'export CLAUDE_CONFIG_DIR=$HOME/.claude-a\nexport GH_CONFIG_DIR=$HOME/.config/gh-b\n' >"$other/.envrc"
  run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  [[ "$output" == *"(profile: same, gh account: other)"* ]]
  [ ! -e "$CCXP_ACTIVE_REPO_FILE" ]
  # another profile: refused
  printf 'export CLAUDE_CONFIG_DIR=$HOME/.claude-b\n' >"$other/.envrc"
  run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  [[ "$output" == *"(profile: other, gh account: same)"* ]]
  # no .envrc at all: the profile cannot be told, refused
  rm -f "$other/.envrc"
  run bash "$REPOS" switch Other
  [ "$status" -eq 7 ]
  [[ "$output" == *"(profile: unknown, gh account: same)"* ]]
}

@test "docs (T20261214-100864): /task verbs follow the session's repo through a worktree; the rule text says so" {
  ! grep -q 'still act on the repo of the session cwd' "$REPO_ROOT/repo/SKILL.md"
  ! grep -q 'a real run always acts on the cwd repo' "$REPO_ROOT/task/verbs/stage.md" "$REPO_ROOT/task/verbs/top.md" "$REPO_ROOT/task/verbs/bottom.md"
  grep -q 'active.sh work-root' "$REPO_ROOT/repo/SKILL.md"
  for v in stage top bottom; do grep -q 'active-work-root' "$REPO_ROOT/task/verbs/$v.md"; done
  for v in sweep claim release new migrate; do grep -q 'active.sh work-root' "$REPO_ROOT/task/verbs/$v.md"; done
  grep -q 'origin/<default>' "$REPO_ROOT/task/verbs/list.md"
  ! grep -q 'always use the current repo' "$REPO_ROOT/task/verbs/next.md"
  for f in "$REPO_ROOT/dev/guidelines.md" "$REPO_ROOT/repo-conventions/templates/guidelines.md"; do
    grep -q 'Mutating work stays in a worktree or ephemeral clone' "$f"
    ! grep -q 'Mutating work stays in the launch repo' "$f"
  done
  grep -q 'active.sh resolve' "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
}

@test "docs (T20261214-565295): /drive follows the session's repo; no cwd-only list is left" {
  grep -q 'preflight.sh' "$REPO_ROOT/repo/SKILL.md"
  grep -q 'go repo=<path>' "$REPO_ROOT/repo/SKILL.md"
  grep -q '/drive. since T20261214-565295' "$REPO_ROOT/_repos/README.md"
  ! grep -q 'Partly planned' "$REPO_ROOT/glossary.md"
  ! grep -q 'cwd-only rule' "$REPO_ROOT/glossary.md" "$REPO_ROOT/repo/SKILL.md"
  grep -q 'repo=<path>' "$REPO_ROOT/drive/SKILL.md"
  grep -q 'never in the active clone' "$REPO_ROOT/drive/SKILL.md" || grep -q "Never \`cd\` into the active clone" "$REPO_ROOT/drive/SKILL.md"
}

@test "docs (T20261217-350760): every write verb shows the --repo opt-in and the wrong-repo guard; the rule lives in _repos/README.md" {
  for v in stage top bottom new claim release sweep migrate; do
    grep -q -- '--repo <path|name>' "$REPO_ROOT/task/verbs/$v.md"
    grep -q 'Wrong-repo guard (T20261217-350760)' "$REPO_ROOT/task/verbs/$v.md"
    grep -q '_repos/README.md' "$REPO_ROOT/task/verbs/$v.md"
  done
  grep -q -- '/task stage T<id> --repo <path|name>' "$REPO_ROOT/task/verbs/new.md"
  grep -q 'Which repo a write acts on' "$REPO_ROOT/_repos/README.md"
  grep -q 'CCXP_NO_ACTIVE=1' "$REPO_ROOT/repo/SKILL.md"
  grep -q 'CCXP_NO_ACTIVE=1' "$REPO_ROOT/agent-pairing/job-prompt.md"
  grep -q -- 'work-root <id> <slug> --repo <path>' "$REPO_ROOT/drive/SKILL.md"
}

@test "a linked registry stays a link after a scan (T20261230-172672)" {
  mkrepo "$ROOT/real"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  echo '{}' >"$BATS_TEST_TMPDIR/registry.json"
  ln -s "$BATS_TEST_TMPDIR/registry.json" "$REG"
  chmod 640 "$BATS_TEST_TMPDIR/registry.json"
  run bash "$REPOS" scan "$ROOT"
  [ "$status" -eq 0 ]
  [ -L "$REG" ]
  [ "$(stat -c %a "$BATS_TEST_TMPDIR/registry.json" 2>/dev/null || stat -f %Lp "$BATS_TEST_TMPDIR/registry.json")" = "640" ]
  [ "$(jq -r '.repos[].path' "$BATS_TEST_TMPDIR/registry.json")" = "$ROOT/real" ]
}
