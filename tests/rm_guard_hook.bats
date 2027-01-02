#!/usr/bin/env bats
# hooks/rm-guard.sh (+ rm-guard.py) -- PreToolUse(Bash) hook that denies plain
# file deletion and points the agent at agent-pairing/scripts/trash.sh.

load test_helper

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  HOOK="$REPO_ROOT/hooks/rm-guard.sh"
  unset CCXP_ALLOW_RM
  TMPDIR_TEST_DIR="$REPO_ROOT/.rm-guard-test-$$"
  # A cwd and a HOME outside any temp dir, so relative and $HOME targets count as
  # "not temp" (the sandbox HOME of test_helper.bash sits under /tmp on Linux).
  CWD=/nonexistent-home/proj
  export HOME=/nonexistent-home/me
}

teardown() { rm -rf "$TMPDIR_TEST_DIR"; }

# run_hook <command> [cwd]: feed a Bash tool call to the hook.
run_hook() {
  jq -n --arg c "$1" --arg d "${2:-$CWD}" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' | "$HOOK"
}

decision() { jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$output"; }

assert_blocked() {
  run run_hook "$1" "${2:-}"
  [ "$status" -eq 0 ] || { echo "exit $status for: $1"; return 1; }
  [ "$(decision)" = deny ] || { echo "expected deny: $1 (output: $output)"; return 1; }
}

assert_allowed() {
  run run_hook "$1" "${2:-}"
  [ "$status" -eq 0 ] || { echo "exit $status for: $1"; return 1; }
  [ -z "$output" ] || { echo "expected silence: $1 (output: $output)"; return 1; }
}

# -- blocked ---------------------------------------------------------------

@test "blocked: plain rm in its forms" {
  assert_blocked 'rm foo.txt'
  assert_blocked 'rm -rf build'
  assert_blocked 'rm -r -f -- build'
  assert_blocked '/bin/rm -rf x'
  assert_blocked '/usr/bin/rm x'
  assert_blocked 'command rm x'
  assert_blocked 'sudo rm -rf /var/x'
  assert_blocked 'sudo -u root rm x'
  assert_blocked 'env FOO=1 rm x'
  assert_blocked 'FOO=1 rm x'
  assert_blocked 'nohup rm -rf x &'
  assert_blocked 'time rm x'
  assert_blocked 'timeout 5 rm x'
  assert_blocked '\rm x'
  assert_blocked '"rm" x'
  assert_blocked 'r""m x'
  assert_blocked 'unlink foo'
  assert_blocked 'rm -rf "$HOME/x"'
  assert_blocked 'rm -rf ~/x'
}

@test "blocked: rm behind separators, groups and substitutions" {
  assert_blocked 'true; rm a'
  assert_blocked 'make && rm -rf out'
  assert_blocked 'false || rm a'
  assert_blocked 'ls | rm a'
  assert_blocked 'cd x && rm -rf y'
  assert_blocked '(rm x)'
  assert_blocked '{ rm x; }'
  assert_blocked 'if true; then rm x; fi'
  assert_blocked 'while true; do rm x; done'
  assert_blocked 'echo $(rm a)'
  assert_blocked 'echo "$(rm a)"'
  assert_blocked 'echo `rm a`'
  assert_blocked 'diff <(rm a) b'
  assert_blocked 'x=$(rm a)'
  assert_blocked 'ls || rm x'
}

@test "blocked: shells, eval, trap and heredocs that run rm" {
  assert_blocked 'bash -c "rm -rf x"'
  assert_blocked "sh -c 'echo hi; rm x'"
  assert_blocked 'bash -lc "rm x"'
  assert_blocked 'zsh -c "rm x"'
  assert_blocked 'bash -c "rm -rf $UNKNOWN_VAR"'
  assert_blocked "eval 'rm x'"
  assert_blocked "trap 'rm -rf \"\$d\"' EXIT"
  assert_blocked 'echo "rm x" | bash'
  assert_blocked "bash <<'EOF'
rm -rf x
EOF"
  assert_blocked "sudo bash -c 'rm -rf /opt/x'"
}

@test "blocked: find -delete, find -exec rm, xargs rm" {
  assert_blocked 'find . -name "*.o" -delete'
  assert_blocked 'find ~/proj -name x -exec rm {} \;'
  assert_blocked 'find . -type f -exec rm -f {} +'
  assert_blocked 'find . -exec sudo rm {} \;'
  assert_blocked "find . -exec sh -c 'rm \"\$1\"' _ {} \\;"
  assert_blocked 'ls | xargs rm'
  assert_blocked 'ls | xargs -0 -n1 rm -f'
  assert_blocked 'ls | xargs -I {} rm {}'
  assert_blocked 'find /tmp/x -name y | xargs rm'   # stdin targets cannot be proven temp
  assert_blocked 'ls | xargs -I{} rm {}'            # attached option, no space
  assert_blocked 'ls | xargs -0 -I{} /bin/rm {}'
  assert_blocked "git commit -m \"\$(cat <<'EOF'
fix: don't touch x
EOF
)\" && rm -rf ~/x"                                  # apostrophe in a heredoc body inside \$( )
}

@test "blocked: targets that are not provably temp" {
  assert_blocked 'rm -rf $UNKNOWN'
  assert_blocked 'rm -rf "$(cat list)"'
  assert_blocked 'for f in a b; do rm "$f"; done'
  assert_blocked 'rm -rf /tmp/../etc'
  assert_blocked 'rm -rf /tmp'                 # the temp root itself is not a target
  assert_blocked 'rm -rf /tmp/'
  assert_blocked 'rm -rf /tmp/{a,../etc}'      # brace expansion escapes the prefix
  assert_blocked 'rm -rf /tmp/.*'              # .* can match ..
  assert_blocked 'rm /tmp/ok /etc/bad'         # one bad target blocks the call
  assert_blocked 'rm x; rm /tmp/y'
  assert_blocked 'x=$(echo /tmp); rm $x/y'
  assert_blocked 'cd /tmp/x || cd ~/p; rm foo' /tmp
  assert_blocked 'cd /tmp/x && (cd /etc; rm y)' /tmp
  assert_blocked 'rm foo' /Users
}

@test "blocked: a symlink inside /tmp does not launder a target" {
  ln -s /etc "$BATS_TEST_TMPDIR/escape"
  assert_blocked "rm -rf $BATS_TEST_TMPDIR/escape/"
  assert_blocked "rm $BATS_TEST_TMPDIR/escape/../x" /Users
}

# -- allowed ---------------------------------------------------------------

@test "allowed: other tools whose name contains rm / delete" {
  assert_allowed 'git rm foo'
  assert_allowed 'git rm -rf dir'
  assert_allowed 'docker rm c1'
  assert_allowed 'docker rm -f $(docker ps -aq)'
  assert_allowed 'kubectl delete pod x'
  assert_allowed 'npm rm lodash'
  assert_allowed 'pnpm remove x'
  assert_allowed 'rmdir emptydir'
  assert_allowed 'git branch -d topic'
}

@test "allowed: the word rm as data" {
  assert_allowed 'echo rm -rf x'
  assert_allowed 'echo "rm -rf /"'
  assert_allowed 'printf "%s\n" "do not rm this"'
  assert_allowed 'grep rm file'
  assert_allowed 'grep -rn "rm -rf" .'
  assert_allowed "git commit -m 'rm the old file; rm -rf x'"
  assert_allowed 'git commit -m "$(cat <<EOF
fix: rm old stuff
rm -rf x
EOF
)"'
  assert_allowed 'cat <<EOF
rm -rf x
EOF'
  assert_allowed 'echo hi > /tmp/rm'
  assert_allowed 'ls | grep rm'
  assert_allowed 'command -v rm'
  assert_allowed 'which rm'
  assert_allowed 'ssh host rm x'
  assert_allowed 'bash script.sh'
  assert_allowed '# rm -rf x'
  assert_allowed 'alias rm=trash'
}

@test "allowed: rm with no target, plain commands" {
  assert_allowed 'rm'
  assert_allowed 'rm -rf'
  assert_allowed 'git status && git push'
  assert_allowed 'echo $(date)'
  assert_allowed 'cd /tmp/x && (cd /etc; ls) && rm y'
}

@test "allowed: every target under /tmp, /private/tmp or TMPDIR" {
  assert_allowed 'rm -rf /tmp/foo'
  assert_allowed 'rm -f /private/tmp/foo/bar'
  assert_allowed 'rm -rf /tmp/*'
  assert_allowed 'rm -rf "/tmp/x y"'
  assert_allowed 'rm -rf /tmp/a /tmp/b'
  assert_allowed 'unlink /tmp/f'
  assert_allowed 'sudo rm -rf /tmp/x'
  assert_allowed 'bash -c "rm -rf /tmp/x"'
  assert_allowed 'find /tmp/x -name "*.o" -delete'
  assert_allowed 'find /tmp/x -exec rm {} \;'
  assert_allowed 'find /tmp/x -exec rm -f {} +'
  assert_allowed 'rm foo' /tmp/work
  assert_allowed 'rm -rf sub' /private/tmp/work
  assert_allowed 'find . -delete' /tmp/work
}

@test "allowed: temp paths held in variables, cd, TMPDIR and mktemp" {
  assert_allowed 'TARGET="/tmp/T1-x-target"
rm -rf "$TARGET"'
  assert_allowed 'TARGET=/tmp/T1; rm -rf "$TARGET" && git clone a "$TARGET"'
  assert_allowed 'export D=/tmp/x; rm -rf $D'
  assert_allowed 'cd /tmp/work && rm -rf sub'
  assert_allowed 'cd /tmp/work && rm -f a b'
  assert_allowed 'd=$(mktemp -d); rm -rf "$d"'
  assert_allowed 'd="$(mktemp -d)"; rm -rf "$d/sub"'
  assert_allowed 'd=$(mktemp -d /tmp/x.XXXXXX); rm -rf "$d"'
  assert_allowed 'tmp=$(mktemp); trap '"'"'rm -f "$tmp"'"'"' EXIT'
  assert_allowed "d=\$(mktemp -d); trap 'rm -rf \"\$d\"' EXIT"
}

@test "TMPDIR is honored (a dir outside /tmp)" {
  local d="$TMPDIR_TEST_DIR"
  mkdir -p "$d"
  case "$(cd -P "$d" && pwd -P)" in /tmp/*|/private/tmp/*) skip "checkout lives under /tmp; cannot build a non-temp TMPDIR" ;; esac
  TMPDIR="$d" assert_allowed 'rm -rf $TMPDIR/x'
  TMPDIR="$d" assert_allowed 'rm -rf "${TMPDIR:-/tmp}/taskid-remote.$$"'
  TMPDIR="$d" assert_allowed "rm -rf $d/y"
  TMPDIR="$d" assert_blocked 'rm -rf $TMPDIR'
  assert_blocked "rm -rf $d/y"
}

@test "a TMPDIR of / or HOME or above does not disable the guard" {
  TMPDIR=/ assert_blocked 'rm -rf /etc/x'
  TMPDIR=/ assert_blocked 'rm -rf /Users/x/y'
  HOME=/nonexistent-home/me TMPDIR=/nonexistent-home assert_blocked 'rm -rf /nonexistent-home/me/x'
  HOME=/nonexistent-home/me TMPDIR=/nonexistent-home/me assert_blocked 'rm -rf /nonexistent-home/me/x'
}

# -- decision output --------------------------------------------------------

@test "deny output: JSON permissionDecision with the trash.sh path and an exit 0" {
  run run_hook 'rm -rf build'
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.hookEventName <<<"$output")" = PreToolUse ]
  [ "$(decision)" = deny ]
  reason="$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")"
  [[ "$reason" == *"$REPO_ROOT/agent-pairing/scripts/trash.sh"* ]]
  [[ "$reason" == *"list what you moved"* ]]
  [[ "$reason" == *"/tmp"* ]]
  [[ "$reason" == *"CCXP_ALLOW_RM=1"* ]]
  [[ "$reason" == *"rm -rf build"* ]]
  [ -f "$REPO_ROOT/agent-pairing/scripts/trash.sh" ]
}

@test "deny output: trash.sh missing -> falls back to mv into ~/.Trash" {
  d="$BATS_TEST_TMPDIR/plug"; mkdir -p "$d/hooks"
  cp "$REPO_ROOT"/hooks/rm-guard.* "$d/hooks/"
  run bash -c "jq -n '{tool_name:\"Bash\",tool_input:{command:\"rm x\"},cwd:\"/nonexistent-home\"}' | '$d/hooks/rm-guard.sh'"
  [ "$status" -eq 0 ]
  [ "$(decision)" = deny ]
  [[ "$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")" == *"~/.Trash"* ]]
}

@test "a deny blocks nothing but still names every offender once (first three)" {
  run run_hook 'rm a; rm b; rm c; rm d'
  reason="$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")"
  [[ "$reason" == *"rm a"* && "$reason" == *"rm c"* && "$reason" != *"rm d"* ]]
}

# -- escape hatch and fail-open ----------------------------------------------

@test "escape hatch: CCXP_ALLOW_RM=1 lets rm through" {
  CCXP_ALLOW_RM=1 run run_hook 'rm -rf build'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "escape hatch: only the exact value 1 counts" {
  CCXP_ALLOW_RM=0 assert_blocked 'rm -rf build'
  CCXP_ALLOW_RM=yes assert_blocked 'rm -rf build'
}

@test "escape hatch: an inline CCXP_ALLOW_RM=1 in the command does not count" {
  assert_blocked 'CCXP_ALLOW_RM=1 rm -rf build'
}

@test "non-Bash tool_name and empty command: no opinion" {
  run bash -c "echo '{\"tool_name\":\"Edit\",\"tool_input\":{\"command\":\"rm x\"}}' | '$HOOK'"
  [ "$status" -eq 0 ]; [ -z "$output" ]
  assert_allowed ''
  assert_allowed '   '
}

@test "fail open: unparsable command is allowed and logged on stderr" {
  for bad in 'rm "unterminated' "rm 'unterminated" 'rm $(unterminated'; do
    BAD="$bad" run bash -c "jq -n --arg c \"\$BAD\" '{tool_name:\"Bash\",tool_input:{command:\$c},cwd:\"/x\"}' | '$HOOK' 2>$BATS_TEST_TMPDIR/err"
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    grep -q '^rm-guard: could not analyze' "$BATS_TEST_TMPDIR/err"
  done
}

@test "fail open: invalid JSON on stdin" {
  run bash -c "echo 'not json' | '$HOOK' 2>$BATS_TEST_TMPDIR/err"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -q '^rm-guard:' "$BATS_TEST_TMPDIR/err"
}

@test "fail open: analyzer crash (non-zero exit) is allowed and logged" {
  d="$BATS_TEST_TMPDIR/broken"; mkdir -p "$d"
  cp "$HOOK" "$d/rm-guard.sh"
  printf 'import sys\nsys.exit(3)\n' > "$d/rm-guard.py"
  run bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm x\"}}' | '$d/rm-guard.sh' 2>$BATS_TEST_TMPDIR/err"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -q '^rm-guard: analyzer exited 3' "$BATS_TEST_TMPDIR/err"
}

@test "fail open: no python3 on PATH" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  for t in dirname cat; do ln -sf "$(command -v $t)" "$BATS_TEST_TMPDIR/bin/$t"; done
  run bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm x\"}}' | PATH='$BATS_TEST_TMPDIR/bin' '$BASH' '$HOOK' 2>$BATS_TEST_TMPDIR/err"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -q 'python3 not found' "$BATS_TEST_TMPDIR/err"
}

# -- registration -------------------------------------------------------------

@test "a delete piped to a shell is still seen when the pipe ends its line" {
  run bash -c "jq -n --arg c \$'echo rm -rf /opt/x |\\nsh' '{tool_name:\"Bash\",tool_input:{command:\$c},cwd:\"/nonexistent-home\"}' | '$HOOK'"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"permissionDecision": "deny"'* ]]
}

@test "hooks.json registers rm-guard.sh on the Bash matcher; scripts are executable" {
  run jq -r '[.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[].command] | .[]' "$REPO_ROOT/hooks/hooks.json"
  [ "$status" -eq 0 ]
  [[ "$output" == *'"${CLAUDE_PLUGIN_ROOT}/hooks/rm-guard.sh"'* ]]
  [ -x "$REPO_ROOT/hooks/rm-guard.sh" ]
}

@test "hooks.json: the Bash command runs the hook from a root with a space" {
  d="$BATS_TEST_TMPDIR/plug in"; mkdir -p "$d/hooks"
  cp "$REPO_ROOT"/hooks/rm-guard.* "$d/hooks/"
  cmd="$(jq -r '.hooks.PreToolUse[] | select(.matcher == "Bash") | .hooks[0].command' "$REPO_ROOT/hooks/hooks.json")"
  run env CLAUDE_PLUGIN_ROOT="$d" sh -c "printf '%s' '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm -rf build\"},\"cwd\":\"/nonexistent-home\"}' | $cmd"
  [ "$status" -eq 0 ]
  [ "$(decision)" = deny ]
}

# -- the plugin's own docs/skills ---------------------------------------------

@test "audit: drive's cross-repo clone snippet passes (explicit rm -rf of a /tmp clone)" {
  assert_allowed 'TARGET="/tmp/T20260101-000000-slug-target"
rm -rf "$TARGET"          # idempotent: kill any leftover from a prior crashed run'
  assert_allowed 'rm -rf /tmp/T20260101-000000-slug-target'
}

@test "audit: autopilot's dispatch clone lives under /tmp, so removing it passes" {
  grep -q "/tmp/autopilot-clone-" "$REPO_ROOT/autopilot/scripts/autopilot-state.sh"
  assert_allowed 'rm -rf /tmp/autopilot-clone-myrepo-abc123'
}

# -- a cd that may fail or not run (T20261230-407320) -------------------------
# Every delete below names a relative path, and the cwd is not a temp dir: if the cd
# does not happen, the files of the current folder are removed.

@test "cd: a failing cd before ; or a new line does not make a delete temp" {
  local gone="$BATS_TEST_TMPDIR/gone"
  assert_blocked "cd $gone; rm -rf data"
  assert_blocked "cd $gone
rm -rf data"
  assert_blocked "cd $gone 2>/dev/null; rm -rf *"
  assert_blocked "cd $gone || true; rm -rf data"
  assert_blocked "cd $gone || echo missing; rm -rf data"
  assert_blocked "cd $gone && ls; rm -rf data"
  assert_blocked "cd $gone; find . -delete"
  assert_blocked "cd $gone; cd sub; rm -rf data"
  assert_blocked "(cd $gone; rm -rf data)"
  assert_blocked "bash -c 'cd $gone; rm -rf data'"
}

@test "cd: a cd that may not run does not make a delete temp, even to a folder that exists" {
  local here="$BATS_TEST_TMPDIR/here"; mkdir -p "$here"
  assert_blocked "false && cd $here; rm -rf data"
  assert_blocked "git fetch && cd $here; rm -rf data"
  assert_blocked "if [ -n \"\$X\" ]; then cd $here; fi; rm -rf data"
  assert_blocked "if x; then
  cd $here
fi
rm -rf data"
  assert_blocked "if x; then cd $here; else rm -rf data; fi"
  assert_blocked "while x; do cd $here; done; rm -rf data"
  assert_blocked "for d in a b; do cd $here; done; rm -rf data"
  assert_blocked "case \$x in a) cd $here ;; esac; rm -rf data"
  assert_blocked "case \$x in a) cd $here ;; b) rm -rf data ;; esac"
  assert_blocked "f() { cd $here; }; rm -rf data"
  assert_blocked "x || { cd $here; }; rm -rf data"
  assert_blocked "x && { cd $here; }; rm -rf data"
  assert_blocked "true || cd $here; rm -rf data"
}

@test "cd: an earlier command of the same line takes the folder away again" {
  local here="$BATS_TEST_TMPDIR/here"; mkdir -p "$here"
  assert_blocked "rm -rf $here; cd $here; rm -rf data"
  assert_blocked "mv $here $here.old; cd $here; rm -rf data"
  assert_blocked "rm -rf $BATS_TEST_TMPDIR; cd $here; rm -rf data"
  assert_blocked "git clone https://x.example/r $BATS_TEST_TMPDIR/clone; cd $BATS_TEST_TMPDIR/clone; rm -rf .git"
  assert_blocked "set -e; set +e; cd $BATS_TEST_TMPDIR/gone; rm -rf data"
  assert_blocked "set -e; cd $BATS_TEST_TMPDIR/gone && ls; rm -rf data"
}

@test "cd: a function's body counts, for it may be called" {
  local here="$BATS_TEST_TMPDIR/here"; mkdir -p "$here"
  assert_blocked "cd $here
back() { cd /nonexistent-home/x; }
back
rm -rf build"
  assert_blocked "D=$here
init() { D=/nonexistent-home/x; }
init
rm -rf \"\$D/build\""
}

@test "cd: an exit that does not leave the shell is no way out" {
  local gone="$BATS_TEST_TMPDIR/gone"
  assert_blocked "cd $gone || { if false; then exit 1; fi; }; rm -rf data"
  assert_blocked "cd $gone || { for x in; do exit 1; done; }; rm -rf data"
  assert_blocked "cd $gone || { (echo a; exit 1); }; rm -rf data"
  assert_blocked "cd $gone || { echo no; exit 1; } 2>&1 | tee log; rm -rf data"
  assert_blocked "cd $gone || return; rm -rf data"
  assert_blocked "cd $gone || continue; rm -rf data"
  assert_blocked "! cd $gone && rm -rf data"
  assert_blocked "set -e; { cd $gone; rm -rf data; } || echo failed"
  assert_blocked "set -e; (cd $gone; rm -rf data) || echo failed"
  assert_blocked "if ! cd $gone; then echo no; fi; rm -rf data"
  assert_blocked "if ! cd $gone; then echo no && exit 1; fi; rm -rf data"
  assert_blocked "if cd $gone; then exit 1; fi; rm -rf data"
  assert_blocked "if ! cd $gone; then echo no; elif x; then exit 1; fi; rm -rf data"
}

@test "cd: a shift written as for(( ((, if(( or \$[ ]) starts no heredoc (T20261230-407320)" {
  assert_blocked "for((i=0;i<1<<n;i++)); do :; done
rm -rf data"
  assert_blocked "if((1<<n)); then :; fi
rm -rf data"
  assert_blocked "echo \$[1<<n]
rm -rf data"
}

@test "cd: ordinary ways to make and enter a scratch folder stay allowed" {
  local here="$BATS_TEST_TMPDIR/here" new="$BATS_TEST_TMPDIR/new"; mkdir -p "$here"
  assert_allowed "rm -rf $here; mkdir -p $here/sub; cd $here; rm -rf out"
  assert_allowed "rm -rf $here && mkdir -p $here/sub
cd $here
rm -rf out"
  assert_allowed "mkdir -p $new/{src,test}
cd $new
rm -rf out"
  assert_allowed "mkdir -p $new/{src,test}; cd $new/src; rm -rf out"
  assert_allowed "d=\$(mktemp -d)
mkdir \$d/a
cd \$d/a
rm -rf x"
  assert_allowed "if ! cd $new; then exit 1; fi
rm -rf out"
  assert_allowed "if ! cd $new; then echo no >&2; exit 1; fi; rm -rf out"
  assert_allowed "if cd $new; then :; else exit 1; fi; rm -rf out"
  assert_allowed "{ cd $new; } && rm -rf out"
  assert_allowed "(mkdir $new); cd $new; rm -rf out"
  assert_allowed "[ -d $new ] || mkdir $new; cd $new; rm -rf out"
  assert_allowed "test -d $new || mkdir $new; cd $new; rm -rf out"
}

@test "cd: a branch or an arm that leaves only its loop or function keeps its cd" {
  local here="$BATS_TEST_TMPDIR/here" w=/nonexistent-home/w; mkdir -p "$here"
  assert_blocked "cd $here; for d in a b; do if x; then cd $w; break; fi; done; rm -rf build"
  assert_blocked "cd $here; for d in a b; do if x; then cd $w; continue; fi; done; rm -rf build"
  assert_blocked "cd $here; f() { if x; then cd $w; return; fi; }; f; rm -rf build"
  assert_blocked "cd $here; for d in a; do x || { cd $w; break; }; done; rm -rf build"
  assert_blocked "cd $here; for a in 1 2; do case \$a in 1) cd $w ;; 2) rm -rf build ;; esac; done"
  assert_blocked "cd $here; for a in 1 2; do if x; then cd $w; else rm -rf build; fi; done"
}

@test "cd: more ordinary ways to be sure of a folder stay allowed" {
  local here="$BATS_TEST_TMPDIR/here" new="$BATS_TEST_TMPDIR/new"; mkdir -p "$here/hooks"
  assert_allowed "rm -f $here/*
cd $here/hooks
rm -rf out"
  assert_allowed "mkdir $new $new/sub; cd $new/sub; rm -rf out"
  assert_allowed "[[ -d $new ]] || mkdir $new; cd $new; rm -rf out"
  assert_allowed "for d in a; do if ! cd $new; then continue; fi; rm -rf out; done"
  assert_allowed "for a in x y; do case \$a in x) cd /nonexistent-home/w; exit;; *) rm -rf $new;; esac; done" "$here"
  assert_allowed "for a in x y; do case \$a in x) cd /nonexistent-home/w; exit;; *) rm -rf out;; esac; done" "$here"
  assert_allowed "((cd $here && ls) | wc -l)
cat <<EOF
rm -rf data
EOF"
}

@test "cd: a folder is not sure when something on the line can still take or skip it" {
  local new="$BATS_TEST_TMPDIR/new"
  assert_blocked "mkdir -p $new/a/b; rm -rf $new/*; cd $new/a/b; rm -rf out"
  assert_blocked "[ -d $new -o -n \"\$X\" ] || mkdir $new; cd $new; rm -rf out"
  assert_blocked "if [ -n \"\$A\" ] && [ ! -d $new ]; then mkdir $new; fi; cd $new; rm -rf out"
  assert_blocked "die() { [ -n \"\$K\" ] && return 0; exit 1; }; cd $new || die; rm -rf out"
  assert_blocked "cd $new || die; rm -rf out"
  local w=/nonexistent-home/w
  assert_blocked "cd $BATS_TEST_TMPDIR || exit 1; for d in a b; do case \$d in a) cd $w; continue ;; b) rm -rf build ;; esac; done"
  assert_blocked "cd $BATS_TEST_TMPDIR || exit 1; for d in a b; do case \$d in a) cd $w ;; q) exit 1 ;; b) rm -rf build ;; esac; done"
  assert_blocked "cd $BATS_TEST_TMPDIR || exit 1; for d in a b; do case \$d in a) cd $w; continue ;; esac; rm -rf build; done"
  assert_blocked "cd $BATS_TEST_TMPDIR || exit 1; for d in a b; do if x; then cd $w; continue; fi; rm -rf build; done"
  assert_blocked "cd $BATS_TEST_TMPDIR || exit 1; for d in a b; do x || { cd $w; continue; }; rm -rf build; done"
  assert_allowed "for d in a; do cd $new || { echo no; continue; }; rm -rf out; done"
  assert_blocked "cd $BATS_TEST_TMPDIR || exit 1; for d in a b; do cd $w || { echo no; cd /tmp; continue; }; rm -rf build; done"
  assert_blocked "cd $w || { echo no; cd /tmp; }; rm -rf build" "$BATS_TEST_TMPDIR"  mkdir -p "$BATS_TEST_TMPDIR/work/sub"
  assert_blocked "rm -rf $BATS_TEST_TMPDIR/wor?/*; cd $BATS_TEST_TMPDIR/work/sub; rm -rf build"
  assert_blocked "rm -rf $BATS_TEST_TMPDIR/w[o]rk; cd $BATS_TEST_TMPDIR/work/sub; rm -rf build"
}

@test "cd: many uncertain cds do not make the guard slow" {
  local cmd="" i
  for i in $(seq 1 40); do cmd+="cd sub$i"$'\n'; done
  cmd+="rm -rf data"
  local start=$SECONDS
  assert_blocked "$cmd"
  [ $((SECONDS - start)) -lt 5 ]
}

@test "cd: the refusal says what to write instead" {
  run run_hook "cd $BATS_TEST_TMPDIR/gone; rm -rf data"
  [ "$(decision)" = deny ]
  reason="$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")"
  [[ "$reason" == *'cd <dir> && rm'* ]] || { echo "$reason"; return 1; }
  run run_hook 'rm -rf build'
  [[ "$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")" != *'cd <dir> && rm'* ]]
}

@test "a shift inside (( )) starts no heredoc that would hide the next delete (T20261230-407320)" {
  assert_blocked "((x = 1<<n))
rm -rf data"
  assert_blocked "for ((i = 0; i < (1<<n); i++)); do echo; done
rm -rf data"
  assert_allowed "((x <<= 2))
cat <<EOF
rm -rf data
EOF"
}

@test "a heredoc with a number as its end word is a heredoc; a shift in a subscript is not (T20261231-333234)" {
  assert_blocked "cat <<1
'
1
rm -rf data
# '"
  assert_blocked "a[1<<3]=x
rm -rf data"
  assert_allowed "cat <<3
rm -rf data
3"
}

@test "cd: ordinary work stays allowed" {
  local here="$BATS_TEST_TMPDIR/here" gone="$BATS_TEST_TMPDIR/gone"; mkdir -p "$here"
  assert_allowed "cd $gone && rm -rf data"
  assert_allowed "cd $gone && ls && rm -rf data"
  assert_allowed "cd $here; rm -rf data"
  assert_allowed "cd $here
rm -rf data"
  assert_allowed "cd $here && make; rm -rf data"
  assert_allowed "cd $gone || exit 1; rm -rf data"
  assert_allowed "f() { cd $gone || return; rm -rf data; }; f"
  assert_allowed "for d in a; do cd $gone || continue; rm -rf data; done"
  assert_allowed "cd $gone || { echo 'no dir' >&2; exit 1; }; rm -rf data"
  assert_allowed "set -e
cd $gone
rm -rf data"
  assert_allowed "set -euo pipefail; cd $gone; rm -rf data"
  assert_allowed "set -o errexit; cd $gone; rm -rf data"
  assert_allowed "mkdir -p $gone && cd $gone; rm -rf data"
  assert_allowed "mkdir -p $gone
cd $gone
rm -rf data"
  assert_allowed "rm -rf $gone && mkdir -p $gone && cd $gone; rm -rf data"
  assert_allowed "d=\$(mktemp -d); cd \"\$d\"; rm -rf data"
  assert_allowed "d=\$(mktemp -d) && cd \"\$d\" && git init -q; rm -rf data"
  assert_allowed "cd $gone; rm -rf $gone/data"
  assert_allowed "if cd $gone; then rm -rf data; fi"
  assert_allowed "if x; then cd $here; rm -rf data; fi"
  assert_allowed "for f in a b; do (cd $gone && rm -rf data); done"
  assert_allowed "(cd $gone && rm -rf data)"
  assert_allowed "bash -c 'cd $gone && rm -rf data'"
  assert_allowed "cd $gone; rm -rf data" "$here"
  assert_allowed "if x; then cd $here; fi; rm -rf data" "$here"
}

# -- T20261231-959746: nothing is removed that was not named -------------------

GONE=/tmp/ccxp-guard-no-such-folder

@test "blocked: a variable set to a temp folder on only one way through" {
  assert_blocked 'd=~/real; if x; then d=/tmp/y; fi; rm -rf "$d"'
  assert_blocked 'd=~/real; if x; then :; else d=/tmp/y; fi; rm -rf "$d"'
  assert_blocked 'd=~/real; case $z in a) d=/tmp/y;; esac; rm -rf "$d"'
  assert_blocked 'd=~/real; for i in $z; do d=/tmp/y; done; rm -rf "$d"'
  assert_blocked 'd=~/real; while x; do d=/tmp/y; done; rm -rf "$d"'
  assert_blocked 'd=~/real; f() { d=/tmp/y; }; rm -rf "$d"'
  assert_blocked 'd=~/real; false && d=/tmp/y; rm -rf "$d"'
  assert_blocked 'd=~/real; x && d=$(mktemp -d); rm -rf "$d"'
  assert_blocked 'd=~/real; false && { d=/tmp/y; }; rm -rf "$d"'
  assert_blocked 'if x; then d=/tmp/y; fi; rm -rf "$d/sub"'
  assert_blocked 'x && d=/tmp/y; rm -rf "$d"/*'
  assert_blocked 'd=/tmp/a; for d in ~/x ~/y; do rm -rf "$d"; done'
  assert_blocked 'd=/tmp/a; while x; do rm -rf "$d"; d=~/real; done'
}

@test "blocked: a cd or a variable in a function counts where it is called" {
  assert_blocked 'go() { cd ~/repo; }; cd /tmp; go; rm -rf data'
  assert_blocked 'go() { cd ~/repo; }; cd /tmp && go; rm -rf data'
  assert_blocked 'function go { cd ~/repo; }; cd /tmp; go; rm -rf data'
  assert_blocked 'function go() { cd ~/repo; }; cd /tmp; go; rm -rf data'
  assert_blocked 'go() { cd ~/repo; }; f() { go; }; cd /tmp; f; rm -rf data'
  assert_blocked 'go() { cd ~/repo; }; cd /tmp; if go; then rm -rf data; fi'
  assert_blocked 'go() { d=~/real; }; d=/tmp/a; go; rm -rf "$d"'
  assert_blocked 'f() { f; f; f; f; f; f; f; f; f; f; }; f; rm -rf x'
  assert_blocked 'if false; then rm() { :; }; fi; rm -rf ~/x'
}

@test "blocked: a mktemp that may fail, or makes no folder" {
  assert_blocked "d=\$(mktemp -d $GONE/x.XXXXXX); cd \"\$d\"; rm -rf data"
  assert_blocked "d=\$(mktemp -d $GONE/x.XXXXXX); rm -rf \"\$d/sub\""
  assert_blocked "d=\$(mktemp -d -p $GONE); cd \"\$d\" && rm -rf data"
  assert_blocked "export d=\$(mktemp -d $GONE/x.XXXXXX) && cd \"\$d\" && rm -rf data"
  assert_blocked "d=\$(mktemp -d $GONE/x.XXXXXX) || true; cd \"\$d\" && rm -rf data"
  assert_blocked 'f=$(mktemp); cd "$f"; rm -rf data'
  assert_blocked 'd=$(mktemp -u -d); cd "$d"; rm -rf data'
}

@test "allowed: ten everyday deletes in temp folders, and their like" {
  assert_allowed 'rm -rf /tmp/build'
  assert_allowed 'd=$(mktemp -d); touch "$d/a"; rm -rf "$d"'
  assert_allowed 'd=$(mktemp -d) && cp x "$d" && rm -rf "$d"'
  assert_allowed 'cd /tmp && rm -rf node_modules dist'
  assert_allowed 'd=$(mktemp -d "${TMPDIR:-/tmp}/job.XXXXXX"); cd "$d" && rm -rf out'
  assert_allowed "d=\$(mktemp -d); trap 'rm -rf \"\$d\"' EXIT; make"
  assert_allowed 'if [ -d /tmp/old ]; then rm -rf /tmp/old; fi'
  assert_allowed 'set -e; d=$(mktemp -d); cd "$d"; rm -rf data'
  assert_allowed 'for i in 1 2 3; do d=$(mktemp -d); cp x "$d"; rm -rf "$d"; done'
  assert_allowed 'find /tmp/cache -name "*.pyc" -delete'
  assert_allowed 'cd /nonexistent-home/proj && d=$(mktemp -d) && make; rm -rf "$d"'
  assert_allowed 'if x; then o=/tmp/a; else o=/tmp/b; fi; rm -rf "$o/cache"'
  assert_allowed 'case $z in a) o=/tmp/a;; *) o=/tmp/b;; esac; rm -rf "$o/cache"'
  assert_allowed 'd=""; [ -f z ] && d=/tmp/a; rm -rf "$d"'
  assert_allowed 'setup() { d=$(mktemp -d); }; setup; rm -rf "$d"'
  assert_allowed 'd=$(mktemp -d) || exit 1; cd "$d" || exit 1; rm -rf data'
  assert_allowed "d=\$(mktemp -d $GONE/x.XXXXXX) && cd \"\$d\" && rm -rf data"
}

@test "blocked: a command held in a variable, and a function that never ran" {
  assert_blocked 'SUDO=; if [ "$(id -u)" != 0 ]; then SUDO=sudo; fi; $SUDO rm -rf /opt/app'
  assert_blocked 'x && c=rm; $c -rf ~/x'
  assert_blocked 'if x; then R="rm -rf $HOME/x"; fi; eval "$R"'
  assert_blocked 'go() { cd /tmp; }; go() { :; }; rm -rf x'
  assert_blocked 'if c; then go() { cd /tmp; }; fi; go; rm -rf x'
  assert_blocked 'go() { cd /tmp; }; bash -c "go; rm -rf x"'
  assert_blocked 'go() { cd /tmp; }; unset -f go; go; rm -rf x'
  assert_blocked 'go() { cd /tmp; } | cat; go; rm -rf x'
  assert_blocked 'if c; then f() { d=/tmp/a; }; fi; d=~/x; f && rm -rf "$d"'
  assert_blocked '( false ) && d=/tmp/a; rm -rf "$d/"*'
  assert_blocked '{ false; } && d=/tmp/a; rm -rf "$d/"*'
  assert_blocked "d=\$(mktemp -dp $GONE); rm -rf \"\$d/\"*"
  assert_blocked "d=\$(mktemp -d -p$GONE); rm -rf \"\$d/\"*"
  assert_blocked "d=\$(mktemp -d $GONE/x.XXXX) || true && rm -rf \"\$d/\""
  assert_blocked 'd=""; [ -f z ] && d=/tmp/a; cd $d; rm -rf data'
}

@test "allowed: temp names from a function, a flag that may be empty, a counter" {
  assert_allowed 'init() { T=/tmp/w; }; init; rm -rf "$T/out"'
  assert_allowed 'setup() { S=$(mktemp -d); }; setup; rm -rf "$S/x"'
  assert_allowed 'V=; if [ -n "$X" ]; then V=-v; fi; rm -rf $V /tmp/build'
  assert_allowed 'n=0; while [ $n -lt 3 ]; do rm -rf /tmp/n$n; n=$((n+1)); done'
}

@test "blocked: a local stays in its function; set +e in a function reaches the caller" {
  assert_blocked 'd=~/real; f() { local d=/tmp/a; }; f; rm -rf "$d"'
  assert_blocked "set -e; go() { set +e; }; go; cd $GONE; rm -rf data"
  assert_blocked 'd=~/real; x && d=/tmp/a; bash -c "rm -rf $d"'
}

@test "allowed: a function's local, both arms of an if, loop variables built on each other" {
  assert_allowed 'say() { local f="$1"; echo "$f"; }; f=$(mktemp); say hi; rm -f "$f"'
  assert_allowed 'set -e; if [ -n "$CI" ]; then d=/tmp/a; else d=/tmp/b; fi; mkdir -p "$d"; cd "$d"; rm -rf data'
  assert_allowed 'for f in a b; do d=/tmp/x; o=$d/out; done; rm -rf "$o"'
  assert_allowed 'o=""; [ -n "$F" ] && o=-L; find $o /tmp/cache -type f -delete'
}

@test "an empty brace expansion in a word does not turn the guard off (T20261231-959746)" {
  assert_blocked 'rm -rf ~/data ${}'
  assert_blocked "echo 'use \${} here'; rm -rf ~/data"
  assert_blocked "find ~/data -name '\${}' -delete"
}

@test "a command the following reading cannot finish still gets the plain answer, in time (T20261231-959746)" {
  local body='true' sets="" level i words
  for level in 0 1 2 3 4; do
    words=""
    for i in 0 1 2 3; do
      sets+="v${level}_$i=1; x && v${level}_$i=2"$'\n'
      words+="A$i=\$v${level}_$i "
    done
    body="$words bash <<'L$level'"$'\n'"$body"$'\n'"L$level"
  done
  SECONDS=0
  assert_blocked "rm -rf ~/data"$'\n'"$sets$body"
  [ "$SECONDS" -lt 20 ]
}

@test "a long chain of wrappers before rm is still refused (T20261231-959746)" {
  local w
  w="$(printf 'nice %.0s' $(seq 1 985))"
  assert_blocked "${w}rm -rf ~/data"
}

@test "a refusal the following reading found before its time ran out still counts (T20261231-959746)" {
  local slow="" level i words body='true'
  for level in 0 1 2 3 4; do
    words=""
    for i in 0 1 2 3; do
      slow+="v${level}_$i=1; x && v${level}_$i=2"$'\n'
      words+="A$i=\$v${level}_$i "
    done
    body="$words bash <<'L$level'"$'\n'"$body"$'\n'"L$level"
  done
  assert_blocked 'd=/etc/x; y && d=/tmp/a'$'\n'"r""m -rf \$d"$'\n'"$slow$body"
}
