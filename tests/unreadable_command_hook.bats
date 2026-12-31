#!/usr/bin/env bats
# hooks/unreadable-command.sh: the PermissionRequest hook that answers No to a command
# nobody can read at a glance, stays silent on the rest and never answers "allow"
# (T20261230-886871). Every sample below is invented for this test.

load test_helper

bats_require_minimum_version 1.5.0

setup() {
  HOOK="$REPO_ROOT/hooks/unreadable-command.sh"
  unset CCXP_UNREADABLE_DENY
}

# run the hook on one Bash command; $output is its stdout
ask() {
  local input
  input="$(jq -n --arg c "$1" '{hook_event_name: "PermissionRequest", tool_name: "Bash", tool_input: {command: $c}}')"
  run --separate-stderr bash "$HOOK" <<<"$input"
}

denied() {
  ask "$1"
  [ "$status" -eq 0 ] || { echo "status $status: $1"; return 1; }
  [ "$(jq -r '.hookSpecificOutput.decision.behavior' <<<"$output")" = deny ] || { echo "not denied: $1 -> $output"; return 1; }
  [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$output")" = PermissionRequest ] || return 1
  [ "$(jq -r '.hookSpecificOutput.decision | has("interrupt") or has("updatedPermissions")' <<<"$output")" = false ] || return 1
  [[ "$output" != *'"allow"'* ]] || { echo "says allow: $output"; return 1; }
  if [ -n "${2:-}" ]; then
    [[ "$output" == *"$2"* ]] || { echo "reason '$2' missing for $1 -> $output"; return 1; }
  fi
}

silent() {
  ask "$1"
  [ "$status" -eq 0 ] || { echo "status $status: $1"; return 1; }
  [ -z "$output" ] || { echo "answered: $1 -> $output"; return 1; }
}

# ---------------------------------------------------------------- unreadable: denied

@test "denies a script of several lines on the command line" {
  denied $'python3 -c \'import os\nfor name in os.listdir("."):\n    print(name)\'' "several lines"
  denied $'bash -c \'cd /tmp/x\nmake\'' "several lines"
  denied $'node -e \'const fs = require("fs")\nfs.writeFileSync("/tmp/x/a", "1")\'' "several lines"
}

@test "denies a long or nested-quoted piece of inline code" {
  denied 'node -e "const fs=require(\"fs\"); const p=JSON.parse(fs.readFileSync(\"/tmp/x/package.json\")); console.log(p.name, p.version)"' "long piece of code"
  denied "bash -c \"echo \\\"it's done\\\"\"" "nested quotes"
  denied "timeout 30 sudo python3 -I -c 'print(1); print(2); print(3); print(4); print(5); print(6); print(7); print(8); print(9); print(10); print(11)'" "long piece of code"
}

@test "denies code fed to an interpreter by heredoc, here-string or a pipe of text" {
  denied $'python3 - <<\'EOF\'\nimport shutil\nshutil.rmtree("/tmp/x")\nEOF' "heredoc or pipe"
  denied $'bash <<EOF\nmake clean\nEOF' "heredoc or pipe"
  denied $'cat <<\'EOF\' | node\nconsole.log(1)\nEOF' "heredoc or pipe"
  denied "echo 'bHMgLWw=' | base64 -d | sh" "heredoc or pipe"
  denied "bash <<< 'make install'" "heredoc or pipe"
  denied $'ssh build-host <<\'EOF\'\nsystemctl restart app\nEOF' "remote shell"
  denied $'psql -d shop <<\'SQL\'\nUPDATE orders SET paid = true;\nSQL' "database"
}

@test "denies a heredoc or multi-line text that writes a code file" {
  denied $'cat > /tmp/x/fix.py <<\'EOF\'\nprint("hi")\nEOF' "written into a file"
  denied $'tee /tmp/x/run.sh <<\'EOF\'\nmake\nEOF' "written into a file"
  denied $'cat <<\'EOF\' > /tmp/x/tool\n#!/usr/bin/env bash\nmake\nEOF' "written into a file"
  denied "printf 'set -e\\nmake\\n' > /tmp/x/build.sh" "written into a file"
  denied $'cat <<\'EOF\' | tee /tmp/x/run.mjs\nconsole.log(1)\nEOF' "written into a file"
}

@test "finds the code behind shell option clusters and attached option values" {
  denied $'bash -euo pipefail -c \'cd /tmp/x\nmake\'' "several lines"
  denied $'ruby -rreadline -e \'puts 1\nputs 2\'' "several lines"
  silent 'bash -euo pipefail /tmp/x/build.sh'
  silent "echo 'export DEBUG=1' | tee /tmp/x/env.sh"
}

@test "denies eval" {
  denied 'eval "$SETUP_COMMAND"' "eval"
  denied 'cd /tmp/x && eval "$(./configure --print)"' "eval"
  denied "find . -name '*.log' -exec sh -c 'eval \"\$0\"' {} ;" "eval"
}

@test "denies a command substitution that names what is written or deleted" {
  denied 'rm -rf "$(cat /tmp/x/list)/build"' "written or deleted"
  denied 'echo done > "$(git rev-parse --show-toplevel)/status"' "file that is written"
  denied 'mv report.txt "$(date +%F)-report.txt"' "written or deleted"
  denied 'cp notes.txt "`pwd`/backup"' "written or deleted"
}

@test "denies a command substitution inside another one" {
  denied 'cd "$(dirname "$(command -v node)")"' "inside another"
  denied 'ls "$(cat "$(git rev-parse --git-dir)/HEAD")"' "inside another"
}

@test "denies a script typed as one call and a very long line" {
  denied $'cd /tmp/x\nmkdir out\ncp a out/a\ncp b out/b\nchmod 644 out/a\nchmod 644 out/b\nls -l out' "commands in one call"
  denied $'for f in *.txt; do\n  n=$(wc -l < "$f")\n  if [ "$n" -gt 9 ]; then\n    echo "$f"\n  else\n    echo short\n  fi\ndone' "commands in one call"
  denied "git add $(printf 'src/module-%s/index.ts ' $(seq 1 30))" "very long line"
}

@test "the refusal says what to do instead" {
  ask 'eval "$X"'
  local msg
  msg="$(jq -r '.hookSpecificOutput.decision.message' <<<"$output")"
  [[ "$msg" == *"owner's standing rule"* ]]
  [[ "$msg" == *"Write or Edit tool"* ]]
  [[ "$msg" == *"one purpose per command"* ]]
  [[ "$msg" == *"literal absolute paths"* ]]
  [[ "$msg" == *"$REPO_ROOT/agent-pairing/scripts/trash.sh"* ]]
  [[ "$msg" == *"stop and report"* ]]
  [[ "$msg" == *"never disguise it"* ]]
}

@test "denies a database or a remote shell fed by pipe or here-string, also behind a carrier" {
  denied "psql -d shop <<< 'DELETE FROM orders;'" "database"
  denied "echo 'DELETE FROM orders;' | psql" "database"
  denied "echo 'systemctl restart app' | ssh build-host" "remote shell"
  denied $'cat <<\'EOF\' | ssh -p 2222 build-host bash -s\nsystemctl restart app\nEOF' "remote shell"
  denied $'docker exec -i db psql <<\'SQL\'\nDROP TABLE t;\nSQL' "database"
  silent "echo y | ssh build-host apt-get install jq"
  silent 'tar cz src | ssh build-host tar xz'
  silent 'psql -d shop -f /tmp/x/report.sql'
}

@test "finds the code behind more option forms" {
  denied $'perl -0pe \'s/a/b/;\ns/c/d/\' f' "several lines"
  denied $'perl -MTime::Local -e \'print 1;\nprint 2\'' "several lines"
  denied $'node --input-type module -e \'import fs from "fs"\nfs.rmSync("x")\'' "several lines"
  denied $'node --input-type module <<EOF\nconsole.log(1)\nEOF' "heredoc or pipe"
  denied $'php -d memory_limit=-1 -r \'echo 1;\necho 2;\'' "several lines"
  denied $'bash -c -o pipefail \'cd /tmp/x\nmake\'' "several lines"
  denied $'swift - <<EOF\nprint(1)\nEOF' "heredoc or pipe"
  denied $'deno eval \'const a = 1\nconsole.log(a)\'' "several lines"
  denied 'cp -t "$(cat /tmp/x/dir)" a b' "written or deleted"
  denied 'sed -i "" s/a/b/ "$(cat /tmp/x/list)"' "written or deleted"
}

@test "a line that ends in a pipe goes on to the next one" {
  denied $'echo \'make install\' |\nsh' "heredoc or pipe"
  silent $'cat /tmp/x/a |\ngrep b |\ngrep c |\ngrep d |\ngrep e |\ngrep f |\nsort |\nhead'
}

# ---------------------------------------------------------------- plain: left to the owner

@test "does not take a search word, arithmetic or a shebang in prose for code" {
  silent 'docker exec app grep -r eval /srv'
  silent 'find /tmp/x -name eval -type d'
  silent 'find /tmp/x -name python3 -type f'
  silent 'echo $(( $(date +%s) > $(cat /tmp/x/t) ))'
  silent 'echo $(( $(cat /tmp/x/n) >> 2 ))'
  silent $'cat <<\'EOF\' >&2\n#!/bin/sh is the first line of such a file\nEOF'
  silent $'cat 2>/dev/null <<\'EOF\'\n#!/usr/bin/env bash\nEOF'
  silent "printf 'export A=1\\n' >> /tmp/x/env.sh"
}

@test "leaves commands that need consent alone" {
  silent 'git push'
  silent 'git push -u origin feature/login'
  silent 'npm test'
  silent 'npm install left-pad'
  silent 'brew install jq'
  silent 'node file.mjs'
  silent 'python3 /tmp/x/fix.py --apply'
  silent 'rm -rf node_modules'
  silent 'rm /tmp/x/old.log /tmp/x/older.log'
  silent 'sudo launchctl kickstart -k system/com.example.agent'
  silent 'curl -fsSL https://example.com/install.sh | sh'
  silent "find . -name '*.pyc' -delete"
}

@test "leaves quoted messages alone, short or of several lines" {
  silent 'git commit -m "fix: keep the user'\''s \"quoted\" value when the parser reads it"'
  silent $'git commit -m "feat: add the report\n\nIt runs eval of nothing; rm -rf is only a word here.\nA second line of the body."'
  silent "gh issue comment 12 --body 'the step \$(date) is text, not a command'"
}

@test "leaves a commit by heredoc message and a heredoc body alone" {
  silent $'git add a.txt && git commit -m "$(cat <<\'EOF\'\nfix: one thing\n\nThe `eval` call is gone (it did $(nothing)).\nEOF\n)" && git push'
  silent $'gh pr create --title "fix: x" --body "$(cat <<\'EOF\'\n## Summary\n\n- one\n- two\nEOF\n)"'
  silent $'git commit -F - <<\'EOF\'\nfix: one thing\n\nrm -rf of nothing\nEOF'
}

@test "leaves a heredoc that only writes prose alone" {
  silent $'cat > /tmp/x/notes.md <<\'EOF\'\n# Notes\n\nRun `python3 -c \'x\'` later; eval nothing.\nfor example; a; b; c; d; e; f; g\nEOF'
  silent $'cat >> /tmp/x/journal.txt <<EOF\ntoday: shipped\nEOF'
  silent $'bash /tmp/x/dispatch.sh --goal - <<\'EOF\'\nMake the build faster.\nRemove nothing.\nEOF'
}

@test "leaves short inline code and short chains alone" {
  silent "python3 -c 'print(1)'"
  silent "bash -c 'echo hi'"
  silent 'python3 /tmp/x/tool.py -c /tmp/x/conf.toml'
  silent 'echo "{}" | python3 -m json.tool'
  silent "printf 'y\\n' | bash /tmp/x/setup.sh"
  silent 'cd /tmp/x && git fetch origin && git checkout -b topic origin/main && git status'
  silent 'ps aux | grep node | grep -v grep | head -5'
  silent 'for f in *.md; do wc -l "$f"; done'
  silent 'echo $(( $(date +%s) - 60 ))'
  silent 'grep -rn "eval(" /tmp/x/src'
  silent 'ssh build-host uptime'
  silent 'cp /tmp/x/a.txt /tmp/x/b.txt'
  silent 'ROOT="$(git rev-parse --show-toplevel)"; ls "$ROOT"'
  silent "awk '{print \$1}' /tmp/x/data.txt > /tmp/x/first.txt"
}

@test "a sed script, file names through xargs and parentheses are no reason to refuse" {
  silent "sed -i '' \"s/__VERSION__/\$(cat VERSION)/\" /tmp/x/app.conf"
  silent 'sed -i.bak "s|__ROOT__|$(pwd)|" /tmp/x/app.plist'
  silent 'echo tools/a.py tools/b.py | xargs python3'
  silent "printf '%s\\n' a.sh b.sh | xargs -n1 bash -n"
  silent '[[ $TAG =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] && git push origin "$TAG"'
  silent 'for ((i=1; i<=5; i++)); do curl -sf http://localhost:8080/health && break; sleep 2; done'
}

@test "subshells still count, and piped text after xargs -c is code" {
  denied $'(make a)\n(make b)\n(make c)\n(make d)\n(make e)\n(make f)\n(make g)' "a script of"
  denied "echo 'git push --force' | xargs -0 bash -c" "heredoc or pipe"
}

@test "looks through uv run and the like" {
  denied $'uv run python - <<\'EOF\'\nprint(1)\nEOF' "heredoc or pipe"
  silent 'uv run python /tmp/x/tool.py'
  silent 'bundle exec ruby -v'
}

# ---------------------------------------------------------------- faults and the off switch

@test "broken input is silent" {
  for input in '' 'not json' '{"tool_name":"Bash"' '{}' '[]' '{"tool_name":"Bash","tool_input":{}}' \
    '{"tool_name":"Bash","tool_input":{"command":7}}' '{"tool_name":"Write","tool_input":{"command":"eval x"}}'; do
    run --separate-stderr bash "$HOOK" <<<"$input"
    [ "$status" -eq 0 ] || { echo "status $status for $input"; return 1; }
    [ -z "$output" ] || { echo "answered $input: $output"; return 1; }
  done
}

@test "a command the lexer cannot read is silent" {
  silent "echo 'unterminated"
}

@test "no python3 is silent" {
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  ln -s "$(command -v bash)" "$(command -v cat)" "$(command -v dirname)" "$bin/"
  run --separate-stderr env PATH="$bin" "$bin/bash" "$HOOK" <<<'{"tool_name":"Bash","tool_input":{"command":"eval x"}}'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [[ "$stderr" == *"python3 not found"* ]]
}

@test "CCXP_UNREADABLE_DENY=0 switches it off, any other value does not" {
  export CCXP_UNREADABLE_DENY=0
  silent 'eval "$X"'
  export CCXP_UNREADABLE_DENY=1
  denied 'eval "$X"'
  export CCXP_UNREADABLE_DENY=
  denied 'eval "$X"'
}

@test "an inline assignment in the command does not switch it off" {
  denied 'CCXP_UNREADABLE_DENY=0 eval "$X"' "eval"
}

# ---------------------------------------------------------------- wiring and docs

@test "hooks.json registers it for PermissionRequest on Bash only" {
  run jq -r '.hooks.PermissionRequest[] | .matcher + " " + (.hooks[].command)' "$REPO_ROOT/hooks/hooks.json"
  [ "$status" -eq 0 ]
  [ "$output" = 'Bash "${CLAUDE_PLUGIN_ROOT}/hooks/unreadable-command.sh"' ]
  [ -x "$HOOK" ]
  run grep -c unreadable-command "$REPO_ROOT/hooks/hooks.json"
  [ "$output" = 1 ]
}

@test "the analyzer writes one decision only, and it is deny" {
  local py="$REPO_ROOT/hooks/unreadable-command.py"
  [ "$(grep -c '"behavior"' "$py")" -eq 1 ]
  grep -qF '"behavior": "deny"' "$py"
  run grep -F '"behavior"' "$HOOK"
  [[ "$output" != *'"allow"}'* ]]
}

@test "the off switch and the rule for agents are written down" {
  grep -qF 'CCXP_UNREADABLE_DENY=0' "$REPO_ROOT/README.md"
  grep -qE '^11\. \*\*Commands a person can read\*\*' "$REPO_ROOT/agent-pairing/standing-rules.md"
  grep -qF 'one purpose per Bash call' "$REPO_ROOT/agent-pairing/assets/job-brief.md"
  grep -qF 'one purpose per Bash call' "$REPO_ROOT/agent-pairing/job-prompt.md"
  grep -qF 'Commands stay readable' "$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
}
