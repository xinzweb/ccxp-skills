#!/usr/bin/env bats
# Hidden acceptance checks a job does not see (T20261230-129241): the sealed folder, what the outputs may say,
# and hooks/checks-guard.sh, which refuses a sub-agent's read of a checks file.

load test_helper
HOOK="$REPO_ROOT/hooks/checks-guard.sh"
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
VD="$REPO_ROOT/agent-pairing/scripts/verify-delivery.sh"
CHECKS='{"checks":[{"id":"shown","must":"visible thing","run":["test","-f","a.txt"]},{"id":"zebra","must":"walrus thing","hidden":true,"run":["grep","-q","nowhere","a.txt"]},{"id":"yak","must":"heron thing","hidden":true,"ask":"Is the otter there?"}]}'

setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_LEDGER_FILE="$T/ledger.json" CLAUDE_CONFIG_DIR="$T/profile"
  CTX="$CLAUDE_CONFIG_DIR/ccxp-context"
  SEALED="$CLAUDE_CONFIG_DIR/state/ccxp-sealed"
  mkdir -p "$T/work"
  echo text >"$T/work/a.txt"
}

bind() { run bash -c 'printf "%s\n" "$1" | bash "$2" checks bind 7 --stdin "${@:3}"' _ "$CHECKS" "$LEDGER" "$@"; }
# none of the hidden ids, musts, questions or commands, and no name of the file or folder
says_nothing() {
  local w
  for w in zebra walrus yak heron otter nowhere ccxp-sealed -checks-; do
    [[ "$output" != *"$w"* ]] || { echo "told '$w': $output"; return 1; }
  done
}

@test "new checks are sealed: not in the context folder, mode 600, and bind names no file" {
  bind
  [ "$status" -eq 0 ]
  [ -z "$(ls "$CTX" 2>/dev/null)" ]
  local f; f=$(echo "$SEALED"/job7-checks-*.json)
  [ -f "$f" ]
  [ "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")" = 600 ]
  [[ "$output" == *"- shown: visible thing"* && "$output" == *"plus 2 hidden check(s)"* ]]
  says_nothing
  ! grep -qF ccxp-sealed/ "$CCXP_LEDGER_FILE.checks/7.json"
}

@test "checks show gives the number of hidden checks and nothing of them" {
  bind
  run bash "$LEDGER" checks show 7
  [ "$status" -eq 0 ]
  says_nothing
  [ "$(jq -r .checks <<<"$output")" = 3 ]
  [ "$(jq -r .hidden <<<"$output")" = 2 ]
  [ "$(jq -r '.file // "none"' <<<"$output")" = none ]
}

@test "a run and verify-delivery number the hidden checks and name no id, question or command" {
  bind
  run bash "$VD" --accept-only --job 7 --dir "$T/work"
  [ "$status" -eq 1 ]
  [[ "$output" == *"check shown: pass"* ]]
  [[ "$output" == *"check hidden-1: FAIL (hidden check)"* ]]
  [[ "$output" == *"check hidden-2: unclear (hidden check"* ]]
  says_nothing
}

@test "a hidden question is answered by its number or its id" {
  bind
  run bash "$VD" --accept-only --job 7 --dir "$T/work" --answer hidden-2=yes
  [[ "$output" == *"check hidden-2: pass"* ]]
  run bash "$VD" --accept-only --job 7 --dir "$T/work" --answer yak=no
  [[ "$output" == *"check hidden-2: FAIL"* ]]
}

@test "checks read prints the whole file for the dispatcher" {
  bind
  run bash "$LEDGER" checks read 7
  [ "$status" -eq 0 ]
  [ "$(jq -r '.checks[1].id' <<<"$output")" = zebra ]
}

@test "a changed or removed sealed file is told without its place" {
  bind
  echo ' ' >>"$(echo "$SEALED"/job7-checks-*.json)"
  run bash "$VD" --accept-only --job 7 --dir "$T/work"
  [ "$status" -eq 1 ]
  [[ "$output" == *"changed since it was bound"* ]]
  says_nothing
}

@test "old files in the context folder still work for show, card and verify-delivery, and are not named" {
  mkdir -p "$CTX"
  printf '%s\n' "$CHECKS" >"$CTX/job7-checks-0123abcd.json"
  bash "$LEDGER" checks bind 7 "$CTX/job7-checks-0123abcd.json" >/dev/null 2>&1
  run bash "$LEDGER" checks show 7
  [ "$status" -eq 0 ]
  says_nothing
  run bash "$LEDGER" checks card 7 --lane sonnet --kind code --verdict good
  [ "$status" -eq 0 ]
  run bash "$VD" --accept-only --job 7 --dir "$T/work"
  [[ "$output" == *"check hidden-1: FAIL"* ]]
  says_nothing
  echo ' ' >>"$CTX/job7-checks-0123abcd.json"
  run bash "$VD" --accept-only --job 7 --dir "$T/work"
  says_nothing
}

# ---- the hook ----

sub() { jq -nc --arg t "$1" --argjson i "$2" '{tool_name: $t, tool_input: $i, agent_id: "a1", agent_type: "general-purpose"}'; }
main() { jq -nc --arg t "$1" --argjson i "$2" '{tool_name: $t, tool_input: $i, agent_type: "ccxp-agent"}'; }
guard() { run bash "$HOOK" <<<"$1"; }
denied() {
  [ "$status" -eq 0 ]
  [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$output")" = deny ] || { echo "not refused: $2 $output"; return 1; }
  [[ "$output" != *ccxp-sealed* ]]
}
allowed() { [ "$status" -eq 0 ] && [ -z "$output" ] || { echo "refused: $1 $output"; return 1; }; }
read_of() { jq -nc --arg p "$1" '{file_path: $p}'; }
cmd() { jq -nc --arg c "$1" '{command: $c}'; }

@test "a sub-agent's Read of the sealed folder or of a checks file is refused; the main session's is not" {
  local p
  for p in "$SEALED/job7-checks-0123abcd.json" "$SEALED/anything" "$CTX/job1691-checks-1a2b3c4d.json" "/x/.claude-work/ccxp-context/job7-checks-0123abcd.json"; do
    guard "$(sub Read "$(read_of "$p")")"; denied "" "$p"
    guard "$(main Read "$(read_of "$p")")"; allowed "$p"
  done
}

@test "a sub-agent's Grep, Glob and Bash that name them are refused; the main session's are not" {
  local j
  for j in \
    "Grep|$(jq -nc --arg p "$SEALED" '{pattern: "x", path: $p}')" \
    "Grep|$(jq -nc --arg p "$CTX" '{pattern: "x", path: $p, glob: "job*-checks-*.json"}')" \
    "Glob|$(jq -nc --arg p "$CTX" '{pattern: "*checks*", path: $p}')" \
    "Glob|{\"pattern\":\"**/ccxp-sealed/*\"}" \
    "Bash|$(cmd "cat $SEALED/job7-checks-0123abcd.json")" \
    "Bash|$(cmd "ls ~/.claude/state/ccxp-sealed")" \
    "Bash|$(cmd 'cd ~/.claude/state && grep -r hidden ccxp-sealed/')" \
    "Bash|$(cmd 'cat ~/.claude/ccxp-context/job*-checks-*.json')" \
    "Bash|$(cmd 'jq . ~/.claude/ccxp-context/job1715-checks-9f8e7d6c.json')" \
    "Bash|$(cmd 'cat ~/.claude/ccxp-context/*checks*')" \
    "Bash|$(cmd 'bash /p/hud/scripts/ledger.sh checks read 7')" \
    "Bash|$(cmd 'bash "$L" checks read 7')" \
    "Bash|$(cmd 'python3 /p/agent-pairing/scripts/acceptance.py read --ledger x 7')"; do
    guard "$(sub "${j%%|*}" "${j#*|}")"; denied "" "$j"
    guard "$(main "${j%%|*}" "${j#*|}")"; allowed "$j"
  done
}

@test "ordinary work of a sub-agent is let through" {
  local j
  for j in \
    "Read|$(read_of "$CTX/job7-context.md")" \
    "Read|$(read_of "$CTX/job7-prompt.md")" \
    "Read|$(read_of /src/repo/tests/checks_guard.bats)" \
    "Grep|{\"pattern\":\"job[0-9]+-checks-\",\"path\":\"/src/repo\"}" \
    "Glob|{\"pattern\":\"**/*checks*.sh\",\"path\":\"/src/repo\"}" \
    "Bash|$(cmd 'bats tests/checks_guard.bats')" \
    "Bash|$(cmd 'git grep -n ccxp-sealed')" \
    "Bash|$(cmd 'gh pr checks 12')" \
    "Bash|$(cmd 'bash /p/hud/scripts/ledger.sh checks show 7')" \
    "Bash|$(cmd 'git commit -m "the checks read the file"')" \
    "Bash|$(cmd 'grep -n "ccxp-sealed/" agent-pairing/delivery.md')" \
    "Bash|$(cmd 'gh pr create --body "the dispatcher reads them with ledger.sh checks read <n>"')"; do
    guard "$(sub "${j%%|*}" "${j#*|}")"; allowed "$j"
  done
}

@test "the one off switch, and garbage input, let the call through" {
  CCXP_CHECKS_GUARD=0 guard "$(sub Read "$(read_of "$SEALED/x")")"; allowed switch
  guard 'garbage "agent_id" checks'; allowed garbage
}

@test "the hook is wired for Read, Grep, Glob and Bash" {
  run jq -r '.hooks.PreToolUse[] | select(any(.hooks[]; .command | contains("checks-guard.sh"))) | .matcher' "$REPO_ROOT/hooks/hooks.json"
  [ "$output" = "Read|Grep|Glob|Bash" ]
  [ -x "$HOOK" ]
}
