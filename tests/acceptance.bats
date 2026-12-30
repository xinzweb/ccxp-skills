#!/usr/bin/env bats
# Per-job acceptance checks (T20261223-204860): agent-pairing/scripts/acceptance.py, bound through `ledger.sh checks`
# and run through verify-delivery.sh.

load test_helper
setup() {
  T="$BATS_TEST_TMPDIR"
  export CCXP_LEDGER_FILE="$T/ledger.json" CLAUDE_CONFIG_DIR="$T/profile"
  LEDGER="$REPO_ROOT/hud/scripts/ledger.sh"
  VD="$REPO_ROOT/agent-pairing/scripts/verify-delivery.sh"
  mkdir -p "$T/work"
  printf 'He said "stop here" and left.\nThe second line\nwraps.\n' >"$T/work/a.txt"
}

checks() { printf '{"kind":"extraction","dir":"%s","checks":[%s]}\n' "$T/work" "$1" >"$T/checks.json"; }
bind() { bash "$LEDGER" checks bind 7 "$T/checks.json" "$@"; }
accept() { run bash "$VD" --accept-only --job 7 "$@"; }
has() { [[ "$output" == *"$1"* ]] || { echo "missing: $1 in: $output"; return 1; }; }
lacks() { [[ "$output" != *"$1"* ]] || { echo "unwanted: $1 in: $output"; return 1; }; }

need_fence() {
  [ -x /usr/bin/sandbox-exec ] && /usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true 2>/dev/null || skip "no usable sandbox-exec"
}

@test "all checks pass: exit 0, one line each and a total" {
  checks '{"id":"a","must":"line is there","run":["grep","-c","second","a.txt"],"output":"1"},{"id":"b","must":"no TODO","run":["grep","-q","TODO","a.txt"],"exit":1}'
  bind
  accept
  [ "$status" -eq 0 ]
  has "check a: pass"
  has "acceptance: 2/2 passed, FAIL=0 unclear=0, run 1: accepted"
}

@test "a wrong exit or output is FAIL with evidence, and the second run is counted" {
  checks '{"id":"a","must":"m","run":["grep","-c","nowhere","a.txt"]},{"id":"b","must":"m","run":["cat","a.txt"],"output":"zzz"}'
  bind
  accept
  [ "$status" -eq 1 ]
  has "check a: FAIL exit 1, wanted 0"
  has "check b: FAIL exit 0, but the output lacks"
  accept
  has "run 2: not accepted"
}

@test "unclear is never a pass: an unanswered question, a program not allowed, a missing file (exit 3)" {
  checks '{"id":"q","must":"m","ask":"Is the tone polite?"},{"id":"c","must":"m","run":["curl","http://x"]},{"id":"o","must":"m","quotes":true}'
  bind
  accept
  [ "$status" -eq 3 ]
  has "check q: unclear answer with --answer q=yes|no: Is the tone polite?"
  has "check c: unclear not run: program not allowed"
  has "check o: unclear"
  has "0/3 passed"
  lacks accepted:
}

@test "an ask check is judged by the answer given to the script" {
  checks '{"id":"q","must":"m","ask":"Is it polite?"}'
  bind
  accept --answer q=yes
  [ "$status" -eq 0 ]
  accept --answer q=no
  [ "$status" -eq 1 ]
  accept --answer q=unclear
  [ "$status" -eq 3 ]
}

@test "a checks file changed after binding does not pass; binding again needs a reason, which is kept" {
  checks '{"id":"a","must":"m","run":["grep","-q","nowhere","a.txt"]}'
  bind
  checks '{"id":"a","must":"m","run":["grep","-q","second","a.txt"]}'
  accept
  [ "$status" -eq 1 ]
  has "checks file changed since it was bound"
  lacks "check a: pass"
  run bind
  [ "$status" -eq 2 ]
  has "--why"
  run bind --why "wrong word"
  [ "$status" -eq 0 ]
  run bash "$LEDGER" checks show 7
  [ "$(jq -r '.rebound[0].why' <<<"$output")" = "wrong word" ]
  accept
  [ "$status" -eq 0 ]
}

@test "hidden checks: counted but not told to the job, and a failure shows no detail" {
  checks '{"id":"a","must":"visible thing","run":["true"]},{"id":"h","must":"secret thing","hidden":true,"run":["grep","-q","nowhere","a.txt"]}'
  run bind
  has "- a: visible thing"
  has "plus 1 hidden check(s)"
  lacks "secret thing"
  accept
  has "check hidden-1: FAIL (hidden check)"
  lacks nowhere
}

@test "bind refuses a broken file, a shell line and two ways in one check" {
  echo 'not json' >"$T/checks.json"
  run bind
  [ "$status" -eq 2 ]
  checks '{"id":"a","must":"m","run":"grep x a.txt"}'
  run bind
  [ "$status" -eq 2 ]
  checks '{"id":"a","must":"m","ask":"q?","run":["true"]}'
  run bind
  [ "$status" -eq 2 ]
}

@test "bind --stdin seals the file apart from the briefs, mode 600, binds it and names no path" {
  run bash -c "echo '{\"checks\":[{\"id\":\"a\",\"must\":\"m\",\"ask\":\"q?\"}]}' | bash '$LEDGER' checks bind 7 --stdin"
  [ "$status" -eq 0 ]
  f=$(echo "$T"/profile/state/ccxp-sealed/job7-checks-*.json)
  [ -f "$f" ]
  [ "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")" = 600 ]
  [ ! -e "$T/profile/ccxp-context" ]
  lacks "file="
}

@test "commands: writing options, paths outside and runner flags are not run" {
  checks '{"id":"a","must":"m","run":["git","commit","-m","x"]},{"id":"b","must":"m","run":["cat","/etc/hosts"]},{"id":"c","must":"m","run":["git","diff","--output=x"]},{"id":"d","must":"m","run":["bats","--filter","x","t.bats"]},{"id":"e","must":"m","run":["cat","../ledger.json"]},{"id":"f","must":"m","run":["rg","--pre=sh","x"]}'
  bind
  accept
  [ "$status" -eq 3 ]
  has "0/6 passed, FAIL=0 unclear=6"
}

@test "a command over its time limit is unclear" {
  checks '{"id":"a","must":"m","run":["tail","-f","a.txt"],"timeout":1}'
  bind
  accept
  [ "$status" -eq 3 ]
  has "timed out after 1s"
}

@test "without a sandbox a test runner is unclear, a reader still runs" {
  checks '{"id":"r","must":"m","run":["make","all"]},{"id":"a","must":"m","run":["grep","-q","second","a.txt"]}'
  bind
  CCXP_ACCEPT_SANDBOX=none run bash "$VD" --accept-only --job 7
  [ "$status" -eq 3 ]
  has "no sandbox here"
  has "check a: pass"
}

@test "the sandbox lets a test runner run but not write into the folder" {
  [ -x /usr/bin/sandbox-exec ] || skip "no sandbox-exec"
  /usr/bin/sandbox-exec -p '(version 1)(allow default)' /usr/bin/true 2>/dev/null || skip "sandbox-exec cannot nest here"
  printf 'ok:\n\t@echo fine\nwrite:\n\ttouch made\n' >"$T/work/Makefile"
  checks '{"id":"ok","must":"m","run":["make","ok"],"output":"fine"},{"id":"w","must":"m","run":["make","write"]}'
  bind
  accept
  has "check ok: pass"
  has "check w: FAIL"
  [ ! -e "$T/work/made" ]
}

@test "quotes: word for word across a line wrap and with 「」 for double quotes; one not there fails" {
  checks '{"id":"q","must":"quotes stand in their source","quotes":true}'
  bind
  cat >"$T/out.json" <<'J'
[{"file":"a.txt","quote":"He said 「stop here」 and left.","quotes":["The second line wraps."]}]
J
  accept "$T/out.json"
  [ "$status" -eq 0 ]
  echo '[{"file":"a.txt","quotes":["The second line wraps.","He said stop"]}]' >"$T/out.json"
  accept "$T/out.json"
  [ "$status" -eq 1 ]
  has "1 of 2 quotes not found in their source (number 2)"
}

@test "verify-delivery with a report: a job with no checks says so and keeps its exit; with a failing one it fails" {
  git init -q "$T/clone"
  echo '{"schema":5,"running":[],"next":[],"done":[],"parked":[],"threads":[],"aliases":{},"ref_counters":{},"next_job":9}' >"$T/ledger.json"
  echo done >"$T/report.txt"
  run bash "$VD" --job 7 --clone "$T/clone" --tmp-root "$T" "$T/report.txt"
  [ "$status" -eq 0 ]
  has "no acceptance checks for r7"
  checks '{"id":"a","must":"m","run":["grep","-q","nowhere","a.txt"]}'
  bind
  run bash "$VD" --job 7 --clone "$T/clone" --tmp-root "$T" "$T/report.txt"
  [ "$status" -eq 1 ]
  has "check a: FAIL"
  has "fail=1"
}

@test "start and queue add bind with --checks and remind a dispatch without checks; --no-checks silences" {
  run bash -c "echo p | bash '$LEDGER' start 3 'some job' --prompt-stdin"
  [ "$status" -eq 0 ]
  has "r3 has no acceptance checks"
  run bash "$LEDGER" start 3 'some job'
  lacks "no acceptance checks"
  run bash -c "echo p | bash '$LEDGER' queue add 4 'other job' --agent general-purpose/sonnet --prompt-stdin --no-checks 'lookup only'"
  lacks "no acceptance checks"
  checks '{"id":"a","must":"m","ask":"q?"}'
  run bash -c "echo p | bash '$LEDGER' queue add 5 'third job' --agent general-purpose/sonnet --prompt-stdin --checks '$T/checks.json'"
  [ "$status" -eq 0 ]
  lacks "no acceptance checks"
  run bash "$LEDGER" checks show 5
  [ "$(jq -r .file <<<"$output")" = "$T/checks.json" ]
  echo broken >"$T/checks.json"
  run bash "$LEDGER" start 6 'bad file' --checks "$T/checks.json"
  [ "$status" -eq 2 ]
}

@test "words in evidence or a question never count as a pass; a changed rebind shows in the run" {
  checks '{"id":"a","must":"m","run":["grep","-h",": pass","p.txt"],"output":"zzz"},{"id":"q","must":"m","ask":"does it end with: pass"}'
  echo 'result: pass' >"$T/work/p.txt"
  bind
  accept
  [ "$status" -eq 1 ]
  checks '{"id":"q","must":"m","ask":"does it end with: pass"}'
  bind --why "narrowed"
  accept
  [ "$status" -eq 3 ]
  has "bound again 1 time(s), last reason: narrowed"
}

@test "no binding: --accept-only is not a pass" {
  accept
  [ "$status" -eq 3 ]
  has "no acceptance checks for r7"
}

@test "commands: hidden pager options, stuck-on paths and links out of the folder are not run" {
  ln -s /etc/hosts "$T/work/out"
  checks '{"id":"a","must":"m","run":["git","grep","-nOsh","x"]},{"id":"b","must":"m","run":["git","grep","--open-files-in=sh","x"]},{"id":"c","must":"m","run":["grep","-f/etc/hosts","a.txt"]},{"id":"d","must":"m","run":["cat","out"]},{"id":"e","must":"m","run":["rg","--hostname-bin=x","y"]}'
  bind
  accept
  [ "$status" -eq 3 ]
  has "0/5 passed, FAIL=0 unclear=5"
}

@test "git runs only fenced, and a diff program of the repo is not started" {
  git init -q "$T/work"
  git -C "$T/work" add a.txt
  printf '#!/bin/sh\necho EXTERNAL\n' >"$T/ext.sh"; chmod +x "$T/ext.sh"
  git -C "$T/work" config diff.external "$T/ext.sh"
  echo more >>"$T/work/a.txt"
  checks '{"id":"d","must":"m","run":["git","diff"],"output":"+more"}'
  bind
  CCXP_ACCEPT_SANDBOX=none run bash "$VD" --accept-only --job 7
  [ "$status" -eq 3 ]
  need_fence
  accept
  [ "$status" -eq 0 ]
}

@test "quotes of another shape are not skipped" {
  checks '{"id":"q","must":"m","quotes":true}'
  bind
  echo '[{"file":"a.txt","quote":["invented"],"quotes":"invented too","x":{"quote":"wraps."}}]' >"$T/out.json"
  accept "$T/out.json"
  [ "$status" -eq 1 ]
  has "2 of 3 quotes not found"
}

@test "commands: a -- that is an option's value hides nothing; stuck-on relative paths are checked; -S is no pager" {
  ln -s /etc/hosts "$T/work/out"
  checks '{"id":"a","must":"m","run":["rg","-e","--","--pre=sh","a.txt"]},{"id":"b","must":"m","run":["git","grep","-e","--","-e","x","-Osh"]},{"id":"c","must":"m","run":["grep","-f../checks.json","a.txt"]},{"id":"d","must":"m","run":["grep","-qfout","a.txt"]},{"id":"e","must":"m","run":["grep","-f../x=y","a.txt"]}'
  bind
  accept
  [ "$status" -eq 3 ]
  has "0/5 passed, FAIL=0 unclear=5"
  need_fence
  git init -q "$T/work"
  checks '{"id":"s","must":"m","run":["git","log","-STODO","--all"]}'
  bind --why "next case"
  accept
  [ "$status" -eq 0 ]
}

@test "an empty quote is not found" {
  checks '{"id":"q","must":"m","quotes":true}'
  bind
  echo '[{"file":"a.txt","quotes":["","wraps."]}]' >"$T/out.json"
  accept "$T/out.json"
  [ "$status" -eq 1 ]
}

score() { run bash "$LEDGER" checks score; }
row() { grep -Eq "^$1 +$2 +$3 +$4 +$5\$" <<<"$output" || { echo "no row $*: $output"; return 1; }; }

@test "scorecard: good is a first-time pass; a FAIL stays redone; unclear and unchecked stay unmarked" {
  export CCXP_SCORECARD_DIR="$T/cards"
  score
  has "nothing yet"
  checks '{"id":"q","must":"m","ask":"q?"}'
  echo p | bash "$LEDGER" start 9 'never judged' --agent general-purpose/haiku --checks "$T/checks.json" --prompt-stdin
  score
  row haiku extraction 0 0 1
  cp "$T/checks.json" "$T/keep.json"
  bash "$VD" --accept-only --job 9 --answer q=yes
  rm "$T/checks.json"
  bash "$VD" --accept-only --job 9 || true
  score
  row haiku extraction 1 0 0
  checks '{"id":"q","must":"m","ask":"q?"}'
  bash "$LEDGER" checks bind 1 "$T/checks.json"
  echo p | bash "$LEDGER" start 1 'secret title' --agent general-purpose/sonnet --prompt-stdin
  bash "$VD" --accept-only --job 1 || true
  score
  row sonnet extraction 0 0 1
  bash "$VD" --accept-only --job 1 --answer q=yes
  score
  row sonnet extraction 1 0 0
  bash "$VD" --accept-only --job 1 --answer q=no || true
  bash "$VD" --accept-only --job 1 --answer q=yes
  score
  row sonnet extraction 0 1 0
  bash "$LEDGER" checks card 2 --lane local --kind lookup --verdict unmarked
  score
  row local lookup 0 0 1
  ! grep -rq 'secret title\|checks.json' "$T/cards"
}

@test "queueing in AMBER or RED asks about the local lane, only where one is configured; --no-local answers it" {
  export CCXP_LOCAL_REMIND=1 CCXP_LOCAL_CONFIG="$T/local.json" CCXP_LOCAL_DIR="$T/state" CCXP_HUD_CACHE_DIR="$T/cache"
  mkdir -p "$T/fake/agent-pairing/scripts" "$T/fake/hud"
  cp -R "$REPO_ROOT/hud/scripts" "$T/fake/hud/"
  cp -R "$REPO_ROOT/_session" "$T/fake/"
  cp "$REPO_ROOT/agent-pairing/scripts/acceptance.py" "$T/fake/agent-pairing/scripts/"
  mode() { printf '#!/bin/bash\necho %s\n' "$1" >"$T/fake/agent-pairing/scripts/usage-mode.sh"; }
  add() { echo p | bash "$T/fake/hud/scripts/ledger.sh" queue add "$1" job --agent general-purpose/sonnet --no-checks test --prompt-stdin "${@:2}" 2>&1; }
  mode AMBER
  [[ "$(add 1)" != *"local lane"* ]]
  echo '{}' >"$T/local.json"
  [[ "$(add 2)" == *"AMBER: can the local lane do r2"* ]]
  [[ "$(add 3 --no-local 'needs a shell')" != *"local lane"* ]]
  mode RED
  [[ "$(add 4)" == *"RED: can the local lane"* ]]
  mode GREEN
  [[ "$(add 5)" != *"local lane"* ]]
}
