#!/usr/bin/env bats
# T20261222-179589: the sync of the session's own clone during the session (repo/scripts/session-sync.sh).
# Hermetic: temp bare origins and clones, a temp state dir and session registry, stubbed profile/account checks. No network.

load test_helper

setup() {
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cfg"
  unset CCXP_AUTO_SYNC CCXP_SYNC_INTERVAL CLAUDE_PROJECT_DIR CCXP_SESSION DRIVE_NO_ACTIVE CCXP_NO_ACTIVE CCXP_ACTIVE_SESSION_OFF
  export CCXP_SYNC_STATE_DIR="$BATS_TEST_TMPDIR/state" CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/sessions" CCXP_SESSION_PID=$$
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR" "$BATS_TEST_TMPDIR/ws"
  printf '#!/usr/bin/env bash\ncase "$1" in *foreign*) echo "other -";; *) echo "same -";; esac\n' > "$BATS_TEST_TMPDIR/gate.sh"
  export CCXP_REPO_PROFILE_SH="$BATS_TEST_TMPDIR/gate.sh" CCXP_REPO_ACCOUNT_SH="$BATS_TEST_TMPDIR/gate.sh"
  SS="$REPO_ROOT/repo/scripts/session-sync.sh"
  WS="$(cd "$BATS_TEST_TMPDIR/ws" && pwd -P)"
}

# mk <name>: bare origin + a clone on main with one commit, pushed
mk() {
  local o="$BATS_TEST_TMPDIR/$1.git" c="$WS/$1"
  git init -q --bare -b main "$o"
  git clone -q "$o" "$c" 2>/dev/null
  git -C "$c" checkout -q -b main 2>/dev/null || true
  git_identity "$c"
  mkdir -p "$c/dev/TODO"; echo a > "$c/f.txt"; echo k > "$c/dev/TODO/.gitkeep"
  git -C "$c" add -A; git -C "$c" commit -q -m one
  git -C "$c" push -q origin main 2>/dev/null
  git -C "$c" remote set-head origin main >/dev/null 2>&1 || true
}

# advance <name> [file]: another clone commits <file> (default g.txt) and pushes it to the origin
advance() {
  local t="$BATS_TEST_TMPDIR/adv-$1" f="${2:-g.txt}"
  if [ -d "$t" ]; then git -C "$t" pull -q --ff-only; else git clone -q "$BATS_TEST_TMPDIR/$1.git" "$t" 2>/dev/null; git_identity "$t"; fi
  echo upstream >> "$t/$f"; git -C "$t" add -f "$f"; git -C "$t" commit -q -m up
  git -C "$t" push -q origin HEAD:main 2>/dev/null
}

head_of() { git -C "$1" rev-parse HEAD; }
tip_of() { git -C "$BATS_TEST_TMPDIR/$1.git" rev-parse main; }

# prompt <dir> [session]: the UserPromptSubmit hook as the harness runs it (project dir = the session's start folder)
prompt() {
  CLAUDE_PROJECT_DIR="$1" bash "$SS" hook <<<"{\"session_id\":\"${2:-s1}\",\"cwd\":\"$1\",\"hook_event_name\":\"UserPromptSubmit\"}"
}
context() { jq -r '.hookSpecificOutput.additionalContext' <<<"$output"; }
# next_window: forget when each clone was last checked
next_window() { local f; for f in "$CCXP_SYNC_STATE_DIR"/*.last; do [ -e "$f" ] && echo 0 > "$f"; done; return 0; }

@test "moved origin: the next prompt fast-forwards the session's clone, silently" {
  mk alpha; advance alpha
  run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
}

@test "origin not moved: no fetch, no merge, nothing written in the clone" {
  mk alpha
  git -C "$WS/alpha" commit -q --allow-empty -m local-only
  run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ ! -e "$WS/alpha/.git/FETCH_HEAD" ]
}

@test "rate limit: one check per window and clone, the next window syncs" {
  mk alpha; advance alpha
  run prompt "$WS/alpha"
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
  advance alpha; before=$(head_of "$WS/alpha")
  run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
  CCXP_SYNC_INTERVAL=0 run prompt "$WS/alpha"
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
}

@test "rate limit is per clone: a second clone is not held back by the first" {
  mk alpha; mk beta; advance alpha; advance beta
  run prompt "$WS/alpha"
  run prompt "$WS/beta"
  [ "$(head_of "$WS/beta")" = "$(tip_of beta)" ]
}

@test "CCXP_AUTO_SYNC=0 turns off the hook, the session start and the merge step" {
  mk alpha; advance alpha; before=$(head_of "$WS/alpha")
  git clone -q "$BATS_TEST_TMPDIR/alpha.git" "$WS/job" 2>/dev/null
  CCXP_AUTO_SYNC=0 run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  CCXP_AUTO_SYNC=0 run bash "$SS" start "$WS/alpha" s1
  [ -z "$output" ]
  cd "$WS/job"; CCXP_AUTO_SYNC=0 CLAUDE_PROJECT_DIR="$WS/alpha" run bash "$SS" merged
  [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "dirty clone: left alone, said once per session, said again to another session" {
  mk alpha; advance alpha; echo mine >> "$WS/alpha/f.txt"; before=$(head_of "$WS/alpha")
  run prompt "$WS/alpha"
  [ "$(jq -r .hookSpecificOutput.hookEventName <<<"$output")" = UserPromptSubmit ]
  [ "$(context)" = "Repo sync (CCXP_AUTO_SYNC=0 turns it off): alpha: skipped: modified or staged tracked files" ]
  next_window; run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  next_window; run prompt "$WS/alpha" s2
  [[ "$(context)" == *"modified or staged"* ]]
  [ "$(head_of "$WS/alpha")" = "$before" ]
  grep -q mine "$WS/alpha/f.txt"
  [ -z "$(git -C "$WS/alpha" stash list)" ]
}

@test "other branch: branch and HEAD stay, said once" {
  mk alpha; advance alpha
  git -C "$WS/alpha" checkout -q -b feature; before=$(head_of "$WS/alpha")
  run prompt "$WS/alpha"
  [[ "$(context)" == *"alpha: skipped: on branch feature, not main" ]]
  next_window; run prompt "$WS/alpha"
  [ -z "$output" ]
  [ "$(git -C "$WS/alpha" branch --show-current)" = feature ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "diverged: said once although the counts change" {
  mk alpha; git -C "$WS/alpha" commit -q --allow-empty -m local-only; advance alpha; before=$(head_of "$WS/alpha")
  run prompt "$WS/alpha"
  [[ "$(context)" == *"diverged from origin/main"* ]]
  advance alpha; next_window; run prompt "$WS/alpha"
  [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "index.lock present: skipped quietly, the window is not used up, the next prompt syncs" {
  mk alpha; advance alpha; before=$(head_of "$WS/alpha")
  : > "$WS/alpha/.git/index.lock"
  run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
  [ -e "$WS/alpha/.git/index.lock" ]
  mv "$WS/alpha/.git/index.lock" "$BATS_TEST_TMPDIR/old.lock"
  run prompt "$WS/alpha"
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
}

@test "two hooks at once: while another holds the clone's lock, the second does nothing" {
  mk alpha; advance alpha; before=$(head_of "$WS/alpha")
  mkdir -p "$CCXP_SYNC_STATE_DIR"
  local key; key=$(printf '%s' "$WS/alpha" | cksum | awk '{print $1}')
  echo 1 > "$CCXP_SYNC_STATE_DIR/$key.lock"
  run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "an untracked file the merge would overwrite: skipped with the reason, file untouched" {
  mk alpha; advance alpha new.txt; before=$(head_of "$WS/alpha")
  echo mine > "$WS/alpha/new.txt"
  run prompt "$WS/alpha"
  [[ "$(context)" == *"alpha: skipped: untracked or ignored files would be overwritten"* ]]
  [ "$(cat "$WS/alpha/new.txt")" = mine ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "an ignored file the merge would overwrite is kept too" {
  mk alpha; advance alpha local.cfg; before=$(head_of "$WS/alpha")
  echo local.cfg >> "$WS/alpha/.git/info/exclude"; echo mine > "$WS/alpha/local.cfg"
  run prompt "$WS/alpha"
  [[ "$(context)" == *"would be overwritten"* ]]
  [ "$(cat "$WS/alpha/local.cfg")" = mine ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "session inside a worktree: neither the worktree nor its main clone is touched, silent" {
  mk alpha
  git -C "$WS/alpha" worktree add -q -b wt "$WS/alpha-wt" 2>/dev/null
  advance alpha; main_before=$(head_of "$WS/alpha"); wt_before=$(head_of "$WS/alpha-wt")
  run prompt "$WS/alpha-wt"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run bash "$SS" start "$WS/alpha-wt" s1
  [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$main_before" ]
  [ "$(head_of "$WS/alpha-wt")" = "$wt_before" ]
}

@test "the start folder counts, not the current one: a cd into a job clone changes nothing there" {
  mk alpha; git clone -q "$BATS_TEST_TMPDIR/alpha.git" "$WS/job" 2>/dev/null
  advance alpha; job_before=$(head_of "$WS/job")
  CLAUDE_PROJECT_DIR="$WS/alpha" run bash "$SS" hook <<<"{\"session_id\":\"s1\",\"cwd\":\"$WS/job\"}"
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
  [ "$(head_of "$WS/job")" = "$job_before" ]
}

@test "the active repo of the session is synced too" {
  mk alpha; mk beta; advance beta
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid $$ --cwd "$WS/alpha"
  bash "$REPO_ROOT/_session/session.sh" active-repo beta "$WS/beta"
  run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/beta")" = "$(tip_of beta)" ]
}

@test "a repo of another profile or account is never touched, not even fetched" {
  mk foreign; advance foreign; before=$(head_of "$WS/foreign")
  run prompt "$WS/foreign"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/foreign")" = "$before" ]
  [ "$(git -C "$WS/foreign" rev-parse origin/main)" = "$before" ]
}

@test "an unreachable origin is quiet" {
  mk alpha; git -C "$WS/alpha" remote set-url origin "$BATS_TEST_TMPDIR/missing.git"
  run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "without timeout or gtimeout the sync still runs" {
  mk alpha; advance alpha
  mkdir -p "$BATS_TEST_TMPDIR/nobin"
  local t
  for t in git jq bash cat dirname env date awk grep cksum mkdir mv tail sleep basename stat ps tr sed head; do
    ln -sf "$(command -v $t)" "$BATS_TEST_TMPDIR/nobin/$t"
  done
  CLAUDE_PROJECT_DIR="$WS/alpha" PATH="$BATS_TEST_TMPDIR/nobin" run bash "$SS" hook <<<'{"session_id":"s1"}'
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
}

@test "session start says a lasting skip, and the prompt hook does not say it again" {
  mk alpha; advance alpha; echo mine >> "$WS/alpha/f.txt"
  run bash "$SS" start "$WS/alpha" s1
  [ "$output" = "alpha: skipped: modified or staged tracked files" ]
  next_window; run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "merge step: a job clone's merge syncs the session's clone at once, never the job clone" {
  mk alpha; git clone -q "$BATS_TEST_TMPDIR/alpha.git" "$WS/job" 2>/dev/null
  run prompt "$WS/alpha"
  advance alpha; job_before=$(head_of "$WS/job")
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid $$ --cwd "$WS/alpha"
  cd "$WS/job"; run bash "$SS" merged
  [ "$status" -eq 0 ]
  [[ "$output" == "alpha: synced "*"(1 commits)" ]]
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
  [ "$(head_of "$WS/job")" = "$job_before" ]
}

@test "merge step: a merge in another repo, or an unknown session, syncs nothing" {
  mk alpha; mk beta; advance alpha; before=$(head_of "$WS/alpha")
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid $$ --cwd "$WS/alpha"
  cd "$WS/beta"; run bash "$SS" merged
  [ "$status" -eq 0 ]; [ -z "$output" ]
  git clone -q "$BATS_TEST_TMPDIR/alpha.git" "$WS/job" 2>/dev/null
  cd "$WS/job"; CCXP_SESSIONS_DIR="$BATS_TEST_TMPDIR/no-sessions" run bash "$SS" merged
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "hooks.json: the sync runs on UserPromptSubmit as an async hook, so no prompt waits for it" {
  run jq -r '[.hooks.UserPromptSubmit[].hooks[] | select(.command | test("session-sync.sh\" hook$")) | .async] == [true]' "$REPO_ROOT/hooks/hooks.json"
  [ "$output" = true ]
  [ -x "$SS" ]
}

# git_shim <command>: a `git` first on PATH that runs <command> right after a fetch, as someone working in the clone would
git_shim() {
  local real; real="$(command -v git)"
  mkdir -p "$BATS_TEST_TMPDIR/shim"
  printf '#!/usr/bin/env bash\n"%s" "$@"; rc=$?\ncase " $* " in *" fetch "*) "%s" -C "%s" %s ;; esac\nexit $rc\n' \
    "$real" "$real" "$WS/alpha" "$1" > "$BATS_TEST_TMPDIR/shim/git"
  chmod +x "$BATS_TEST_TMPDIR/shim/git"
}

@test "a branch switch or detach during the fetch is never merged into" {
  mk alpha; advance alpha; before=$(head_of "$WS/alpha")
  git_shim "checkout -q -b mine"
  PATH="$BATS_TEST_TMPDIR/shim:$PATH" run prompt "$WS/alpha"
  [[ "$(context)" == *"on branch mine, not main"* ]]
  [ "$(git -C "$WS/alpha" rev-parse mine)" = "$before" ]
  git -C "$WS/alpha" checkout -q main
  git_shim "checkout -q --detach"
  next_window; PATH="$BATS_TEST_TMPDIR/shim:$PATH" run prompt "$WS/alpha"
  [[ "$(context)" == *"detached HEAD"* ]]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

@test "a git operation in progress on a clean tree is left alone" {
  local m; mk alpha; advance alpha; before=$(head_of "$WS/alpha")
  for m in CHERRY_PICK_HEAD REVERT_HEAD MERGE_HEAD BISECT_LOG; do
    echo "$before" > "$WS/alpha/.git/$m"
    next_window; run prompt "$WS/alpha" "s-$m"
    [[ "$(context)" == *"in progress"* ]]
    [ "$(head_of "$WS/alpha")" = "$before" ]
    mv "$WS/alpha/.git/$m" "$BATS_TEST_TMPDIR/$m.done"
  done
  for m in rebase-apply rebase-merge sequencer; do
    mkdir "$WS/alpha/.git/$m"
    next_window; run prompt "$WS/alpha" "s-$m"
    [[ "$(context)" == *"in progress"* ]]
    [ "$(head_of "$WS/alpha")" = "$before" ]
    mv "$WS/alpha/.git/$m" "$BATS_TEST_TMPDIR/$m.done"
  done
}

@test "an ignored folder the merge would replace is kept, with the overwrite reason" {
  mk alpha; advance alpha data; before=$(head_of "$WS/alpha")
  echo data >> "$WS/alpha/.git/info/exclude"; mkdir "$WS/alpha/data"; echo mine > "$WS/alpha/data/keep"
  run prompt "$WS/alpha"
  [[ "$(context)" == *"would be overwritten"* ]]
  [ "$(cat "$WS/alpha/data/keep")" = mine ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
}

# nobin: a PATH with no timeout or gtimeout (stock macOS)
nobin() {
  local t; mkdir -p "$BATS_TEST_TMPDIR/nobin"
  for t in bash sleep cat env pgrep; do ln -sf "$(command -v $t)" "$BATS_TEST_TMPDIR/nobin/$t"; done
}
# gone <pid|pattern check>: wait up to 5 s for the check to start failing
gone() { local i; for i in $(seq 1 50); do "$@" >/dev/null 2>&1 || return 0; sleep 0.1; done; return 1; }

@test "without timeout, a hung command and its own children are ended at the bound" {
  nobin; local start; start=$(date +%s)
  PATH="$BATS_TEST_TMPDIR/nobin" run bash -c ". '$REPO_ROOT/repo/scripts/repo-sync.sh'; rs-bounded 1 bash -c 'sleep 60 & echo \$! > \"$BATS_TEST_TMPDIR/child\"; wait'"
  [ "$status" -ne 0 ]
  [ $(( $(date +%s) - start )) -lt 20 ]
  gone kill -0 "$(cat "$BATS_TEST_TMPDIR/child")"
}

@test "the tree kill ends a process before its children, so it cannot leave with success first" {
  run bash -c ". '$REPO_ROOT/repo/scripts/repo-sync.sh'; pgrep() { [ \"\$2\" != 10 ] || echo 11; }; kill() { echo \"\$1\"; }; rs-kill-tree 10"
  [ "$output" = $'10\n11' ]
}

@test "merge step: a job that switched the active repo off still syncs the session's active repo" {
  mk alpha; mk beta; advance beta; git clone -q "$BATS_TEST_TMPDIR/beta.git" "$WS/job" 2>/dev/null
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid $$ --cwd "$WS/alpha"
  bash "$REPO_ROOT/_session/session.sh" active-repo beta "$WS/beta"
  cd "$WS/job"; CCXP_NO_ACTIVE=1 DRIVE_NO_ACTIVE=1 run bash "$SS" merged
  [[ "$output" == "beta: synced "* ]]
  [ "$(head_of "$WS/beta")" = "$(tip_of beta)" ]
}

@test "merge step: waits for a running sync instead of giving up" {
  mk alpha; git clone -q "$BATS_TEST_TMPDIR/alpha.git" "$WS/job" 2>/dev/null; advance alpha
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid $$ --cwd "$WS/alpha"
  mkdir -p "$CCXP_SYNC_STATE_DIR"
  local lock; lock="$CCXP_SYNC_STATE_DIR/$(printf '%s' "$WS/alpha" | cksum | awk '{print $1}').lock"
  echo 1 > "$lock"
  ( sleep 2; mv "$lock" "$lock.released" ) >/dev/null 2>&1 3>&- &
  cd "$WS/job"; run bash "$SS" merged
  [[ "$output" == "alpha: synced "* ]]
}

@test "the hook finds the active repo by its own session id when the process cannot be traced" {
  mk alpha; mk beta; mk gamma; advance beta; advance gamma; beta_before=$(head_of "$WS/beta")
  bash "$REPO_ROOT/_session/session.sh" register --session s1 --pid $$ --cwd "$WS/alpha"
  bash "$REPO_ROOT/_session/session.sh" active-repo beta "$WS/beta"
  CCXP_SESSION_PID=$PPID bash "$REPO_ROOT/_session/session.sh" register --session s2 --pid $PPID --cwd "$WS/alpha"
  CCXP_SESSION_PID=$PPID bash "$REPO_ROOT/_session/session.sh" active-repo gamma "$WS/gamma"
  CCXP_SESSION_PID=999999 run prompt "$WS/alpha" s2
  [ "$(head_of "$WS/gamma")" = "$(tip_of gamma)" ]
  [ "$(head_of "$WS/beta")" = "$beta_before" ]
}

@test "index.lock appearing during the fetch: quiet, and the window is free for the next prompt" {
  mk alpha; advance alpha
  git_shim "rev-parse -q --verify HEAD >/dev/null; : > \"$WS/alpha/.git/index.lock\""
  local before; before=$(head_of "$WS/alpha")
  PATH="$BATS_TEST_TMPDIR/shim:$PATH" run prompt "$WS/alpha"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(head_of "$WS/alpha")" = "$before" ]
  mv "$WS/alpha/.git/index.lock" "$BATS_TEST_TMPDIR/old.lock"
  run prompt "$WS/alpha"
  [ "$(head_of "$WS/alpha")" = "$(tip_of alpha)" ]
}

@test "without timeout, the watchdog stops soon after a quick command and never runs the caller's EXIT trap" {
  nobin
  # every `sleep` the watchdog starts adds a line; the command (real sleep) ends only once the first one runs
  local real naps="$BATS_TEST_TMPDIR/naps" traps="$BATS_TEST_TMPDIR/traps" n; real="$(command -v sleep)"
  mv "$BATS_TEST_TMPDIR/nobin/sleep" "$BATS_TEST_TMPDIR/sleep.link"
  printf '#!/usr/bin/env bash\necho nap >> "%s"\nexec "%s" "$@"\n' "$naps" "$real" > "$BATS_TEST_TMPDIR/nobin/sleep"
  chmod +x "$BATS_TEST_TMPDIR/nobin/sleep"
  PATH="$BATS_TEST_TMPDIR/nobin" run bash -c ". '$REPO_ROOT/repo/scripts/repo-sync.sh'; trap 'echo trap >> \"$traps\"' EXIT; rs-bounded 600 bash -c 'while [ ! -s \"$naps\" ]; do \"$real\" 0.05; done'"
  [ "$status" -eq 0 ]
  sleep 1.5; n=$(wc -l < "$naps")
  sleep 2.5
  [ "$(wc -l < "$naps")" -eq "$n" ]
  [ "$(wc -l < "$traps")" -eq 1 ]
}

@test "without timeout, a bound that is not a whole number of seconds does not end the command at once" {
  nobin
  local v real; real="$(command -v sleep)"
  for v in 1.5 20s 0 08 ""; do
    PATH="$BATS_TEST_TMPDIR/nobin" run bash -c ". '$REPO_ROOT/repo/scripts/repo-sync.sh'; rs-bounded '$v' bash -c '\"$real\" 1.5'"
    [ "$status" -eq 0 ]
  done
}
