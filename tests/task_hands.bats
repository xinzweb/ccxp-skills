#!/usr/bin/env bats
# /task hands (T20270101-237186): task/scripts/todo-hands.sh collects what waits for the owner.
# Offline, made-up backlog and ledger; gh is a fake and nothing may be written.
load test_helper

HANDS="$REPO_ROOT/task/scripts/todo-hands.sh"
LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"

setup() {
  W="$BATS_TEST_TMPDIR/w"; mkdir -p "$W/dev/TODO" "$W/dev/JOURNAL" "$W/dev/PARKING" "$BATS_TEST_TMPDIR/gh"; cd "$W"
  export TODO_QUEUE_DIR="$W" SESSION_TODAY=2027-01-05 CCXP_PEER_MODE=0
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json"
  printf '# TODO Queue\n\n' > dev/TODO/queue.md
  printf '[]\n' > "$BATS_TEST_TMPDIR/gh/none.json"
  fake_gh "$BATS_TEST_TMPDIR/gh"
}

# task <n> [frontmatter lines...]: file T20261229-00000<n>, queued in call order
task() {
  local n="$1"; shift
  local id="T20261229-00000$n"
  { echo "---"; echo "status: Open"; for l in "$@"; do echo "$l"; done; echo "---"; echo; echo "# $id: title $n"; } \
    > "dev/TODO/$id-s.md"
  echo "- [$id]($id-s.md): title $n" >> dev/TODO/queue.md
}
ledger() { bash "$LEDGER" "$@" >/dev/null 2>&1; }
# the block of one hand: its header line up to the next header
block() { awk -v k="[$1]" '/^--- / { on = index($0, k) > 0 } on' <<<"$output"; }

@test "nothing raised: one line" {
  task 1
  ledger next done n999 || true
  run bash "$HANDS"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ "$output" == "Nothing is waiting for you ("* ]]
}

@test "without a ledger only the queue is shown, and it says so" {
  task 1 "depends_on: [owner-decision]"
  run bash "$HANDS"
  [ "$status" -eq 0 ]
  grep -qx "No ledger in this session: only QUEUE is shown." <<<"$output"
  grep -qx "Raised: QUEUE 1 | WORK 0 | NEXT 0 -> 1 hands" <<<"$output"
  grep -qx "asks: NOT WRITTEN" <<<"$output"
  grep -qx "No question written: 1 (T20261229-000001)" <<<"$output"
}

@test "without queue.md only WORK and NEXT are shown" {
  task 1 "depends_on: [owner-decision]"
  mv dev/TODO/queue.md dev/queue.old
  ledger thread add colour --title "Paint" --question "Red or blue?"
  ledger thread state colour waiting-on-you
  run bash "$HANDS"
  grep -qx "No dev/TODO/queue.md: only WORK and NEXT." <<<"$output"
  grep -qx "Raised: QUEUE 0 | WORK 1 | NEXT 0 -> 1 hands" <<<"$output"
}

@test "a task, its waiting thread and a Next item that name one id are one hand" {
  task 1 "depends_on: [owner-decision]"
  ledger thread add colour --title "Paint" --question "Red or blue for the door?" --task T20261229-000001
  ledger thread ask colour "Red or blue for the door?"
  ledger next add "T20261229-000001: choose the colour of the door"
  run bash "$HANDS"
  grep -qx "Raised: QUEUE 1 | WORK 1 | NEXT 1 -> 1 hands (2 joined)" <<<"$output"
  grep -q "^where: queue, work:colour, next:n1" <<<"$output"
  grep -qx "asks \[thread colour\]: Red or blue for the door?" <<<"$output"
}

@test "a closed thread is no WORK hand, and a Next item of it says so without counting as settled" {
  ledger next add "choose the colour"
  ledger thread add colour --title "Paint"
  ledger thread alias n1 colour
  ledger thread state colour closed
  run bash "$HANDS"
  grep -qx "Raised: QUEUE 0 | WORK 0 | NEXT 1 -> 1 hands" <<<"$output"
  grep -qx "fact: its thread colour is closed (the item itself is still open)" <<<"$output"
}

@test "the question is read from the task file's own heading" {
  task 1 "depends_on: [owner-decision]"
  printf '\n## Decisions needed\n\nWhich door first?\n' >> dev/TODO/T20261229-000001-s.md
  task 2 "depends_on: [ext:the vendor answers]"
  run bash "$HANDS"
  grep -qx "asks \[task file\]: Which door first?" <<<"$(block T20261229-000001)"
  grep -qx "asks \[entry\]: the vendor answers" <<<"$(block T20261229-000002)"
  ! grep -q "No question written" <<<"$output"
}

@test "deadline first, then how much a hand frees" {
  task 1 "depends_on: [owner-decision]"
  task 2 "depends_on: [owner-decision]"
  task 3 "depends_on: [T20261229-000002]"
  task 4 "depends_on: [owner-decision]" "deadline: 2027-01-07"
  run bash "$HANDS"
  [ "$(grep '^--- ' <<<"$output" | head -3 | grep -o 'T20261229-00000.' | tr '\n' ' ')" = "T20261229-000004 T20261229-000002 T20261229-000001 " ]
  grep -q "deadline: 2027-01-07 (in 2 days)" <<<"$(block T20261229-000004)"
  grep -q "frees: 1 direct / 1 all" <<<"$(block T20261229-000002)"
}

@test "settled facts: done status, all boxes ticked, closed and parked tasks, a newer decision" {
  task 1 "depends_on: [owner-decision]"
  printf '\n- [x] one\n- [x] two\n' >> dev/TODO/T20261229-000001-s.md
  task 2 "depends_on: [owner-decision]"
  sed 's/^status: Open/status: Done/' dev/TODO/T20261229-000002-s.md > x && mv x dev/TODO/T20261229-000002-s.md
  : > dev/JOURNAL/T20261229-000007-gone.md
  : > dev/PARKING/T20261229-000008-later.md
  ledger thread add gone --title "T20261229-000007 old matter" --question "still?"
  ledger thread state gone waiting-on-you
  ledger thread add later --title "T20261229-000008 later matter" --question "still?"
  ledger thread state later waiting-on-you
  ledger decision add "T20261229-000001 takes the red one"
  run bash "$HANDS"
  grep -qx "fact: all 2 boxes of T20261229-000001 are ticked" <<<"$(block T20261229-000001)"
  grep -q "^fact: decision d1 .* names T20261229-000001: T20261229-000001 takes the red one" <<<"$(block T20261229-000001)"
  grep -qx "fact: T20261229-000002 has status Done" <<<"$(block T20261229-000002)"
  grep -qx "fact: T20261229-000007 is closed (dev/JOURNAL/T20261229-000007-gone.md)" <<<"$(block T20261229-000007)"
  grep -qx "fact: T20261229-000008 is parked (dev/PARKING)" <<<"$(block T20261229-000008)"
}

@test "a merged PR is a fact when it was merged after the question, not before" {
  ledger thread add new --title "New" --question "Merge demo/app#5?"
  ledger thread state new waiting-on-you
  ledger thread add old --title "Old" --question "demo/app#6 is in; which next?"
  ledger thread state old waiting-on-you
  printf '{"data":{"p0":{"pullRequest":{"state":"MERGED","mergedAt":"2099-01-01T00:00:00Z"}},"p1":{"pullRequest":{"state":"MERGED","mergedAt":"2020-01-01T00:00:00Z"}}}}\n' \
    > "$BATS_TEST_TMPDIR/gh/api_graphql.json"
  run bash "$HANDS"
  [ "$status" -eq 0 ]
  grep -qx "fact: PR demo/app#5 merged 2099-01-01" <<<"$(block work:new)"
  ! grep -q "^fact:" <<<"$(block work:old)"
  [ "$(grep -c . "$FAKE_GH_LOG")" -eq 1 ]
}

@test "--no-net asks GitHub nothing; a failing gh is named and the hands still print" {
  ledger thread add new --title "New" --question "Merge demo/app#5?"
  ledger thread state new waiting-on-you
  run bash "$HANDS" --no-net
  grep -qx "PR states not read (--no-net)." <<<"$output"
  [ ! -s "$FAKE_GH_LOG" ]
  FAKE_GH_FAIL="api graphql" run bash "$HANDS"
  [ "$status" -eq 0 ]
  grep -qx "PR states not read (gh failed or no network)." <<<"$output"
  grep -q "^asks \[thread new\]:" <<<"$output"
}

@test "a follow-up asked after its task closed is not settled; one asked before is" {
  # the settled one has the lower id, so only a strong fact can move it behind the follow-up
  : > dev/JOURNAL/2099-01-01-T20261229-000007-gone.md
  : > dev/JOURNAL/2020-01-01-T20261229-000008-gone.md
  ledger next add "T20261229-000007 which one?"
  ledger next add "T20261229-000008 shipped: now try it"
  run bash "$HANDS"
  [ "$(grep '^--- ' <<<"$output" | grep -o 'T20261229-00000.' | tr '\n' ' ')" = "T20261229-000008 T20261229-000007 " ]
  grep -qx "fact: T20261229-000008 is closed (dev/JOURNAL/2020-01-01-T20261229-000008-gone.md)" <<<"$(block T20261229-000008)"
  # a hand with a proof is not offered for reading; the follow-up's context would be
  ! grep -q "000007-gone" <<<"$(sed -n '/^Read first:/,/^--- /p' <<<"$output")"
}

@test "several entries are settled only when every one is a merged PR" {
  git init -q -b main .
  git remote add origin https://github.com/demo/app.git
  # the one that is met has the lowest id: only settling it, and neither of the others, moves it last
  task 1 "depends_on: [pr:5]"
  task 2 "depends_on: [pr:5, pr:6]"
  task 3 "depends_on: [pr:5, run:123]"
  printf '{"data":{"p0":{"pullRequest":{"state":"MERGED","mergedAt":"2099-01-01T00:00:00Z"}},"p1":{"pullRequest":{"state":"OPEN"}}}}\n' \
    > "$BATS_TEST_TMPDIR/gh/api_graphql.json"
  run bash "$HANDS"
  [ "$(grep '^--- ' <<<"$output" | grep -o 'T20261229-00000.' | tr '\n' ' ')" = "T20261229-000002 T20261229-000003 T20261229-000001 " ]
}

@test "a Next item goes to the task it names, not to the one its thread links" {
  task 1 "depends_on: [owner-decision]"
  task 2
  ledger thread add colour --title "Paint" --task T20261229-000001
  ledger next add "T20261229-000002: which colour?"
  ledger thread alias n1 colour
  run bash "$HANDS"
  grep -qx "Raised: QUEUE 1 | WORK 0 | NEXT 1 -> 2 hands" <<<"$output"
  grep -qx "says \[next n1\]: T20261229-000002: which colour?" <<<"$(block T20261229-000002)"
}

@test "a heading that still asks is read; one that says it is over is not" {
  task 1 "depends_on: [owner-decision]"
  printf '\n## Open questions (not yet answered)\n\nRed or blue?\n' >> dev/TODO/T20261229-000001-s.md
  task 2 "depends_on: [owner-decision]"
  printf '\n## Decisions needed before this is settled\n\nOne door or two?\n' >> dev/TODO/T20261229-000002-s.md
  task 3 "depends_on: [owner-decision]"
  printf '\n## Open questions (all answered 12-30)\n\nRed it is.\n' >> dev/TODO/T20261229-000003-s.md
  task 4 "depends_on: [owner-decision]"
  printf '\n## Open questions (answered: 1; 2 still open)\n\nWhich lock?\n' >> dev/TODO/T20261229-000004-s.md
  task 5 "depends_on: [owner-decision]"
  printf '\n## Open questions (both answered)\n\nThe brass one.\n' >> dev/TODO/T20261229-000005-s.md
  run bash "$HANDS"
  grep -qx "asks \[task file\]: Red or blue?" <<<"$output"
  grep -qx "asks \[task file\]: One door or two?" <<<"$output"
  grep -qx "asks \[task file\]: Which lock?" <<<"$output"
  grep -qx "No question written: 2 (T20261229-000003, T20261229-000005)" <<<"$output"
}

@test "a pr: entry beside an owner entry keeps the question and does not settle the hand" {
  git init -q -b main .
  git remote add origin https://github.com/demo/app.git
  task 1 "depends_on: [pr:5, owner-decision]"
  printf '\n## Open questions\n\n### Which door first?\n\n## No decisions needed\n\nAll agreed.\n' >> dev/TODO/T20261229-000001-s.md
  task 2 "depends_on: [pr:5]"
  task 3 "depends_on: [owner-decision]"
  printf '\n## Decisions needed\n\nNone.\n' >> dev/TODO/T20261229-000003-s.md
  printf '{"data":{"p0":{"pullRequest":{"state":"MERGED","mergedAt":"2099-01-01T00:00:00Z"}}}}\n' > "$BATS_TEST_TMPDIR/gh/api_graphql.json"
  run bash "$HANDS"
  grep -qx "asks \[task file\]: Which door first?" <<<"$(block T20261229-000001)"
  grep -q "^asks: waits for pr:5: met by the merge" <<<"$(block T20261229-000002)"
  grep -qx "No question written: 1 (T20261229-000003)" <<<"$output"
  # only the hand that waits for the merge alone is moved to the end
  [ "$(grep '^--- ' <<<"$output" | tail -1 | grep -o 'T20261229-00000.')" = T20261229-000002 ]
}

@test "a Next item of an open thread joins the task that thread links" {
  task 1 "depends_on: [owner-decision]"
  ledger next add "choose the colour"
  ledger thread add colour --title "Paint" --task T20261229-000001
  ledger thread alias n1 colour
  run bash "$HANDS"
  grep -qx "Raised: QUEUE 1 | WORK 0 | NEXT 1 -> 1 hands (1 joined)" <<<"$output"
}

@test "a decision older than the question is no fact" {
  ledger decision add "T20261229-000001 takes the red one"
  sleep 1
  ledger next add "T20261229-000001: red or blue now?"
  run bash "$HANDS"
  ! grep -q "^fact: decision" <<<"$output"
}

@test "odd characters stay one line and one table cell, and nothing runs them" {
  q='Keep "a|b" or $(touch PWNED) `touch PWNED2` \ it'"'"'s 100% 中文？'
  ledger thread add odd --title "Odd" --question "$q"
  ledger thread state odd waiting-on-you
  run bash "$HANDS"
  grep -qxF "asks [thread odd]: $q" <<<"$output"
  run bash "$HANDS" --all
  grep -qF 'Keep "a\|b" or $(touch PWNED)' <<<"$output"
  [ ! -e PWNED ]; [ ! -e PWNED2 ]
}

@test "many hands fit one reading: twelve blocks, up to 48 lines, the rest counted; --all has every one" {
  local i
  for i in $(seq 1 63); do ledger next add "matter number $i waits"; done
  run bash "$HANDS"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^--- [0-9]' <<<"$output")" -eq 12 ]
  [ "$(grep -cE '^[0-9]+\. \[next:' <<<"$output")" -eq 48 ]
  grep -qx "not listed: 3 more raised hands (--all has every one)" <<<"$output"
  [ "${#output}" -lt 12000 ]
  run bash "$HANDS" --all
  [ "$(grep -cE '^\| [0-9]+ \|' <<<"$output")" -eq 63 ]
}

@test "it writes nothing" {
  task 1 "depends_on: [owner-decision]"
  ledger thread add colour --title "Paint" --question "Red or blue?"
  ledger next add "choose"
  before="$(cd "$BATS_TEST_TMPDIR" && find w ledger.json -type f -exec cksum {} + | sort)"
  run bash "$HANDS"
  run bash "$HANDS" --all
  [ "$before" = "$(cd "$BATS_TEST_TMPDIR" && find w ledger.json -type f -exec cksum {} + | sort)" ]
}

@test "the QUEUE count is the HUD's, read at origin; a task without a queue row is counted apart" {
  unset TODO_QUEUE_DIR
  task 1 "depends_on: [owner-decision]"
  task 2 "depends_on: [T20261229-000001, person:sam]"
  task 3
  printf -- '---\nstatus: Open\ndepends_on: [human]\n---\n# T20261229-000009: no row\n' > dev/TODO/T20261229-000009-s.md
  git init -q -b main .
  git_identity .
  git add -A
  git commit -q -m init
  git clone -q --bare . "$BATS_TEST_TMPDIR/origin.git"
  git remote add origin "$BATS_TEST_TMPDIR/origin.git"
  git fetch -q origin
  git remote set-head origin main
  printf -- '- [T20261229-000009](T20261229-000009-s.md): not on origin yet\n' >> dev/TODO/queue.md
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/no-active-repo"
  run bash "$HANDS"
  [ "$status" -eq 0 ]
  hud="$(bash -c '. "$1"; sl-queue-json "$2" default-branch' _ "$REPO_ROOT/hud/scripts/hud-lib.sh" "$W" | jq .needs)"
  [ "$hud" = 2 ]
  grep -qx "Raised: QUEUE $hud | WORK 0 | NEXT 0 | not in queue.md 1 (the HUD does not count these) -> 3 hands" <<<"$output"
  grep -q "(origin/main " <<<"$output"
}

@test "an unknown argument is refused" {
  run bash "$HANDS" --everything
  [ "$status" -eq 2 ]
}
