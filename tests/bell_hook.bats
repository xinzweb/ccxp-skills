#!/usr/bin/env bats
# hooks/bell.sh + hooks/bell.jq -- the terminal bell (T20261227): one bell for a finished long turn or background job, two
# (sent apart) when the owner must decide, none for a quick answer that asks nothing or an empty wake, none at night, at most
# one signal a minute (T20270101-358852). Time comes from CCXP_BELL_NOW and TZ, the gap between two bells goes to a stub
# `sleep`, so nothing here depends on how fast the machine is or where it is.

load test_helper
HOOK="$REPO_ROOT/hooks/bell.sh"
BELL='{"terminalSequence":"\u0007"}'

setup() {
  export CCXP_BELL_STATE_DIR="$BATS_TEST_TMPDIR/bell"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_BELL_NOW=1000
  export TZ=DAY-12 # 12 hours east of UTC: epoch 0 is noon there, so the small times below are day time
  # the suite itself runs under Claude Code (or CI): none of its markers may leak into the hook
  unset CCXP_BELL CCXP_BELL_SECONDS CCXP_BELL_GAP CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_SESSION_ATTENDED CLAUDE_CODE_SESSION_KIND CLAUDE_JOB_DIR
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\necho "$1" >> "%s"\n' "$BATS_TEST_TMPDIR/slept" >"$BATS_TEST_TMPDIR/bin/sleep"
  chmod +x "$BATS_TEST_TMPDIR/bin/sleep"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  PID_N=0
}

# at <seconds>: move the clock
at() { export CCXP_BELL_NOW="$1"; }

# prompt <text> [prompt_id]: the UserPromptSubmit hook
prompt() {
  PID_N=$((PID_N + 1))
  jq -cn --arg p "$1" --arg i "${2:-p$PID_N}" \
    '{hook_event_name: "UserPromptSubmit", session_id: "s1", prompt_id: $i, prompt: $p}' | "$HOOK" start
}

# stop_json <message> [extra jq object]
stop_json() {
  jq -cn --arg m "$1" --arg i "p$PID_N" --argjson x "${2:-"{}"}" \
    '{hook_event_name: "Stop", session_id: "s1", prompt_id: $i, stop_hook_active: false, last_assistant_message: $m,
      background_tasks: [], session_crons: []} + $x'
}

note_json() { # <notification_type>
  jq -cn --arg t "$1" --arg i "p$PID_N" \
    '{hook_event_name: "Notification", session_id: "s1", prompt_id: $i, notification_type: $t, message: "Claude needs your permission"}'
}

# stop <message> [extra]: both Stop entries; sets FIRST and SECOND (what each printed)
stop() { local j; j="$(stop_json "$@")"; FIRST="$(printf '%s' "$j" | "$HOOK" ring)"; SECOND="$(printf '%s' "$j" | "$HOOK" again)"; }
notify() { local j; j="$(note_json "$1")"; FIRST="$(printf '%s' "$j" | "$HOOK" ring)"; SECOND="$(printf '%s' "$j" | "$HOOK" again)"; }

# bells: 0, 1 or 2 -- each output is nothing or exactly ONE bell, never two in one string
bells() {
  local n=0 o
  for o in "$FIRST" "$SECOND"; do
    case "$o" in "") ;; "$BELL") n=$((n + 1)) ;; *) echo "unexpected output: $o" >&2; return 1 ;; esac
  done
  [ -z "$SECOND" ] || [ -n "$FIRST" ] || { echo "second bell without a first" >&2; return 1; }
  echo "bells=$n state=$(cat "$CCXP_BELL_STATE_DIR/s1.json" 2>/dev/null)" >&2
  echo "$n"
}

job_note() { # <status> [output-file]
  printf '<task-notification>\n<task-id>b1</task-id>\n<tool-use-id>toolu_1</tool-use-id>\n<output-file>%s</output-file>\n<status>%s</status>\n<summary>Background command "wait" %s</summary>\n</task-notification>' "${2:-/nonexistent}" "$1" "$1"
}

# ---- quick, long, job ---------------------------------------------------------------------------------------------------

@test "bell.sh is executable" { [ -x "$HOOK" ]; }

@test "a quick answer to the owner is silent" {
  prompt "what is the branch"
  at 1059
  stop "It is main."
  [ "$(bells)" = 0 ]
}

@test "a turn of 60 s or more rings once, and the second entry stays silent without waiting" {
  prompt "fix the build"
  at 1060
  stop "Fixed. The build is green."
  [ "$FIRST" = "$BELL" ]
  [ -z "$SECOND" ]
  [ ! -e "$BATS_TEST_TMPDIR/slept" ]
}

@test "CCXP_BELL_SECONDS sets what counts as quick; a bad value means 60" {
  export CCXP_BELL_SECONDS=5
  prompt "a"; at 1004; stop "Done."; [ "$(bells)" = 0 ]
  prompt "b"; at 1009; stop "Done."; [ "$(bells)" = 1 ]
  export CCXP_BELL_SECONDS=soon
  prompt "c"; at 1068; stop "Done."; [ "$(bells)" = 0 ]
  prompt "d"; at 1128; stop "Done."; [ "$(bells)" = 1 ]
}

@test "a turn a finished or failed background job started rings once, however quick" {
  prompt "$(job_note completed)"; stop "The tests passed."; [ "$(bells)" = 1 ]
  at 1100
  prompt "$(job_note failed)"; stop "The job failed."; [ "$(bells)" = 1 ]
}

@test "a monitor event, a killed job and a message from another agent are not a finished job" {
  prompt $'<task-notification>\n<task-id>m1</task-id>\n<summary>Monitor event</summary>\n<event>line</event>\n</task-notification>'
  stop "Noted."; [ "$(bells)" = 0 ]
  prompt "$(job_note killed)"; stop "Stopped."; [ "$(bells)" = 0 ]
  prompt '<agent-message from="x">progress</agent-message>'; stop "Noted."; [ "$(bells)" = 0 ]
  prompt '<cross-session-message from="x">hi</cross-session-message>'; stop "Noted."; [ "$(bells)" = 0 ]
}

@test "the idle watcher's findings are a wake, not a finished job" {
  printf 'alerts-check due\nbus-notes 2\n' >"$BATS_TEST_TMPDIR/watch.output"
  prompt "$(job_note completed "$BATS_TEST_TMPDIR/watch.output")"
  stop "No alerts are unanswered."
  [ "$(bells)" = 0 ]
  printf 'alerts-check due\nand a real log line\n' >"$BATS_TEST_TMPDIR/other.output"
  prompt "$(job_note completed "$BATS_TEST_TMPDIR/other.output")"
  stop "The job finished."
  [ "$(bells)" = 1 ]
}

# ---- must decide ---------------------------------------------------------------------------------------------------------

@test "a long turn that ends with a question to him rings twice, apart" {
  prompt "clean up the branches"
  at 1100
  stop $'I found two old branches.\n\nShould I delete them?'
  [ "$FIRST" = "$BELL" ]
  [ "$SECOND" = "$BELL" ]
  [ "$(cat "$BATS_TEST_TMPDIR/slept")" = 0.4 ]
}

@test "the second entry may run first: still one bell each" {
  prompt "x"; at 1100
  local j; j="$(stop_json "Should I merge it?")"
  SECOND="$(printf '%s' "$j" | "$HOOK" again)"
  FIRST="$(printf '%s' "$j" | "$HOOK" ring)"
  [ "$(bells)" = 2 ]
}

@test "a quick answer that ends with a question rings twice; one that only lists a new item stays silent" {
  prompt "delete it"; at 1010
  stop "Delete the remote branch too?"
  [ "$(bells)" = 2 ]
  at 1100
  prompt "list"; at 1105; stop $'Here.\n\nNext:\nn1 Old item.'; [ "$(bells)" = 0 ]
  prompt "add it"; at 1110; stop $'Added.\n\nNext:\nn1 Old item.\nn2 New item.'; [ "$(bells)" = 0 ]
}

@test "a job-started turn that asks him rings twice even when quick" {
  prompt "$(job_note completed)"
  stop "The check is red. Do you want me to revert the change?"
  [ "$(bells)" = 2 ]
}

# long <message>: the bells at the end of a long owner turn
long() {
  CCXP_BELL_STATE_DIR="$(mktemp -d "$BATS_TEST_TMPDIR/s.XXXXXX")"
  export CCXP_BELL_STATE_DIR
  at 1000; prompt "go"; at 1100; stop "$1"; bells
}

@test "questions to him are recognised" {
  local m
  for m in \
    "Which of the two should I keep?" \
    $'The PR is ready.\n\n**Merge it now?**' \
    "Should I merge it? I recommend yes, all checks are green." \
    $'Which one do you want?\n\n1. keep the old file\n2. move it to the trash' \
    $'Two ways to fix it:\n\n- pin the version\n- patch the script\n\nWhich do you prefer?' \
    "要不要我现在发布？" \
    "Should I update hooks.json and bell.sh? I recommend yes." \
    "Should I bump the version to 1.2.3? I recommend yes." \
    "Should I merge it? CI passed on ubuntu-22.04 and macOS 14.5." \
    'Do you want me to delete `old.py`? It is unused.' \
    "Should we ship it? I recommend yes." \
    "Is it OK if I force the rebuild? It takes an hour." \
    "Ready for me to merge? Everything is green." \
    $'Which one should I use?\n\n1. keep the old file\n2. move it to the trash\n\nI recommend 2.' \
    $'Which one should I use?\nkeep the old file\nmove it to the trash\narchive it\nI recommend the second.' \
    $'**Decisions:** I kept the old API.\n\nShould I merge it?' \
    $'Delete these two branches?\n\n- old-cache\n- old-queue' \
    $'Which of these?\n\n- old-cache\n- old-queue' \
    $'要删掉这两个分支吗？\n\n- old-cache\n- old-queue' \
    "我可以现在合并吗？我建议合并。" \
    $'The steps are done.\n\nNext:\n- tag the build\n- write the note\n\nShould I proceed?' \
    "检查都过了。需要我合并吗？我建议合并。" \
    $'## Result\n\nNEEDS INPUT: which account should publish it'; do
    echo "message: $m"
    [ "$(long "$m")" = 2 ]
  done
}

@test "reports, courtesy and questions that are not to him ring once" {
  local m
  for m in \
    "All 12 tests pass and the PR is merged." \
    "Why did it fail? The cache was stale. I removed it and the run is green." \
    "Done. Anything else?" \
    "Done. Let me know if you have any questions." \
    "改好了。还有别的需要吗？" \
    "改好了。還有別的需要嗎？" \
    "改好了。還需要其他調整嗎？" \
    $'Fixed and pushed.\n\n**What changed?**\n- the cache key\n- the retry count' \
    $'## Why did it fail?\n\n- a stale cache\n- a missing flag' \
    $'**Should we upgrade jq?** Yes, and I did.\n\n- jq 1.7\n- tests green\n\nPushed.\nMerged.' \
    $'Can you reproduce it locally? Yes, with these steps:\n\n1. clone\n2. run\n\nIt fails on the second run.\nThe fix is in.' \
    $'You asked: should we keep the cache?\nNo. I removed it.\n\n- one file\n\nAll green.' \
    $'Should we keep the cache? It was stale.\nI removed it.\nThe build passed.\nThe docs are updated.\nMerged.' \
    "Done. Is there anything you'd like me to change?" \
    'I fixed the check that asks "Do you want to continue?" so it no longer blocks.' \
    $'Fixed. The log line was:\n\n```\nShould I retry?\n```' \
    $'Merged.\n\nRunning:\nr3 [10:00] Check whether we should retry?\n\nNext:\nn5 Which account publishes, is still open?' \
    "See https://example.com/search?q=a for the source."; do
    echo "message: $m"
    [ "$(long "$m")" = 1 ]
  done
}

@test "a new item waiting on him rings twice; the same list again does not; the first list seen is the baseline" {
  local tail=$'Running:\nr2 [10:00] Something\n\nNext:\nn5 Old item.\n  file:///x/n5.md\n\nLedger: /x/ledger.md'
  prompt "$(job_note completed)"; stop $'Started.\n\n'"$tail"; [ "$(bells)" = 1 ]
  at 1100
  prompt "$(job_note completed)"; stop $'Finished.\n\n'"$tail"; [ "$(bells)" = 1 ]
  at 1200
  prompt "$(job_note completed)"
  stop $'Finished.\n\nNext:\nn5 Old item.\nn6 The release of example/repo needs your word.'
  [ "$(bells)" = 2 ]
  at 1300
  prompt "$(job_note completed)"
  stop $'Again.\n\nNext:\nn5 Old item.\nn6 The release of example/repo needs your word.'
  [ "$(bells)" = 1 ]
}

@test "a new thread waiting on him counts, in the threaded and the bold forms of the list" {
  prompt "$(job_note completed)"; stop $'Ok.\n\nRunning:\nr1 [10:00] x'; [ "$(bells)" = 1 ]
  at 1100
  prompt "$(job_note completed)"
  stop $'Ok.\n\nWaiting on you: (1)\nthread kind-arm [waiting-on-you] Kind on arm\n  question: which runner\n  briefing: MISSING'
  [ "$(bells)" = 2 ]
  at 1200
  prompt "$(job_note completed)"; stop $'Ok.\n\n**Next:**\n**n9** A thing only you can do.'; [ "$(bells)" = 2 ]
}

# ---- wakes ---------------------------------------------------------------------------------------------------------------

# a ccxp-agent reply: the real ledger tail, every line numbered by the real filter (agent-pairing/line-numbers.md)
numbered() { CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger/ledger.json" bash "$REPO_ROOT/agent-pairing/scripts/line-counter.sh" number; }
ledger() { CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger/ledger.json" bash "$REPO_ROOT/hud/scripts/ledger.sh" "$@"; }
reply() { printf '%s\n%s\n' "$1" "$(ledger reply --no-footer)" | numbered; }

@test "numbered ccxp-agent replies: a question, a new Next item and NEEDS INPUT still ring twice, each once" {
  # owner <seconds> <body>: a long turn he started
  owner() { prompt "go"; at "$1"; stop "$(reply "$2")"; }
  ledger next add "Pick the release name" >/dev/null 2>&1
  owner 1100 "All green."; [ "$(bells)" = 1 ]        # the first list seen is the baseline
  owner 1300 "Should I merge it?"; [ "$(bells)" = 2 ]
  prompt "[idle-wake]"; stop "$(reply "Should I merge it?")"; [ "$(bells)" = 0 ]  # same question, other line numbers
  ledger next add "Choose an account" >/dev/null 2>&1
  at 1400
  prompt "[idle-wake]"; stop "$(reply "Nothing new.")"; [ "$(bells)" = 2 ]
  prompt "[idle-wake]"; stop "$(reply "Nothing new.")"; [ "$(bells)" = 0 ]
  owner 1600 "NEEDS INPUT: which account should publish it"; [ "$(bells)" = 2 ]
}

@test "a waiting thread is remembered without its name" {
  prompt "x"; at 1100
  stop $'Done.\n\nWaiting on you: (1)\nthread secret-plan [waiting-on-you] Secret plan\n  question: go?'
  run grep -q secret "$CCXP_BELL_STATE_DIR/s1.json"
  [ "$status" -eq 1 ]
  grep -qE '"seen":\["[0-9]+:[0-9]+"\]' "$CCXP_BELL_STATE_DIR/s1.json"
}

@test "a turn an asyncRewake hook starts (a bus note) is a wake: silent unless it asks him" {
  local note=$'<task-notification>\n<summary>Stop hook feedback</summary>\n</task-notification>\n<system-reminder>\nA note arrived on the bus: x\n</system-reminder>'
  prompt "$note"; stop "Noted." '{"stop_hook_active": true}'; [ "$(bells)" = 0 ]
  prompt "$note"; stop "Another session asks. Should the deploy wait?" '{"stop_hook_active": true}'; [ "$(bells)" = 2 ]
}

@test "a quick wake that found nothing is silent" {
  local p
  for p in "[idle-wake]" "/autopilot on" "<<autonomous-loop-dynamic>>" "<<autonomous-loop>>"; do
    echo "prompt: $p"
    prompt "$p"; stop "Nothing to do."
    [ "$(bells)" = 0 ]
  done
}

@test "a tick of a scheduled prompt is a wake: the Stop before it listed it in session_crons" {
  prompt "set up the loop"
  stop "Scheduled." '{"session_crons": [{"id": "a", "recurring": true, "prompt": "Check the build. Should I?"}]}'
  at 1500
  prompt "Check the build. Should I?"
  stop "Nothing new." '{"session_crons": [{"id": "a", "recurring": true, "prompt": "Check the build. Should I?"}]}'
  [ "$(bells)" = 0 ]
  # a one-shot wake is gone from the list when it fires: the Stop before it is what counts
  at 1600
  prompt "arm it"; stop "Armed." '{"session_crons": [{"id": "b", "recurring": false, "prompt": "look at the queue"}]}'
  at 2000
  prompt "look at the queue"; stop "Empty."; [ "$(bells)" = 0 ]
}

@test "a wake with a question rings twice, but the same question does not ring again on the next tick" {
  prompt "[idle-wake]"; stop "CI is red on main. Should I revert the last merge?"; [ "$(bells)" = 2 ]
  at 1900
  prompt "[idle-wake]"; stop "CI is red on main. Should I revert the last merge?"; [ "$(bells)" = 0 ]
}

@test "once he has typed something, the same question is a new request" {
  prompt "go"; at 1100; stop "Should I merge it?"; [ "$(bells)" = 2 ]
  at 1200
  prompt "look again"; at 1300; stop "Should I merge it?"; [ "$(bells)" = 2 ]
  # a finished job in between is not him
  at 1400
  prompt "$(job_note completed)"; stop "Should I merge it?"; [ "$(bells)" = 1 ]
}

@test "a wake that did long work rings once" {
  prompt "[idle-wake]"; at 1300; stop "Fixed the red run."; [ "$(bells)" = 1 ]
}

# ---- Claude Code is waiting ------------------------------------------------------------------------------------------------

@test "a permission prompt or a question dialog rings twice, also in a quick turn" {
  local t
  for t in permission_prompt elicitation_dialog elicitation_url_dialog agent_needs_input; do
    echo "type: $t"
    CCXP_BELL_STATE_DIR="$(mktemp -d "$BATS_TEST_TMPDIR/n.XXXXXX")"; export CCXP_BELL_STATE_DIR
    prompt "run it"; at 1007; notify "$t"; [ "$(bells)" = 2 ]
    at 1000
  done
}

@test "other notification types are silent" {
  prompt "run it"
  local t
  for t in idle_prompt auth_success elicitation_complete elicitation_response agent_completed plugin_notification; do
    echo "type: $t"
    notify "$t"; [ "$(bells)" = 0 ]
  done
}

@test "one dialog rings once; a later dialog of the same turn rings again" {
  prompt "run it"; at 1007
  notify permission_prompt; [ "$(bells)" = 2 ]
  at 1008; notify permission_prompt; [ "$(bells)" = 0 ]
  at 1020; notify permission_prompt; [ "$(bells)" = 2 ]
}

@test "a dialog right after a one-bell finish still rings twice; right after a two-bell Stop it does not" {
  prompt "$(job_note completed)"; stop "Done."; [ "$(bells)" = 1 ]
  at 1002; notify permission_prompt; [ "$(bells)" = 2 ]
  at 1100
  prompt "$(job_note completed)"; stop "Should I merge it?"; [ "$(bells)" = 2 ]
  at 1102; notify agent_needs_input; [ "$(bells)" = 0 ]
}

@test "after he answered a dialog, a quick finish is silent and a long one rings" {
  prompt "run it"; at 1300; notify permission_prompt; [ "$(bells)" = 2 ]
  at 1310; stop "Done."; [ "$(bells)" = 0 ]
  prompt "run more"; at 1320; notify permission_prompt
  at 1500; stop "Done."; [ "$(bells)" = 1 ]
}

# ---- night and one a minute ------------------------------------------------------------------------------------------------

# fresh: a session of its own, so that one case's last bell does not hold back the next
fresh() { CCXP_BELL_STATE_DIR="$(mktemp -d "$BATS_TEST_TMPDIR/f.XXXXXX")"; export CCXP_BELL_STATE_DIR; }

@test "from 23:00 to 07:00 local time nothing rings; the minute before and from 07:00 it does" {
  export TZ=UTC
  local t
  for t in 82800 86400 97200 111599; do # 23:00:00, 00:00, 03:00, 06:59:59
    echo "epoch: $t"
    fresh; at "$t"; prompt "$(job_note completed)"; stop "Done."; [ "$(bells)" = 0 ]
    fresh; at "$t"; prompt "$(job_note completed)"; stop "Should I merge it?"; [ "$(bells)" = 0 ]
    fresh; at "$t"; prompt "run it"; notify permission_prompt; [ "$(bells)" = 0 ]
  done
  for t in 82799 111600; do # 22:59:59, 07:00:00
    echo "epoch: $t"
    fresh; at "$t"; prompt "$(job_note completed)"; stop "Done."; [ "$(bells)" = 1 ]
    fresh; at "$t"; prompt "run it"; notify permission_prompt; [ "$(bells)" = 2 ]
  done
  # the night is the local one: 23:00 UTC is 11:00 twelve hours to the east
  export TZ=DAY-12
  fresh; at 82800; prompt "$(job_note completed)"; stop "Done."; [ "$(bells)" = 1 ]
}

@test "what did not ring at night rings when it is seen again in the morning" {
  export TZ=UTC
  at 72000; prompt "go"; at 72100; stop $'Ok.\n\nNext:\nn1 Old item.'; [ "$(bells)" = 1 ]
  at 97200; prompt "[idle-wake]"; stop $'CI is red. Should I revert it?\n\nNext:\nn1 Old item.'; [ "$(bells)" = 0 ]
  at 97300; prompt "[idle-wake]"; stop $'Checked.\n\nNext:\nn1 Old item.\nn2 New item.'; [ "$(bells)" = 0 ]
  at 111600; prompt "[idle-wake]"; stop $'Still so.\n\nNext:\nn1 Old item.\nn2 New item.'; [ "$(bells)" = 2 ]
  at 111700; prompt "[idle-wake]"; stop "CI is red. Should I revert it?"; [ "$(bells)" = 2 ]
}

@test "jobs that finish within a minute of a bell are silent" {
  prompt "$(job_note completed)"; stop "One."; [ "$(bells)" = 1 ]
  at 1030; prompt "$(job_note completed)"; stop "Two."; [ "$(bells)" = 0 ]
  at 1059; prompt "$(job_note completed)"; stop "Three."; [ "$(bells)" = 0 ]
  at 1060; prompt "$(job_note completed)"; stop "Four."; [ "$(bells)" = 1 ]
}

@test "needed wins over finished: two bells still ring after one, and then nothing for a minute" {
  prompt "$(job_note completed)"; stop "One."; [ "$(bells)" = 1 ]
  at 1010; prompt "$(job_note completed)"; stop "Two. Should I merge it?"; [ "$(bells)" = 2 ]
  at 1020; prompt "$(job_note completed)"; stop "Three. Should I tag it?"; [ "$(bells)" = 0 ]
  at 1030; prompt "$(job_note completed)"; stop "Four."; [ "$(bells)" = 0 ]
  at 1070; prompt "$(job_note completed)"; stop "Five. Should I stop?"; [ "$(bells)" = 2 ]
}

@test "a finished job right after a dialog is silent; the next dialog still rings" {
  prompt "run it"; at 1007; notify permission_prompt; [ "$(bells)" = 2 ]
  at 1030; prompt "$(job_note completed)"; stop "Done."; [ "$(bells)" = 0 ]
  at 1040; notify permission_prompt; [ "$(bells)" = 2 ]
}

@test "a question or item held by the minute rule rings when a later answer shows it again" {
  prompt "$(job_note completed)"; stop $'Ok.\n\nNext:\nn1 Old item.'; [ "$(bells)" = 1 ]
  at 1100; prompt "$(job_note completed)"; stop $'Should I merge it?\n\nNext:\nn1 Old item.'; [ "$(bells)" = 2 ]
  at 1130; prompt "$(job_note completed)"; stop $'Should I tag it?\n\nNext:\nn1 Old item.'; [ "$(bells)" = 0 ]
  at 1700; prompt "[idle-wake]"; stop $'Should I tag it?\n\nNext:\nn1 Old item.'; [ "$(bells)" = 2 ]
  at 1730; prompt "[idle-wake]"; stop $'Same.\n\nNext:\nn1 Old item.\nn2 New item.'; [ "$(bells)" = 0 ]
  at 2400; prompt "[idle-wake]"; stop $'Same.\n\nNext:\nn1 Old item.\nn2 New item.'; [ "$(bells)" = 2 ]
}

@test "an item he saw in a quick turn at night does not ring in the morning" {
  export TZ=UTC
  at 72000; prompt "go"; at 72100; stop $'Ok.\n\nNext:\nn1 Old item.'; [ "$(bells)" = 1 ]
  at 84600; prompt "add it"; at 84605; stop $'Added.\n\nNext:\nn1 Old item.\nn2 New item.'; [ "$(bells)" = 0 ]
  at 118800; prompt "$(job_note completed)"; stop $'Done.\n\nNext:\nn1 Old item.\nn2 New item.'; [ "$(bells)" = 1 ]
}

@test "a question mark inside inline code asks him nothing; a question that names code does" {
  prompt "how"; at 1005; stop 'The exit status is in `$?`'; [ "$(bells)" = 0 ]
  prompt "which pattern"; at 1010; stop 'Use `.*?`.'; [ "$(bells)" = 0 ]
  prompt "clean up"; at 1015; stop 'Should I delete `old.txt`?'; [ "$(bells)" = 2 ]
}

# ---- never twice, never from the wrong place -------------------------------------------------------------------------------

@test "a repeated Stop is silent, with or without stop_hook_active" {
  prompt "x"; at 1100
  stop "Done."; [ "$(bells)" = 1 ]
  stop "Done."; [ "$(bells)" = 0 ]
  at 1200
  stop "Done."; [ "$(bells)" = 0 ]
  stop "Done, really." '{"stop_hook_active": true}'; [ "$(bells)" = 0 ]
}

@test "a turn another Stop hook kept going rings at its real end when nothing rang yet" {
  prompt "x"; at 1010
  stop "Done."; [ "$(bells)" = 0 ]
  at 1200
  stop "Now it is done." '{"stop_hook_active": true}'; [ "$(bells)" = 1 ]
}

@test "a Stop that no prompt announced is silent" {
  stop "A note arrived."; [ "$(bells)" = 0 ]
  prompt "x"; stop "Done."
  at 5000
  stop "A note arrived. Shall I answer it?"; [ "$(bells)" = 0 ]
}

@test "a message typed while the turn runs keeps the turn's start" {
  prompt "long work" same
  at 1090
  prompt "and also this" same
  at 1100
  PID_N=0
  FIRST="$(stop_json "Done." '{"prompt_id": "same"}' | "$HOOK" ring)"; SECOND=""
  [ "$(bells)" = 1 ]
}

@test "a sub-agent never rings" {
  prompt "x"; at 1100
  stop "Done?" '{"agent_id": "a1", "agent_type": "Explore"}'
  [ "$(bells)" = 0 ]
}

@test "a permission prompt raised on behalf of a sub-agent still rings: it is he who is asked" {
  prompt "x"
  local j
  j="$(note_json permission_prompt | jq -c '. + {agent_id: "a1", agent_type: "Explore"}')"
  FIRST="$(printf '%s' "$j" | "$HOOK" ring)"; SECOND="$(printf '%s' "$j" | "$HOOK" again)"
  [ "$(bells)" = 2 ]
}

@test "a main session started with --agent is not a sub-agent" {
  prompt "x"; at 1100
  stop "Done." '{"agent_type": "ccxp-agent"}'
  [ "$(bells)" = 1 ]
}

@test "headless and detached sessions never ring and write no state" {
  local v
  for v in CLAUDE_CODE_ENTRYPOINT=sdk-cli CLAUDE_CODE_SESSION_ATTENDED=0 CLAUDE_JOB_DIR=/x/jobs/1 CLAUDE_CODE_SESSION_KIND=bg; do
    echo "env: $v"
    export "${v?}"
    prompt "$(job_note completed)"; stop "Should I?"; [ "$(bells)" = 0 ]
    notify permission_prompt; [ "$(bells)" = 0 ]
    [ ! -e "$CCXP_BELL_STATE_DIR" ]
    unset "${v%%=*}"
  done
  export CLAUDE_CODE_ENTRYPOINT=cli CLAUDE_CODE_SESSION_ATTENDED=1
  prompt "$(job_note completed)"; stop "Ok."; [ "$(bells)" = 1 ]
}

# ---- the switch --------------------------------------------------------------------------------------------------------------

@test "CCXP_BELL=0 is read at the moment of ringing" {
  local v
  prompt "x"; at 1100
  for v in 0 off no false; do
    export CCXP_BELL="$v"
    stop "Should I?"; [ "$(bells)" = 0 ]
    notify permission_prompt; [ "$(bells)" = 0 ]
  done
  export CCXP_BELL=1
  stop "Should I?"; [ "$(bells)" = 2 ]
}

# ---- best effort -------------------------------------------------------------------------------------------------------------

# silent <mode> <stdin>: exit 0, nothing on stdout or stderr
silent() { run bash -c 'printf "%s" "$2" | "$0" "$1" 2>&1' "$HOOK" "$1" "$2"; [ "$status" -eq 0 ] && [ -z "$output" ]; }

@test "broken or empty input is silent for every mode" {
  local m i
  for m in start ring again nonsense; do
    for i in "" "not json" "[]" '"x"' '{}' '{"session_id":"s1"}' '{"session_id":"../../x","hook_event_name":"Stop"}' \
      '{"session_id":"s1","hook_event_name":"Stop","last_assistant_message":7,"session_crons":"x"}'; do
      echo "mode: $m input: $i"
      silent "$m" "$i"
    done
  done
}

@test "a broken state file is replaced, not fatal" {
  mkdir -p "$CCXP_BELL_STATE_DIR"
  printf 'garbage' >"$CCXP_BELL_STATE_DIR/s1.json"
  silent ring "$(stop_json "Done.")"
  printf '{"turn":"x","seen":3}' >"$CCXP_BELL_STATE_DIR/s1.json"
  silent ring "$(stop_json "Done.")"
  prompt "x"; at 1100; stop "Done."; [ "$(bells)" = 1 ]
}

@test "a state folder that cannot be made is silent" {
  printf 'a file' >"$BATS_TEST_TMPDIR/blocked"
  export CCXP_BELL_STATE_DIR="$BATS_TEST_TMPDIR/blocked/bell"
  silent start '{"session_id":"s1","hook_event_name":"UserPromptSubmit","prompt":"x"}'
  silent ring "$(stop_json "Done.")"
  silent again "$(stop_json "Should I?")"
}

@test "without jq the hook is silent" {
  mkdir -p "$BATS_TEST_TMPDIR/nojq"
  local m
  for m in start ring again; do
    run env PATH="$BATS_TEST_TMPDIR/nojq" "$BASH" "$HOOK" "$m" <<<'{"session_id":"s1","hook_event_name":"Stop"}'
    [ "$status" -eq 0 ]
    [ -z "$output" ]
  done
}

@test "a held lock means silence; a stale one is cleared" {
  prompt "x"; at 1100
  mkdir "$CCXP_BELL_STATE_DIR/s1.lock"
  stop "Done."; [ "$(bells)" = 0 ]
  touch -t 202001010000 "$CCXP_BELL_STATE_DIR/s1.lock"
  stop "Done."; [ "$(bells)" = 1 ]
}

@test "the state file holds no text of the conversation and is mode 600" {
  prompt "my secret plan"; at 1100
  stop "Should I send the secret plan?" '{"session_crons": [{"prompt": "secret tick"}]}'
  run grep -q secret "$CCXP_BELL_STATE_DIR/s1.json"
  [ "$status" -eq 1 ]
  [ -n "$(find "$CCXP_BELL_STATE_DIR/s1.json" -perm 600)" ]
}

@test "without CCXP_BELL_STATE_DIR the state lives under the profile's state folder" {
  unset CCXP_BELL_STATE_DIR
  prompt "x"
  [ -f "$CLAUDE_CONFIG_DIR/state/bell/s1.json" ]
}

# ---- wiring --------------------------------------------------------------------------------------------------------------------

@test "hooks.json: the bell is added after the present hooks, never async, two entries where two bells can ring" {
  local H="$REPO_ROOT/hooks/hooks.json"
  jq -e '.hooks.UserPromptSubmit[-1].hooks | map(.command) == ["\"${CLAUDE_PLUGIN_ROOT}/hooks/bell.sh\" start"]' "$H"
  local e
  for e in Stop Notification; do
    jq -e --arg e "$e" '.hooks[$e][-1].hooks | map(.command) == ["\"${CLAUDE_PLUGIN_ROOT}/hooks/bell.sh\" ring", "\"${CLAUDE_PLUGIN_ROOT}/hooks/bell.sh\" again"]' "$H"
    jq -e --arg e "$e" '.hooks[$e][-1].hooks | all((.async // false) == false and (.asyncRewake // false) == false and .timeout == 5)' "$H"
  done
  jq -e '.hooks.Notification[-1].matcher == "permission_prompt|elicitation_dialog|elicitation_url_dialog|agent_needs_input"' "$H"
}
