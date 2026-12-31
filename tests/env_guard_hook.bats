#!/usr/bin/env bats
# hooks/env-guard.sh (+ env-guard.py) -- PreToolUse(Bash) hook that denies a
# command that would print the whole environment. Table-driven: one command per
# line in BLOCK / ALLOW, fed to the hook as a Bash tool call. The commands are
# only ever passed to the hook as text; this file never runs them.

load test_helper

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  HOOK="$REPO_ROOT/hooks/env-guard.sh"
  unset CCXP_ALLOW_ENV_DUMP
}

# run_hook <command>: feed a Bash tool call to the hook.
run_hook() {
  jq -n --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c},cwd:"/nonexistent/proj"}' | "$HOOK"
}

decision() { jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$output"; }

# check_table <check-fn> <table>: run the check on every non-empty line.
check_table() {
  local check="$1" table="$2" line failed=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    "$check" "$line" || failed=1
  done <<<"$table"
  [ "$failed" -eq 0 ]
}

expect_blocked() {
  run run_hook "$1"
  [ "$status" -eq 0 ] || { echo "exit $status for: $1"; return 1; }
  [ "$(decision)" = deny ] || { echo "expected deny: $1 (output: $output)"; return 1; }
}

expect_allowed() {
  run run_hook "$1"
  [ "$status" -eq 0 ] || { echo "exit $status for: $1"; return 1; }
  [ -z "$output" ] || { echo "expected silence: $1 (output: $output)"; return 1; }
}

# One-line commands. Multi-line cases (heredocs) are in their own tests below.
BLOCK='
export
export -p
export -n
export -pn
export -f
env
env -0
env -i
env FOO=bar
/usr/bin/env
printenv
printenv -0
set
declare -x
declare -p
declare -xp
declare
typeset -x
typeset -p
readonly
readonly -p
compgen -v
compgen -e
compgen -A variable
cat /proc/self/environ
cat -- /proc/self/environ --help
awk 1 /proc/self/environ --version
cat /proc/self/task/1/environ
dd if=/proc/self/environ
env | cut -d= -f1 --complement
tr "\0" "\n" < /proc/self/environ
strings /proc/1234/environ
xargs -0 -n1 -a /proc/$$/environ
true; env
true && export -p
false || printenv
(env)
{ set; }
echo start; (cd /tmp && export)
echo $(env)
echo "$(printenv)"
echo `env`
x=$(export -p)
env | grep -i token
env | cat
printenv | sort
export | head
set | less
sudo env
command env
nohup printenv &
time env
exec env
bash -c "env"
bash -c "echo hi; export -p"
sh -c "set"
eval "printenv"
eval env
env bash -c "printenv"
env -u FOO env
xargs env
if true; then env; fi
for i in 1 2; do export; done
'

ALLOW='
export FOO=bar
export FOO
export FOO BAR=baz
export -n FOO
export -f myfn
env FOO=bar cmd
env -u X cmd
env -i FOO=bar bash -c "echo hi"
env FOO=bar bash -c "echo $FOO"
/usr/bin/env bash
printenv HOME
printenv PATH
set -e
set -u
set -x
set -euo pipefail
set +e
set --
set -- a b c
set -o pipefail
declare -a arr
declare -A map
declare -x FOO=bar
declare -p MYVAR
typeset -i n=3
local x=1
readonly FOO=1
compgen -c
compgen -f
compgen -A function
env | wc -l
printenv | wc -l
export -p | grep -q PATH
export -p | grep -c PATH
env | cut -d= -f1
env --version
env --help
cat /proc/self/status
cat /proc/self/cmdline
echo "export -p"
echo "run env to see it"
echo env
echo '"'"'printenv'"'"'
echo export
printf "%s\n" "set"
git commit -m "document export -p and env"
git commit -m "blocks cat /proc/self/environ"
grep -n "printenv" README.md
grep env tests/foo.sh
# env
# export -p
ls # then env
command -v env
type env
which printenv
man env
git env
ls /proc/self/environ-notes
'

@test "blocked: commands that print the whole environment" {
  check_table expect_blocked "$BLOCK"
}

@test "allowed: legitimate uses and data-only mentions" {
  check_table expect_allowed "$ALLOW"
}

@test "heredoc bodies are data unless a shell reads them" {
  expect_allowed $'cat <<EOF\nenv\nexport -p\nset\nEOF'
  expect_allowed $'cat <<\'EOF\'\nprintenv\ncat /proc/self/environ\nEOF'
  expect_allowed $'cat > notes.txt <<EOF\nrun export to dump\nEOF'
  expect_blocked $'bash <<EOF\nenv\nEOF'
  expect_blocked $'sh <<EOF\nexport -p\nEOF'
}

@test "a here-string, a quoted << or a shift starts no heredoc (T20261230-407320)" {
  expect_blocked $'wc -c <<<hello\nwc -l < /proc/self/environ'
  expect_blocked $'wc -c <<< "hello"\nwc -l < /proc/self/environ'
  expect_blocked $'grep -c x <<<\'word\'\ntr a b < /proc/self/environ'
  expect_blocked $'echo "write <<EOF first"\nwc -l < /proc/self/environ'
  expect_blocked $'# cat <<EOF\nwc -l < /proc/self/environ'
  expect_blocked $'n=$((1<<shift))\nwc -l < /proc/self/environ'
  expect_blocked $'for((i=0;i<1<<n;i++)); do :; done\nwc -l < /proc/self/environ'
  expect_blocked $'echo $[1<<shift]\nwc -l < /proc/self/environ'
}

@test "a heredoc end word with a hyphen or a dot ends the body (T20261231-333234)" {
  expect_blocked $'cat > n.md <<END-OF-NOTE\ntext\nEND-OF-NOTE\nwc -l < /proc/self/environ'
  expect_blocked $'cat > n.md <<\'END OF NOTE\'\ntext\nEND OF NOTE\nwc -l < /proc/self/environ'
  expect_allowed $'cat > n.md <<END-OF-NOTE\nwc -l < /proc/self/environ\nEND-OF-NOTE'
}

@test "a ( inside \${ } hides no later line" {
  expect_blocked $'echo "${name%% (*}"\nwc -l < /proc/self/environ'
  expect_blocked $'x=${a[1<<2]}\nenv'
}

@test "a redirect written in a heredoc body or in a quoted message stays data" {
  expect_allowed $'cat <<EOF > notes.md\nwc -l < /proc/self/environ\nEOF'
  expect_allowed $'git commit -m "$(cat <<\'EOF\'\nfix: say "no" to\nwc -l < /proc/self/environ\nEOF\n)"'
  expect_allowed $'git commit -m "docs: never\nwc -l < /proc/self/environ"'
}

@test "multi-line commands are analysed line by line" {
  expect_blocked $'echo start\nenv'
  expect_allowed $'echo start\nexport FOO=bar\n# env'
}

@test "deny message names the safe alternative and never the command text" {
  run run_hook 'export -p'
  [ "$(decision)" = deny ]
  reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$output")"
  [[ "$reason" == *'[ -n "${VAR:-}" ] && echo set'* ]]
  [[ "$reason" == *env-guard* ]]
}

@test "override: CCXP_ALLOW_ENV_DUMP=1 allows a dump" {
  CCXP_ALLOW_ENV_DUMP=1 run run_hook 'env'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "fails open on unparsable hook input and on an unterminated quote" {
  run bash -c "printf 'not json' | '$HOOK' 2>/dev/null"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run bash -c "jq -n --arg c \"echo 'unterminated; env\" '{tool_name:\"Bash\",tool_input:{command:\$c}}' | '$HOOK' 2>/dev/null"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "non-Bash tool calls are ignored" {
  run bash -c "jq -n '{tool_name:\"Read\",tool_input:{command:\"env\"}}' | '$HOOK'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "hooks.json registers env-guard under the Bash PreToolUse matcher" {
  run jq -r '.hooks.PreToolUse[] | select(.matcher=="Bash") | .hooks[].command' "$REPO_ROOT/hooks/hooks.json"
  [[ "$output" == *'hooks/env-guard.sh'* ]]
}

@test "analysing a dump leaves no bytecode in hooks/" {
  run run_hook 'env'
  [ ! -e "$REPO_ROOT/hooks/__pycache__" ]
}
