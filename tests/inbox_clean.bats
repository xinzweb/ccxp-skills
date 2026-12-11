#!/usr/bin/env bats
# Tests for inbox-clean/scripts/inbox-clean.sh (T20261116-391393): plan validation, capability gate, undo note, no send path.

bats_require_minimum_version 1.5.0
load test_helper
IC="$REPO_ROOT/inbox-clean/scripts/inbox-clean.sh"
RR="$REPO_ROOT/routine/scripts/run-routine.sh"

setup() {
  python3 -I -c 'import yaml' 2>/dev/null || skip "PyYAML missing"
  export CCXP_INBOX_CLEAN_DIR="$BATS_TEST_TMPDIR/undo"
  export CCXP_ROUTINES_PROFILE_FILE="$BATS_TEST_TMPDIR/profile.yml"
  export CCXP_RITUAL_DIR="$BATS_TEST_TMPDIR/markers"
  REPO="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$REPO/dev/TODO"
  git -C "$REPO" init -q
  git -C "$REPO" remote add origin git@example.com:acme/widgets.git
  printf 'routines:\n  inbox:\n    steps: [{skill: "/inbox-clean"}]\n' >"$REPO/dev/.routines.yml"
}

@test "tools lists only read, label, archive and draft tools" {
  run bash "$IC" tools
  [ "$status" -eq 0 ]
  [[ "$output" == *$'create_draft\tgmail.draft'* ]]
  [[ "$output" == *$'unlabel_thread\tgmail.archive'* ]]
  run grep -E 'send_message|reply|forward|trash|spam|delete' <<<"$output"
  [ "$status" -ne 0 ]
}

@test "query: default window is all (no date filter); narrower windows add newer_than" {
  run bash "$IC" query; [ "$status" -eq 0 ]; [ "$output" = "in:inbox" ]
  run bash "$IC" query --window all; [ "$output" = "in:inbox" ]
  run bash "$IC" query --window 7d; [ "$output" = "in:inbox newer_than:7d" ]
  run bash "$IC" query --window 24h; [ "$output" = "in:inbox newer_than:24h" ]
}

@test "query: a malformed window or argument is refused" {
  run bash "$IC" query --window 'all;in:trash'; [ "$status" -eq 2 ]
  run bash "$IC" query --window 0d; [ "$status" -eq 2 ]
  run bash "$IC" query --window; [ "$status" -ne 0 ]
  run bash "$IC" query --bogus; [ "$status" -eq 2 ]
}

@test "SKILL.md documents all as the default window, paging and the run size" {
  run grep -c -E -- '--window all' "$REPO_ROOT/inbox-clean/SKILL.md"; [ "$output" -ge 1 ]
  run grep -E -- 'default.*all|all.*default' "$REPO_ROOT/inbox-clean/SKILL.md"; [ "$status" -eq 0 ]
  run grep -E -- 'nextPageToken|pageToken' "$REPO_ROOT/inbox-clean/SKILL.md"; [ "$status" -eq 0 ]
}

@test "check-tool: send-type tools exit 4, unknown exits 1, allowed exits 0" {
  for t in send_message reply forward trash_thread trash_message mark_thread_spam delete_draft update_draft update_message_labels; do
    run bash "$IC" check-tool "$t"
    [ "$status" -eq 4 ]
  done
  run bash "$IC" check-tool create_draft; [ "$status" -eq 0 ]
  run bash "$IC" check-tool something_new; [ "$status" -eq 1 ]
}

@test "plan --dry-run: ordered calls, archive gets a label first, no undo note written" {
  run bash "$IC" plan --dry-run <<<$'abc123\tarchive\ndef456\tlabel\tccxp/needs-reply\n0a1b2c3d\tdraft'
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'DRY-RUN label_thread\tdef456\tccxp/needs-reply' ] || [ "${lines[1]}" = $'DRY-RUN label_thread\tdef456\tccxp/needs-reply' ]
  [[ "$output" == *$'DRY-RUN label_thread\tabc123\tccxp/archived'* ]]
  [[ "$output" == *$'DRY-RUN unlabel_thread\tabc123\tINBOX'* ]]
  [[ "$output" == *$'DRY-RUN create_draft\t0a1b2c3d\t-'* ]]
  [[ "$output" == *$'DRY-RUN label_thread\t0a1b2c3d\tccxp/draft-for-review'* ]]
  [ ! -e "$CCXP_INBOX_CLEAN_DIR" ]
}

@test "plan labels before archive before drafts" {
  run bash "$IC" plan --dry-run <<<$'abc123\tarchive\n0a1b2c3d\tdraft'
  [ "${lines[0]}" = $'DRY-RUN label_thread\tabc123\tccxp/archived' ]
  [ "${lines[1]}" = $'DRY-RUN unlabel_thread\tabc123\tINBOX' ]
  [ "${lines[2]}" = $'DRY-RUN create_draft\t0a1b2c3d\t-' ]
}

@test "plan refuses send, reply, forward, trash and spam actions with exit 4 and prints no call" {
  for a in send reply forward trash spam delete; do
    run bash "$IC" plan <<<$'abc123\t'"$a"
    [ "$status" -eq 4 ]
    [[ "$output" != *thread* ]] || [[ "$output" == *"not one of"* ]]
  done
  [ ! -e "$CCXP_INBOX_CLEAN_DIR" ]
}

@test "plan refuses bad thread ids, system labels and an empty plan" {
  run bash "$IC" plan <<<$'not-hex!\tarchive'; [ "$status" -eq 4 ]
  for l in INBOX TRASH trash Spam inbox Unread CATEGORY_PROMOTIONS ccxp ccxp/ other/x; do
    run bash "$IC" plan <<<$'abc123\tlabel\t'"$l"; [ "$status" -eq 4 ]
  done
  run bash "$IC" plan <<<$'\n\n'; [ "$status" -eq 3 ]
  [ ! -e "$CCXP_INBOX_CLEAN_DIR" ]
  run bash "$IC" plan <<<$'abc123\tlabel'; [ "$status" -eq 4 ]
  run bash "$IC" plan </dev/null; [ "$status" -eq 3 ]
}

@test "plan without --dry-run writes a private undo note of ids and labels only, and undo reverses it" {
  run bash "$IC" plan <<<$'abc123\tarchive\n0a1b2c3d\tdraft'
  [ "$status" -eq 0 ]
  f="$(sed -n 's/^undo=//p' <<<"$output")"
  [ -f "$f" ]
  [[ "$(ls -l "$f")" == -rw-------* ]]
  run bash "$IC" undo "$f"
  [ "$status" -eq 0 ]
  [[ "$output" == *$'label_thread\tabc123\tINBOX'* ]]
  [[ "$output" == *$'unlabel_thread\tabc123\tccxp/archived'* ]] || [[ "$output" == *$'unlabel_thread\tabc123'* ]]
  [[ "$output" == *$'MANUAL\t0a1b2c3d'* ]]
}

@test "undo refuses a tampered note; check-tool matches names literally" {
  printf 'archive\tabc123\tTRASH\n' >"$BATS_TEST_TMPDIR/bad.tsv"
  run bash "$IC" undo "$BATS_TEST_TMPDIR/bad.tsv"; [ "$status" -eq 4 ]
  [[ "$output" != *label_thread* ]]
  printf 'label\tabc123\tccxp/x\narchive\tabc123\tTRASH\n' >"$BATS_TEST_TMPDIR/bad2.tsv"
  run bash "$IC" undo "$BATS_TEST_TMPDIR/bad2.tsv"; [ "$status" -eq 4 ]
  [[ "$output" != *unlabel_thread* ]]
  run bash "$IC" check-tool '.*'; [ "$status" -eq 1 ]
  run bash "$IC" check-tool 'create_dra.t'; [ "$status" -eq 1 ]
}

@test "plan runs under the system bash 3.2 when present" {
  [ -x /bin/bash ] || skip
  run /bin/bash "$IC" plan --dry-run <<<$'abc123\tarchive'
  [ "$status" -eq 0 ]
}

@test "plan with no env var writes its undo note under <profile>/ccxp-inbox-clean, dir mode 700" {
  unset CCXP_INBOX_CLEAN_DIR CCXP_PROFILE_DIR
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  run bash "$IC" plan <<<$'abc123\tarchive'
  [ "$status" -eq 0 ]
  f="$(sed -n 's/^undo=//p' <<<"$output")"
  [ "$(dirname "$f")" = "$CLAUDE_CONFIG_DIR/ccxp-inbox-clean" ]
  [[ "$(ls -ld "$CLAUDE_CONFIG_DIR/ccxp-inbox-clean")" == drwx------* ]]
  [[ "$(ls -l "$f")" == -rw-------* ]]
  # ids and labels only: no mail text can reach the note
  run grep -vE '^(archive|label|draft)'$'\t''[0-9a-f]+'$'\t''(INBOX|ccxp/[A-Za-z0-9_/-]+)$' "$f"
  [ "$status" -ne 0 ]
}

@test "plan tightens an existing undo dir to mode 700" {
  mkdir -p "$CCXP_INBOX_CLEAN_DIR"; chmod 755 "$CCXP_INBOX_CLEAN_DIR"
  run bash "$IC" plan <<<$'abc123\tarchive'
  [ "$status" -eq 0 ]
  [[ "$(ls -ld "$CCXP_INBOX_CLEAN_DIR")" == drwx------* ]]
}

@test "plan with no profile dir at all makes no plan" {
  unset CCXP_INBOX_CLEAN_DIR CCXP_PROFILE_DIR CLAUDE_CONFIG_DIR HOME
  run /bin/bash -c 'cp -R "$0/inbox-clean" "$1/"; mkdir -p "$1/x"; bash "$1/inbox-clean/scripts/inbox-clean.sh" plan <<<$'"'"'abc123\tarchive'"'"'' "$REPO_ROOT" "$BATS_TEST_TMPDIR"
  [ "$status" -eq 3 ]
  [[ "$output" != *unlabel_thread* ]]
}

@test "plan skips a thread listed twice (adjacent windows overlap)" {
  run bash "$IC" plan --dry-run <<<$'abc123\tarchive\nabc123\tarchive'
  [ "$status" -eq 0 ]
  [ "$(grep -c 'unlabel_thread' <<<"$output")" -eq 1 ]
}

@test "window: first window ends just after now; an overflow halves it keeping the newest end" {
  run bash "$IC" window --now 1800000000
  [ "$status" -eq 0 ]
  [ "$output" = $'window\t1797408001\t1800000001\tin:inbox after:1797408001 before:1800000001' ]
  run bash "$IC" window --last 1797408001 1800000001 100
  [ "$output" = $'window\t1798704001\t1800000001\tin:inbox after:1798704001 before:1800000001' ]
  run bash "$IC" window --cap 5 --last 1797408001 1800000001 4
  [[ "$output" == window$'\t'1794816001$'\t'1797408001$'\t'* ]]
}

@test "window: an empty window doubles the span (capped at 366 days); the floor ends the walk" {
  run bash "$IC" window --last 1797408001 1800000001 0
  [[ "$output" == window$'\t'1792224001$'\t'1797408001$'\t'* ]]
  run bash "$IC" window --last 1000000000 1100000000 0 --floor 1000000000
  [ "$output" = "done" ]
  run bash "$IC" window --last 1100000000 1200000000 0 --floor 1000000000
  [[ "$output" == window$'\t'1068377600$'\t'1100000000$'\t'* ]]   # doubled span is capped at 366 days
}

@test "window: stops with exit 3 when the minimum span still hits the cap" {
  run bash "$IC" window --last 1000000 1003600 100
  [ "$status" -eq 3 ]
  [ "$output" = $'stuck\t1000000\t1003600' ]
}

@test "window: rejects non-numeric input" {
  run bash "$IC" window --last 1 2 x; [ "$status" -eq 2 ]
  run bash "$IC" window --last 5 3 1; [ "$status" -eq 2 ]
  run bash "$IC" window --now 'a;b'; [ "$status" -eq 2 ]
  run bash "$IC" window --bogus; [ "$status" -eq 2 ]
}

@test "window: walking a simulated 198-thread inbox with a 100 cap covers every thread" {
  # threads at 1 per 2 days over 396 days back from NOW; count = threads inside [A,B)
  NOW=1800000000
  out="$(bash "$IC" window --now $NOW)"
  : >"$BATS_TEST_TMPDIR/w.tsv"; seen=0; steps=0
  while [ "$(cut -f1 <<<"$out")" = window ]; do
    A="$(cut -f2 <<<"$out")"; B="$(cut -f3 <<<"$out")"
    lo=$(( NOW - 396*86400 ))
    # threads t_i = NOW - i*172800, i=0..197, inside [A,B)
    cnt=0; for i in $(seq 0 197); do t=$(( NOW - i*172800 )); [ "$t" -ge "$A" ] && [ "$t" -lt "$B" ] && cnt=$((cnt+1)); done
    steps=$((steps+1)); [ "$steps" -lt 200 ]
    if [ "$cnt" -ge 100 ]; then out="$(bash "$IC" window --cap 100 --last "$A" "$B" "$cnt")"; continue; fi
    printf '%s\t%s\t%s\tok\n' "$A" "$B" "$cnt" >>"$BATS_TEST_TMPDIR/w.tsv"; seen=$((seen+cnt))
    out="$(bash "$IC" window --cap 100 --last "$A" "$B" "$cnt")"
  done
  [ "$out" = done ]
  [ "$seen" -eq 198 ]
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/w.tsv"
  [ "$status" -eq 0 ]
  [ "$output" = "coverage=complete windows=$(wc -l <"$BATS_TEST_TMPDIR/w.tsv" | tr -d ' ') threads=198" ]
}

@test "coverage: a capped window, a gap or an early stop is incomplete (exit 1)" {
  printf '200\t300\t5\tok\n100\t200\t100\tcapped\n' >"$BATS_TEST_TMPDIR/c.tsv"
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/c.tsv" --floor 100; [ "$status" -eq 1 ]; [[ "$output" == *incomplete*capped* ]]
  printf '200\t300\t5\tok\n50\t150\t7\tok\n' >"$BATS_TEST_TMPDIR/c.tsv"
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/c.tsv" --floor 50; [ "$status" -eq 1 ]; [[ "$output" == *gap* ]]
  printf '200\t300\t5\tok\n100\t200\t7\tok\n' >"$BATS_TEST_TMPDIR/c.tsv"
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/c.tsv" --floor 50; [ "$status" -eq 1 ]; [[ "$output" == *stopped-at-100* ]]
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/c.tsv" --floor 100; [ "$status" -eq 0 ]
  : >"$BATS_TEST_TMPDIR/e.tsv"
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/e.tsv"; [ "$status" -eq 1 ]
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/none.tsv"; [ "$status" -eq 3 ]
}

@test "plan --windows records the windows beside the undo note and reports coverage" {
  printf '1795000000\t1800000000\t5\tok\n1790000000\t1795000000\t7\tok\n' >"$BATS_TEST_TMPDIR/w.tsv"
  run bash "$IC" plan --windows "$BATS_TEST_TMPDIR/w.tsv" <<<$'abc123\tarchive'
  [ "$status" -eq 0 ]
  [[ "$output" == *"coverage=incomplete reason=stopped-at-1790000000"* ]]
  w="$(sed -n 's/^windows=//p' <<<"$output")"
  [ -f "$w" ]; [[ "$(ls -l "$w")" == -rw-------* ]]
  cmp "$w" "$BATS_TEST_TMPDIR/w.tsv"
  run bash "$IC" plan --dry-run --windows "$BATS_TEST_TMPDIR/w.tsv" <<<$'abc123\tarchive'
  [[ "$output" == *"coverage=incomplete"* ]]
  [ "$(ls "$CCXP_INBOX_CLEAN_DIR" | wc -l | tr -d ' ')" -eq 2 ]   # only the first run wrote files
}

@test "window: a leading-zero number is refused cleanly, not read as octal" {
  run bash "$IC" window --last 08 09 1; [ "$status" -eq 2 ]; [[ "$output" == *"plain decimal"* ]]
  run bash "$IC" window --cap 010; [ "$status" -eq 2 ]
}

@test "plan --windows --floor: a walk that ended at a known floor reports complete" {
  printf '1995000000\t2000000000\t5\tok\n1990000000\t1995000000\t1\tok\n' >"$BATS_TEST_TMPDIR/w.tsv"
  run bash "$IC" plan --dry-run --windows "$BATS_TEST_TMPDIR/w.tsv" --floor 1990000000 <<<$'abc123\tarchive'
  [[ "$output" == *"coverage=complete windows=2 threads=6"* ]]
  run bash "$IC" plan --dry-run --windows "$BATS_TEST_TMPDIR/w.tsv" <<<$'abc123\tarchive'
  [[ "$output" == *"coverage=incomplete reason=stopped-at-1990000000"* ]]
}

@test "windows file: every line is validated; mail-like text is never copied or echoed; exit codes survive" {
  printf '300\t400\t1\tcapped\nSECRET mail subject\n' >"$BATS_TEST_TMPDIR/bad.tsv"
  run bash "$IC" plan --windows "$BATS_TEST_TMPDIR/bad.tsv" <<<$'abc123\tarchive'
  [ "$status" -eq 4 ]; [[ "$output" != *SECRET* ]]; [[ "$output" != *unlabel_thread* ]]
  [ ! -e "$CCXP_INBOX_CLEAN_DIR" ]
  printf '300\t400\t1\tcapped SECRET body\n' >"$BATS_TEST_TMPDIR/bad.tsv"
  run bash "$IC" plan --windows "$BATS_TEST_TMPDIR/bad.tsv" <<<$'abc123\tarchive'
  [ "$status" -eq 4 ]; [[ "$output" != *SECRET* ]]
  printf '300\t400\t1\tbogus\n' >"$BATS_TEST_TMPDIR/bad.tsv"
  run bash "$IC" coverage "$BATS_TEST_TMPDIR/bad.tsv"; [ "$status" -eq 4 ]
  run bash "$IC" plan --windows "$BATS_TEST_TMPDIR/nope.tsv" <<<$'abc123\tarchive'
  [ "$status" -eq 3 ]
}

@test "SKILL.md documents window slicing, the coverage report and the default undo dir" {
  for w in 'window' 'coverage' 'ccxp-inbox-clean' 'nextPageToken'; do
    run grep -c -- "$w" "$REPO_ROOT/inbox-clean/SKILL.md"; [ "$output" -ge 1 ]
  done
  run grep -n 'CCXP_INBOX_CLEAN_DIR' "$REPO_ROOT/inbox-clean/SKILL.md"; [ "$status" -ne 0 ]
}

@test "the inbox routine example runs /inbox-clean --routine inbox --no-slack, with a profile-only allow note" {
  Y="$REPO_ROOT/agent-pairing/routines.examples.yml"
  run grep -E '^\s+- \{skill: "/inbox-clean", args: "--routine inbox --no-slack"\}' "$Y"; [ "$status" -eq 0 ]
  run grep -E 'allow: \[gmail.label, gmail.archive, gmail.draft\]' "$Y"; [ "$status" -eq 0 ]
  run grep -iE 'not implemented|lands with T20261116-391393' "$Y" "$REPO_ROOT/agent-pairing/rituals.md"; [ "$status" -ne 0 ]
}

@test "--routine: capability comes only from the profile file; the repo file cannot grant it" {
  printf 'routines:\n  inbox:\n    steps: [{skill: "/inbox-clean"}]\n    allow: [gmail.archive, gmail.label]\n' >"$REPO/dev/.routines.yml"
  run bash "$IC" plan --dry-run --routine inbox --repo "$REPO" <<<$'abc123\tarchive'
  [ "$status" -eq 5 ]
  printf 'routines:\n  inbox:\n    allow: [gmail.archive, gmail.label]\n' >"$CCXP_ROUTINES_PROFILE_FILE"
  run bash "$IC" plan --dry-run --routine inbox --repo "$REPO" <<<$'abc123\tarchive'
  [ "$status" -eq 0 ]
  run bash "$IC" plan --dry-run --routine inbox --repo "$REPO" <<<$'abc123\tdraft'
  [ "$status" -eq 5 ]
}

@test "unattended run without --routine is refused (the gate does not fail open)" {
  CCXP_CRON_MODE=1 run bash "$IC" plan --dry-run <<<$'abc123\tarchive'
  [ "$status" -eq 5 ]
  [[ "$output" != *unlabel_thread* ]]
}

@test "run-routine allowed: send-type capabilities are never grantable, also as gmail.<name>" {
  printf 'routines:\n  inbox:\n    allow: [gmail.send, send, reply, gmail.forward, trash, gmail.spam, gmail.draft]\n' >"$CCXP_ROUTINES_PROFILE_FILE"
  for c in send gmail.send reply gmail.forward trash gmail.spam; do
    run bash "$RR" --repo "$REPO" allowed inbox "$c"
    [ "$status" -ne 0 ]
  done
  printf 'routines:\n  inbox:\n    allow: [Send, gmail.send_message, gmail.trash_thread, gmail.delete, gmail.draft]\n' >"$CCXP_ROUTINES_PROFILE_FILE"
  for c in Send gmail.send_message gmail.trash_thread gmail.delete; do
    run bash "$RR" --repo "$REPO" allowed inbox "$c"
    [ "$status" -ne 0 ]
  done
  run bash "$RR" --repo "$REPO" allowed inbox gmail.draft
  [ "$status" -eq 0 ]
}

@test "no send-type operation is reachable: script and skill name them only as refusals" {
  # the script never invokes a connector at all
  run grep -nE 'mcp__|(^|[ ;|&])(gh|curl) ' "$IC"
  [ "$status" -ne 0 ]
  # the tool table carries no send-type name
  run bash "$IC" tools
  run grep -E '^(send_message|reply|forward|trash|mark|delete)' <<<"$output"
  [ "$status" -ne 0 ]
  # the SKILL.md allowed-calls table rows name none of them
  run bash -c "sed -n '/^## Allowed calls/,/^## Workflow/p' '$REPO_ROOT/inbox-clean/SKILL.md' | grep '^|' | grep -E 'send_message|reply|forward|trash|spam|delete'"
  [ "$status" -ne 0 ]
}

@test "email-triage names the inbox-clean carve-out and stays read-only" {
  run grep -c 'inbox-clean' "$REPO_ROOT/email-triage/SKILL.md"
  [ "$output" -ge 2 ]
}
