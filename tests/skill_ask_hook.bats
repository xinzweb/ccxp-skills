#!/usr/bin/env bats
# hooks/skill-ask.sh -- PreToolUse(Skill) hook returning permissionDecision "ask"
# for skills listed in hooks/ask-skills.txt (T20261012-352228).

load test_helper

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  HOOK="$REPO_ROOT/hooks/skill-ask.sh"
}

run_hook() { printf '{"tool_name":"Skill","tool_input":{"skill":"%s"}}' "$1" | "$HOOK"; }
# run_hook_args <skill> <args>: the Skill call carries an args string
run_hook_args() { jq -cn --arg s "$1" --arg a "$2" '{tool_name:"Skill",tool_input:{skill:$s,args:$a}}' | "$HOOK"; }
decision() { jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$output"; }

@test "listed skill (bare name) -> ask" {
  run run_hook autopilot
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = ask ]
}

@test "listed skill (plugin-qualified name) -> ask" {
  run run_hook ccxp-skills:autopilot
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = ask ]
}

@test "unlisted skill -> silent no-opinion" {
  run run_hook drive
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "bottom is not listed -> silent (autopilot housekeeping calls it unprompted)" {
  run run_hook ccxp-skills:bottom
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run run_hook bottom
  [ -z "$output" ]
}

@test "malformed/absent skill field -> silent" {
  run bash -c "echo '{}' | '$HOOK'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "hooks.json registers the script on the Skill matcher" {
  run jq -r '.hooks.PreToolUse[0].matcher' "$REPO_ROOT/hooks/hooks.json"
  [ "$output" = Skill ]
  grep -q 'hooks/skill-ask.sh' "$REPO_ROOT/hooks/hooks.json"
}

@test "task track (bare and qualified) -> ask" {
  run run_hook_args task "track https://github.com/o/r/issues/1"
  [ "$status" -eq 0 ]
  [ "$(decision)" = ask ]
  run run_hook_args ccxp-skills:task "track o/r#1"
  [ "$(decision)" = ask ]
}

@test "task track: leading blanks, bare verb and upper case still ask" {
  run run_hook_args task "  track"
  [ "$(decision)" = ask ]
  run run_hook_args task "TRACK o/r#1"
  [ "$(decision)" = ask ]
}

@test "task new with a link only asks, as the old track did (T20270101-134018)" {
  local a
  for a in "new https://github.com/o/r/issues/1" "new o/r#1" "NEW <https://x.example/a>" \
    "new --repo other https://x.example/a" "new https://x.example/a --no-isolate" $'new\thttp://x.example/a' \
    'new "https://x.example/a"' "new 'o/r#1'" 'new `https://x.example/a`' "new (https://x.example/a)" \
    "new github.com/o/r/issues/1" "new --repo=other https://x.example/a"; do
    run run_hook_args task "$a"
    [ "$(decision)" = ask ] || { printf 'no ask for %q\n' "$a"; return 1; }
  done
  run run_hook_args ccxp-skills:task "new o/r#1"
  [ "$(decision)" = ask ]
  [[ "$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")" == *"/task new <link>"* ]]
}

@test "task new with a description stays silent, also when the description holds a link" {
  local a
  for a in "new" "new fix the crash" "new fix the crash at https://x.example/a" \
    "new https://x.example/a and say why" "new --repo other fix the crash" "new o/r#1 o/r#2" "new --repo o/r#1" "new dev/TODO/x.md" 'new "fix the crash"'; do
    run run_hook_args task "$a"
    [ "$status" -eq 0 ]
    [ -z "$output" ] || { echo "asked for: $a"; return 1; }
  done
}

@test "python3 fallback (no jq) gives the same verdicts on task new" {
  command -v python3 >/dev/null
  d="$BATS_TEST_TMPDIR/nojq"; mkdir -p "$d"
  for b in bash python3 cat dirname tr pwd; do ln -s "$(command -v $b)" "$d/$b"; done
  nojq() { printf '%s' "$1" | PATH="$d" "$d/bash" "$HOOK"; }
  run nojq '{"tool_input":{"skill":"task","args":"new --repo other o/r#1"}}'
  [ "$(decision)" = ask ]
  run nojq '{"tool_input":{"skill":"task","args":"new `github.com/o/r/issues/1`"}}'
  [ "$(decision)" = ask ]
  run nojq '{"tool_input":{"skill":"task","args":"new fix o/r#1"}}'
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "task with any other first word -> silent (list, next, sweep, queue, claim, ...)" {
  local v
  for v in list next sweep one hands hub new queue send migrate top bottom stage claim release "list --blocked" "list --hub" "queue T20260101-000001 top"; do
    run run_hook_args task "$v"
    [ "$status" -eq 0 ]
    [ -z "$output" ] || { echo "asked for: $v"; return 1; }
  done
}

@test "task: track only counts as the FIRST word (not later, not a prefix)" {
  run run_hook_args task "list track"
  [ -z "$output" ]
  run run_hook_args task "tracker"
  [ -z "$output" ]
  run run_hook_args task "track-me"
  [ -z "$output" ]
  run run_hook_args task "new track the thing"
  [ -z "$output" ]
}

@test "task track: tab, newline and mixed leading whitespace still ask (jq and python3 agree)" {
  local a
  for a in $'\ttrack x' $'\ntrack x' $'track\tx' $'track\nx' $' \t\n track'; do
    run run_hook_args task "$a"
    [ "$(decision)" = ask ] || { printf 'no ask for %q\n' "$a"; return 1; }
  done
  run run_hook_args task $'list\ttrack'
  [ -z "$output" ]
}

@test "python3 fallback (no jq) gives the same verdicts, incl. null/non-string fields" {
  command -v python3 >/dev/null
  d="$BATS_TEST_TMPDIR/nojq"; mkdir -p "$d"
  for b in bash python3 cat dirname tr pwd; do ln -s "$(command -v $b)" "$d/$b"; done
  nojq() { printf '%s' "$1" | PATH="$d" "$d/bash" "$HOOK"; }
  run nojq '{"tool_input":{"skill":"task","args":"\ttrack x"}}'
  [ "$(decision)" = ask ]
  run nojq '{"tool_input":{"skill":"task","args":"list"}}'
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run nojq '{"tool_input":{"skill":null,"args":"track"}}'
  [ "$status" -eq 0 ]; [ -z "$output" ]
  run nojq '{"tool_input":null}'
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "an entry written with upper case verb still matches" {
  d="$BATS_TEST_TMPDIR/plug"; mkdir -p "$d"
  cp "$HOOK" "$d/"; printf 'task:Track\n' >"$d/ask-skills.txt"
  run bash -c "jq -cn '{tool_input:{skill:\"task\",args:\"track x\"}}' | '$d/skill-ask.sh'"
  [ "$(decision)" = ask ]
}

@test "task with no args, empty args or a non-string args -> silent" {
  run run_hook task
  [ -z "$output" ]
  run run_hook_args task ""
  [ -z "$output" ]
  run bash -c "echo '{\"tool_input\":{\"skill\":\"task\",\"args\":42}}' | '$HOOK'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the ask reason names the verb for a scoped entry" {
  run run_hook_args task "track o/r#1"
  [[ "$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$output")" == */task\ track* ]]
}

@test "a whole-skill entry ignores args (autopilot with args still asks)" {
  run run_hook_args autopilot "status"
  [ "$(decision)" = ask ]
}

@test "ask-skills.txt: task is scoped to track only, never listed bare" {
  run grep -vE '^[[:space:]]*(#|$)' "$REPO_ROOT/hooks/ask-skills.txt"
  grep -qx 'task:track' <<<"$output"
  ! grep -qx 'task' <<<"$output"
}

@test "every skill listed in ask-skills.txt gets an ask (bare and qualified)" {
  local n=0 s
  while IFS= read -r s; do
    s="${s%%#*}"; s="${s//[[:space:]]/}"
    [ -n "$s" ] || continue
    [[ "$s" != *:* ]] || continue
    n=$((n+1))
    run run_hook "$s"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = ask ]
    run run_hook "ccxp-skills:$s"
    [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = ask ]
  done <"$REPO_ROOT/hooks/ask-skills.txt"
  [ "$n" -ge 5 ]
}

@test "every skill listed in ask-skills.txt exists as a skill directory" {
  local s
  while IFS= read -r s; do
    s="${s%%#*}"; s="${s//[[:space:]]/}"; s="${s%%:*}"
    [ -n "$s" ] || continue
    [ -f "$REPO_ROOT/$s/SKILL.md" ] || { echo "missing skill: $s"; return 1; }
  done <"$REPO_ROOT/hooks/ask-skills.txt"
}

@test "hooks.json: every command quotes \${CLAUDE_PLUGIN_ROOT} (survives a space in the path)" {
  # Unquoted placeholder word-splits on a space in the install path.
  run jq -r '[.. | objects | select(has("command")) | .command] | .[]' "$REPO_ROOT/hooks/hooks.json"
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  while IFS= read -r cmd; do
    # Every occurrence must sit inside double quotes: strip quoted spans, none may remain.
    stripped="$(sed -E 's/"[^"]*"//g' <<<"$cmd")"
    [[ "$stripped" != *'${CLAUDE_PLUGIN_ROOT}'* ]] || { echo "unquoted: $cmd"; false; }
    [[ "$cmd" == *'${CLAUDE_PLUGIN_ROOT}'* ]]
  done <<<"$output"
}

@test "hooks.json: the quoted command runs the hook from a root with a space" {
  d="$BATS_TEST_TMPDIR/plug in"; mkdir -p "$d/hooks"
  cp "$HOOK" "$REPO_ROOT/hooks/ask-skills.txt" "$d/hooks/"
  cmd="$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$REPO_ROOT/hooks/hooks.json")"
  run env CLAUDE_PLUGIN_ROOT="$d" sh -c "printf '%s' '{\"tool_name\":\"Skill\",\"tool_input\":{\"skill\":\"autopilot\"}}' | $cmd"
  [ "$status" -eq 0 ]
  [ "$(jq -r .hookSpecificOutput.permissionDecision <<<"$output")" = ask ]
}
