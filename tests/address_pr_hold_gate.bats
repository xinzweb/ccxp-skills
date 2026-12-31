#!/usr/bin/env bats
# address-pr/scripts/hold-gate.sh (T20261225-386541): a PR that is a draft, carries the
# `hold` label, or says in its title/body that it is not for merge is never merged and
# never auto-picked. Offline: a stub `gh` serves one `pr view` JSON.

load test_helper
bats_require_minimum_version 1.5.0

HOLD="$REPO_ROOT/address-pr/scripts/hold-gate.sh"
MERGE="$REPO_ROOT/address-pr/scripts/merge.sh"
PICK="$REPO_ROOT/address-pr/scripts/auto-pick.sh"

setup() {
  export STUB="$BATS_TEST_TMPDIR/stub"; mkdir -p "$STUB"
  cat > "$STUB/gh" <<'SH'
#!/usr/bin/env bash
case "$*" in
  "pr view "*) [ -f "$STUB/pr.json" ] || exit 1; cat "$STUB/pr.json" ;;
  *) exit 1 ;;
esac
SH
  chmod +x "$STUB/gh"
  export GH_SH="$STUB/gh"
}

# pr <title> <body> [draft] [label ...]  (the body may hold newlines)
pr() {
  local title="$1" body="$2" draft="${3:-false}"; shift 3 || shift $#
  local labels; labels="$(printf '%s\n' "$@" | jq -R 'select(length>0) | {name:.}' | jq -s .)"
  jq -n --arg t "$title" --arg b "$body" --argjson d "$draft" --argjson l "$labels" \
    '{isDraft:$d,title:$t,body:$b,labels:$l}' > "$STUB/pr.json"
}
gate() { run --separate-stderr bash "$HOLD" 7; }
held()  { [ "$status" -eq 31 ] && [[ "$stderr" == *"hold-gate: PR #7"* ]]; }
clear_() { [ "$status" -eq 0 ]; }

# --- structural holds -------------------------------------------------------

@test "plain PR passes" {
  pr "feat: add thing (T1)" $'## Summary\n\n- adds a thing\n\n## Test plan\n\n- [x] bats' false
  gate; clear_
}

@test "draft is held" {
  pr "feat: thing" "body" true
  gate; held; [[ "$stderr" == *draft* ]]
}

@test "label hold is held, case-insensitive" {
  pr "feat: thing" "body" false bug hold; gate; held; [[ "$stderr" == *label* ]]
  pr "feat: thing" "body" false HOLD; gate; held
  pr "feat: thing" "body" false Hold; gate; held
}

@test "other labels do not hold, nor does a similar one" {
  pr "feat: thing" "body" false bug onhold holdout; gate; clear_
}

# --- explicit hold statements (the PR #769 regression first) ----------------

@test "regression: the PR #769 body wording is held" {
  pr "design: Omnistrate deploy MCP" $'Design for the deploy MCP.\n\nNot for merge until Ed has reviewed.\n' false
  gate; held
}

@test "hold statements in the body are held" {
  local b
  for b in 'Not for merge' 'not for merge yet' 'Do not merge' 'DO NOT MERGE until Friday' "Don't merge this" \
           'Hold: waiting on legal' 'HOLD' 'Hold.' 'Hold - waiting' '**Hold:** waiting' '- Not for merge until Ed has reviewed' \
           '## Do not merge' '[HOLD] waiting' ; do
    pr "feat: thing" $'Summary line.\n\n'"$b"$'\n\nmore text' false
    gate; held || { echo "not held: $b"; return 1; }
  done
}

@test "reviewer cases: natural phrasings, checkboxes, spacing and NBSP are held" {
  local b
  for b in 'Do not merge it yet' 'Do not merge without review' 'Do not merge into main' 'Not for merging' \
           'Hold until Ed reviews' 'Hold off merging' '- [ ] Do not merge' '- [x] hold: later' 'do  not  merge' $'\xc2\xa0Do not merge' \
           'Hold - waiting' 'Not for merge (draft)' 'Do not merge… yet' 'Hold (see below)'; do
    pr "feat: thing" $'Summary.\n\n'"$b" false
    gate; held || { echo "not held: $b"; return 1; }
  done
}

@test "reviewer cases: hold- word and file names at a line start are not statements" {
  local b
  for b in 'hold-gate.sh: new script' '- Hold-out set evaluation added' 'holdout is unrelated' 'Hold the door' 'Do not merge conflicts by hand'; do
    pr "feat: thing" $'Summary.\n\n'"$b" false
    gate; clear_ || { echo "held: $b"; return 1; }
  done
}

@test "a PR JSON without the four fields is unreadable (exit 32)" {
  echo '{"isDraft":false}' > "$STUB/pr.json"
  run --separate-stderr bash "$HOLD" 7; [ "$status" -eq 32 ]
}

@test "hold statements in the title are held" {
  local t
  for t in '[HOLD] feat: thing' 'Hold: feat: thing' 'DO NOT MERGE: feat: thing' 'Not for merge - design' '(hold) feat: thing'; do
    pr "$t" "body" false; gate; held || { echo "not held: $t"; return 1; }
  done
}

# --- wording people really write (T20261231-322624) ----------------------------

@test "a please, a wip or draft mark, a later sentence and a table cell are held (T20261231-322624)" {
  local b
  for b in 'Please do not merge until the vendor answers.' "Please don't merge yet" 'Please hold off merging' \
           'Pls do not merge.' 'WIP: do not merge' '[WIP] do not merge' 'Draft - hold until Monday' \
           'Adds x. Do not merge until Friday.' 'Adds x! Please do not merge yet.' 'Ready? **Do not merge** yet.' \
           '| Do not merge |' '| PR | Do not merge |' '| PR | hold until Friday |' \
           'WIP — do not merge' 'WIP – do not merge' 'Draft — do not merge yet' '[WIP] — do not merge' \
           'WIP, do not merge' 'WIP / do not merge' 'IMPORTANT - do not merge yet' '**Status:** DO NOT MERGE' \
           $'\xe2\x9a\xa0\xef\xb8\x8f Do not merge until Friday' $'\xf0\x9f\x9a\xa7 WIP: do not merge' \
           'Do **not** merge yet' 'Do *not* merge yet' '[T1] Do not merge' 'Please do not merge the PR yet.' \
           'Do not merge the pull request until QA signs off.' 'Please hold this PR.' \
           'Please hold merging until Monday.' 'Please hold the merge until Monday.' \
           'Please do not merge the PR pending review.' 'Please do not merge the PR — waiting on QA.' \
           'Please do not merge the PR (waiting on QA).' 'Do not merge the PR after Friday without me.' \
           'Do not merge the PR while I test it.' 'Please hold this PR pending legal.' \
           'Do not merge the PR without a second review.' \
           'Adds a page for devs. Do not merge until Friday.' 'Reads both CSVs. Please do not merge yet.' \
           'Drops the old TVs. Hold until Monday.' $'\xf0\x9f\x9a\xab Do not merge' $'\xe2\x9d\x97 Do not merge yet' \
           ':warning: Do not merge' 'Status: on hold' 'On hold until the vendor answers.' '[T1] [HOLD] x' \
           '**WIP**: do not merge' '(WIP) do not merge' 'WIP do not merge' '**Please** do not merge yet' \
           'NOTE: do not merge until Friday.' '**Important:** do not merge yet'; do
    pr "feat: thing" $'Summary.\n\n'"$b"$'\n\nmore' false
    gate; held || { echo "not held: $b"; return 1; }
    pr "$b" "body" false
    gate; held || { echo "title not held: $b"; return 1; }
  done
}

@test "in the title a bracketed statement counts anywhere (T20261231-322624)" {
  local t
  for t in 'feat: x (do not merge)' 'feat: x [DO NOT MERGE]' 'feat: x (hold)' 'feat(y): x (not for merge)' \
           'fix(do not merge): x' "feat: x [please don't merge]" 'feat: x [do not merge the PR]' '[Do not merge the PR]'; do
    pr "$t" "body" false; gate; held || { echo "not held: $t"; return 1; }
  done
}

@test "a title that ends in the statement is held (T20261231-322624)" {
  local t
  for t in 'feat: DO NOT MERGE' 'feat: x - do not merge' "feat: x — don't merge yet" 'feat(y): Do not merge.' \
           'feat: x, do not merge' 'feat: x -- do not merge'; do
    pr "$t" "body" false; gate; held || { echo "not held: $t"; return 1; }
  done
}

@test "the text is read in the C locale, whatever the caller's locale (T20261231-322624)" {
  # gawk 5.4 with no locale set matches no plain word, so every body hold passed
  local real; real="$(command -v awk)"
  printf '#!/bin/sh\n[ "$LC_ALL" = C ] || exit 1\nexec %s "$@"\n' "$real" > "$STUB/awk"
  chmod +x "$STUB/awk"
  pr "feat: thing" "Do not merge" false
  PATH="$STUB:$PATH" LC_ALL=en_US.UTF-8 gate; held
}

@test "a long run of [tags] is read in seconds (T20261231-322624)" {
  local b; b="$(printf '[a]%.0s' {1..20000})"
  pr "feat: thing" "$b hold the door" false
  local from=$SECONDS
  gate; clear_
  [ $((SECONDS - from)) -lt 30 ]
}

@test "a scope, a mention or a quote is still free (T20261231-322624)" {
  local b t
  for t in 'fix(hold): read the label once' 'fix(hold)!: x' 'feat: gate (hold label) is read' 'feat: x (do not merge conflicts by hand)' \
           'Revert "fix(hold): read the label once"' '[T1] fix(hold): read the label once' 'fix (hold): read it' \
           'fix: rename merge.sh helper (hold.sh)' 'fix: do not merge into a closed branch' 'fix(pr): do not merge drafts'; do
    pr "$t" "body" false; gate; clear_ || { echo "held: $t"; return 1; }
  done
  for b in 'Rows do not merge in the table view when the keys differ.' \
           'Fixes the merge gate so that a hold is respected.' 'The threshold holds 5 items.' \
           'Adds x. Do not merge conflicts by hand.' 'The verdict (hold) is printed.' '| rows that do not merge | 3 |' \
           'Adds x. `Do not merge` is read.' '> Adds x. Please do not merge.' 'WIP: the holder is named' \
           'Please hold on, we first need the label.' 'The gate prints a verdict (e.g. hold).' \
           'Note: the merge gate reads it.' 'Note: do not merge conflicts by hand.' \
           '| 31 | hold |' '| PR | Merged | Hold |' '| hold | blocks the merge |' 'The verdict is one of merge | hold | skip.' \
           '| **Hold** |' 'Adds a column for merge vs. hold.' 'The verdict is merge vs. hold: both are logged.' \
           'hold.sh: new script' 'Please hold this lock while it writes.' \
           'Do not merge the PR by hand.' 'Adds the brief. Do not merge the PR yourself; merge.sh does it.' \
           'Do not merge the PR-body helpers into one.' 'Hold the merge lock only while writing.' \
           'Hold the PR number in a variable.' 'Two PRs are on hold in the queue.' \
           '| PR | Merged | On hold |' '| on hold | skipped by auto-pick |'; do
    pr "feat: thing" $'Summary.\n\n'"$b" false
    gate; clear_ || { echo "held: $b"; return 1; }
  done
}

# --- narrow match: ordinary prose must not trip it ---------------------------

@test "prose that merely mentions the words is not a hold" {
  local b
  for b in 'The merge gate now refuses a PR whose body says "Not for merge".' \
           'This PR is on hold in the sense that nobody reviewed it.' \
           'Hold on, we first need the label.' \
           'Do not merge conflicts by hand; use rebase-pr.sh.' \
           'It will hold the lock while it works.' \
           'Holding pattern: none.' \
           'A draft is held, and so is a PR that says not for merge in its text.' \
           'Never do not merge anything.'; do
    pr "feat: describe hold gate" $'Summary.\n\n'"$b" false
    gate; clear_ || { echo "held: $b"; return 1; }
  done
}

@test "quotes, fenced code, inline code and HTML comments are ignored" {
  pr "feat: thing" $'Summary.\n\n> Not for merge\n\n```\nDo not merge\nHold: x\n```\n\n~~~\nHOLD\n~~~\n\nUse `Do not merge` as the line.\n\n<!-- Not for merge -->\n\n<!--\nHold: later\n-->\n\nDone.' false
  gate; clear_
}

@test "fences: longer fences, mixed markers and one-line triple backticks" {
  # a 4-backtick fence holding a 3-backtick example hides the hold line inside it
  pr "feat: thing" $'````\n```\nDo not merge\n```\n````\nfine' false; gate; clear_
  # a tilde line does not close a backtick fence
  pr "feat: thing" $'```\n~~~\nDo not merge\n```\nfine' false; gate; clear_
  # ```x``` is inline code, not a fence: the hold line after it counts
  pr "feat: thing" $'use ```x``` here\nDo not merge\n' false; gate; held
  # an unclosed fence hides the rest (as GitHub renders it)
  pr "feat: thing" $'```\nDo not merge\n' false; gate; clear_
}

@test "a comment opener that nothing closes hides no later line (T20261231-251909)" {
  local b
  for b in 'The gate drops `<!--` blocks.' 'The gate drops ``<!--`` blocks.' 'Strips text after <!-- as markdown does.' \
           '<!-- never closed' '<!-->' 'a <!-- b'; do
    pr "feat: thing" "$b"$'\n\nDo not merge' false
    gate; held || { echo "not held after: $b"; return 1; }
  done
  # the closer of a later, unrelated arrow does not make the mid-line opener a comment
  pr "feat: thing" $'Strips text after <!-- openers.\n\nDo not merge\n\nA --> B' false; gate; held
  pr "feat: thing" $'<!-- Do not merge' false; gate; held
  # a title cannot open a comment or a fence in the body
  pr "feat: <!--" $'Do not merge\n-->' false; gate; held
  pr '```' 'Do not merge' false; gate; held
  # lone carriage returns end lines too
  pr "feat: thing" $'Summary.\rDo not merge\r' false; gate; held
}

@test "closed comments still hide their text, apostrophes and all (T20261231-251909)" {
  pr "feat: thing" $'<!-- don\'t remove this\nDo not merge\n-->\nDone.' false; gate; clear_
  pr "feat: thing" $'## Summary\n\n  <!-- the template\'s note: `x`\nHold: example\n  --> done\n\nall fine' false; gate; clear_
  pr "feat: thing" $'text <!-- Do not merge --> more\n<!-- a --> <!-- Hold: b -->\n<!--\nHOLD\n--> <!-- c -->' false; gate; clear_
  pr "feat: hold gate" $'This PR mends how `<!--` and "do not merge" texts are read; a PR on hold stays held.' false; gate; clear_
}

@test "the title and the body are read as separate texts" {
  pr "Do not" "merge" false; gate; clear_
  pr "feat: thing" "Not for merge" false; gate; held
}

@test "a hold line after a closed code fence still counts" {
  pr "feat: thing" $'```\ncode\n```\nNot for merge\n' false
  gate; held
}

@test "CRLF bodies are read the same" {
  pr "feat: thing" $'Summary.\r\n\r\nDo not merge\r\n' false; gate; held
  pr "feat: thing" $'Summary.\r\n\r\nall fine\r\n' false; gate; clear_
}

@test "empty body and null fields pass" {
  echo '{"isDraft":false,"title":"x","body":null,"labels":[]}' > "$STUB/pr.json"; gate; clear_
}

# --- fail closed ------------------------------------------------------------

@test "unreadable PR is refused with exit 32" {
  rm -f "$STUB/pr.json"
  run --separate-stderr bash "$HOLD" 7; [ "$status" -eq 32 ]
  echo 'not json' > "$STUB/pr.json"
  run --separate-stderr bash "$HOLD" 7; [ "$status" -eq 32 ]
}

@test "usage: a non-number is exit 2" {
  run bash "$HOLD" abc; [ "$status" -eq 2 ]
  run bash "$HOLD"; [ "$status" -eq 2 ]
}

# --- wiring: merge.sh refuses, auto-pick skips ------------------------------

@test "merge.sh refuses a held PR with exit 31 before the merge gate and never merges" {
  printf '#!/usr/bin/env bash\necho "$*" >> "%s/calls"\nexit 0\n' "$BATS_TEST_TMPDIR" > "$BATS_TEST_TMPDIR/ok.sh"
  printf '#!/usr/bin/env bash\necho held >&2\nexit 31\n' > "$BATS_TEST_TMPDIR/hold.sh"
  : > "$BATS_TEST_TMPDIR/calls"
  run --separate-stderr env HOLD_GATE_SH="$BATS_TEST_TMPDIR/hold.sh" PRE_MERGE_CHECK_SH="$BATS_TEST_TMPDIR/ok.sh" \
    SUPPORT_GATE_SH="$BATS_TEST_TMPDIR/ok.sh" ENTRY_GATE_SH="$BATS_TEST_TMPDIR/ok.sh" GH_SH="$BATS_TEST_TMPDIR/ok.sh" bash "$MERGE" 7
  [ "$status" -eq 31 ]
  [[ "$stderr" == *"NOT merging"* ]]
  [ ! -s "$BATS_TEST_TMPDIR/calls" ]
}

@test "merge.sh refuses an unreadable PR too (exit 32 from the hold gate)" {
  printf '#!/usr/bin/env bash\nexit 0\n' > "$BATS_TEST_TMPDIR/ok.sh"
  printf '#!/usr/bin/env bash\nexit 32\n' > "$BATS_TEST_TMPDIR/hold.sh"
  run --separate-stderr env HOLD_GATE_SH="$BATS_TEST_TMPDIR/hold.sh" PRE_MERGE_CHECK_SH="$BATS_TEST_TMPDIR/ok.sh" \
    SUPPORT_GATE_SH="$BATS_TEST_TMPDIR/ok.sh" ENTRY_GATE_SH="$BATS_TEST_TMPDIR/ok.sh" GH_SH="$BATS_TEST_TMPDIR/ok.sh" bash "$MERGE" 7
  [ "$status" -eq 32 ]
}

@test "merge.sh accepts no flag that skips the hold gate" {
  run bash "$MERGE" 7 --no-hold-gate; [ "$status" -eq 2 ]
  run bash "$MERGE" 7 --force-hold; [ "$status" -eq 2 ]
}

@test "auto-pick skips a held PR and takes the next one" {
  cat > "$BATS_TEST_TMPDIR/gh-list.sh" <<'SH'
#!/usr/bin/env bash
case "$*" in
  "repo view --json nameWithOwner --jq .nameWithOwner") echo acme/repo ;;
  "pr list --author @me --state open --json number,title,createdAt --jq sort_by(.createdAt)")
    echo '[{"number":1,"title":"a","createdAt":"2026-01-01"},{"number":2,"title":"b","createdAt":"2026-01-02"}]' ;;
  *) exit 1 ;;
esac
SH
  printf '#!/usr/bin/env bash\n[ "$1" = 1 ] && { echo "hold-gate: PR #1 held" >&2; exit 31; }\nexit 0\n' > "$BATS_TEST_TMPDIR/hold.sh"
  printf '#!/usr/bin/env bash\necho mine\n' > "$BATS_TEST_TMPDIR/claim.sh"
  chmod +x "$BATS_TEST_TMPDIR"/*.sh
  run --separate-stderr env GH_SH="$BATS_TEST_TMPDIR/gh-list.sh" TASK_CLAIM_SH="$BATS_TEST_TMPDIR/claim.sh" \
    HOLD_GATE_SH="$BATS_TEST_TMPDIR/hold.sh" bash "$PICK"
  [ "$status" -eq 0 ]
  [ "$(jq -r .number <<<"$output")" = 2 ]
  [[ "$stderr" == *"skipping PR #1"* ]]
}

@test "auto-pick returns nothing when every PR is held" {
  cat > "$BATS_TEST_TMPDIR/gh-list.sh" <<'SH'
#!/usr/bin/env bash
case "$*" in
  "repo view --json nameWithOwner --jq .nameWithOwner") echo acme/repo ;;
  "pr list --author @me --state open --json number,title,createdAt --jq sort_by(.createdAt)")
    echo '[{"number":1,"title":"a","createdAt":"2026-01-01"}]' ;;
  *) exit 1 ;;
esac
SH
  printf '#!/usr/bin/env bash\nexit 31\n' > "$BATS_TEST_TMPDIR/hold.sh"
  printf '#!/usr/bin/env bash\necho mine\n' > "$BATS_TEST_TMPDIR/claim.sh"
  chmod +x "$BATS_TEST_TMPDIR"/*.sh
  run --separate-stderr env GH_SH="$BATS_TEST_TMPDIR/gh-list.sh" TASK_CLAIM_SH="$BATS_TEST_TMPDIR/claim.sh" HOLD_GATE_SH="$BATS_TEST_TMPDIR/hold.sh" bash "$PICK"
  [ "$status" -eq 0 ]; [ -z "$output" ]
}

@test "the skill text documents the hold gate, its exit codes and that there is no bypass" {
  S="$REPO_ROOT/pr/verbs/address.md"
  grep -q 'hold-gate.sh' "$S"
  grep -q '`hold`' "$S"
  grep -q 'draft' "$S"
  grep -Eq '`31`.*`32`' "$S"
  grep -q 'offers no bypass' "$S"
}
