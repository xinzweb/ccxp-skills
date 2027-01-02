#!/usr/bin/env bats
# _session/merge-slot.sh via session.sh merge-slot (T20261213-256493). Scratch dirs only: every path lives under $BATS_TEST_TMPDIR.

bats_require_minimum_version 1.5.0
load test_helper

setup() {
  umask 077
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR" CCXP_SESSIONS_DIR="$CLAUDE_CONFIG_DIR/ccxp-sessions"
  unset CCXP_SESSION CCXP_LEDGER_FILE CCXP_DECISIONS_FILE
  mkdir -p "$HOME" "$CCXP_SESSIONS_DIR/lawyer" "$CCXP_SESSIONS_DIR/pointer"
  S="$REPO_ROOT/_session/session.sh"; SD="$CCXP_SESSIONS_DIR"
  cat > "$SD/lawyer/ledger.json" <<'J'
{"schema":5,"lifetime_jobs":4,"running":[],
 "next":[{"ref":"n1","text":"lawyer one","context":"","added_at":"x","session":"s-old","session_label":"lawyer"},{"ref":"n2","text":"lawyer two","context":"","added_at":"x","aliases":["n0"]}],
 "done":[{"ref":"n9","text":"closed lawyer","context":"","closed_at":"x"}],
 "parked":[{"id":"k1","context":"","title":"lawyer parked"}],
 "threads":[{"slug":"shared-thread","title":"lawyer shared","state":"open","question":"q","question_ref":"n2","question_at":"","links":{"tasks":[],"prs":[],"jobs":[3],"decisions":[]},"briefing":"","created_at":"","updated_at":""},
            {"slug":"only-lawyer","title":"only lawyer","state":"open","question":"","question_ref":"","question_at":"","links":{"tasks":[],"prs":[],"jobs":[],"decisions":[]},"briefing":"","created_at":"","updated_at":""}],
 "aliases":{"s1":"shared-thread","n5":"only-lawyer"},
 "ref_counters":{"n":2,"s":1,"k":1}}
J
  cat > "$SD/pointer/ledger.json" <<'J'
{"schema":4,"lifetime_jobs":7,"running":[{"job":7,"title":"live job","context":"","prompt":"","agent":"","flags":"","task":"","no_task":"","thread":"","resumed":0,"started_at":"10:00"}],
 "next":[{"ref":"n1","text":"pointer one","context":"","added_at":"x"},{"ref":"n4","text":"pointer four","context":"","added_at":"x"}],
 "done":[],"parked":[{"id":"k2","context":"","title":"pointer parked"}],
 "threads":[{"slug":"shared-thread","title":"pointer shared","state":"open","question":"","question_ref":"","question_at":"","links":{"tasks":[],"prs":[],"jobs":[],"decisions":[]},"briefing":"","created_at":"","updated_at":""}],
 "aliases":{"s1":"shared-thread"},
 "ref_counters":{"n":4,"s":1,"k":2}}
J
  chmod 600 "$SD"/*/ledger.json
  FROM_SUM="$(cksum < "$SD/lawyer/ledger.json")"
}

merge() { bash "$S" merge-slot "$@"; }

@test "dry run prints the plan and writes nothing" {
  P_SUM="$(cksum < "$SD/pointer/ledger.json")"
  run merge lawyer pointer --dry-run
  [ "$status" -eq 0 ]
  grep -q "next n1 -> n5" <<<"$output"
  grep -q "next n2 -> n6" <<<"$output"
  grep -q "parked k1 -> k3" <<<"$output"
  grep -q "thread shared-thread -> shared-thread-merged" <<<"$output"
  [ "$(cksum < "$SD/pointer/ledger.json")" = "$P_SUM" ]
  [ "$(cksum < "$SD/lawyer/ledger.json")" = "$FROM_SUM" ]
  [ -z "$(ls "$SD/pointer" | grep bak || true)" ]
  [ ! -e "$SD/lawyer/.merged-into" ]
}

@test "merge: backs up both ledgers, renumbers into the target counters, keeps old refs as aliases, verifies, leaves the source" {
  run merge lawyer pointer
  [ "$status" -eq 0 ]
  grep -q "verified" <<<"$output"
  ls "$SD"/lawyer/ledger.json.bak-merge-* "$SD"/pointer/ledger.json.bak-merge-* >/dev/null
  P="$SD/pointer/ledger.json"
  # the target's own rows and running job are kept; the source's rows follow
  [ "$(jq '.running | length' "$P")" = 1 ]
  [ "$(jq -r '[.next[].ref] | join(",")' "$P")" = "n1,n4,n5,n6" ]
  [ "$(jq -r '.next[2].text' "$P")" = "lawyer one" ]
  [ "$(jq -r '.next[2].aliases | join(",")' "$P")" = "n1" ]
  [ "$(jq -r '.next[3].aliases | join(",")' "$P")" = "n0,n2" ]
  [ "$(jq -r '.next[2] | has("session") or has("session_label")' "$P")" = false ]
  [ "$(jq -r '[.parked[].id] | join(",")' "$P")" = "k2,k3" ]
  [ "$(jq -r '.parked[1].aliases | join(",")' "$P")" = "k1" ]
  [ "$(jq '.done | length' "$P")" = 1 ]
  [ "$(jq -c '.ref_counters' "$P")" = '{"n":6,"s":2,"k":3}' ]
  [ "$(jq '.lifetime_jobs' "$P")" = 7 ]
  # threads: a clashing slug is renamed and aliased, question_ref follows the renumbered row, job links are dropped
  [ "$(jq -r '[.threads[].slug] | join(",")' "$P")" = "shared-thread,shared-thread-merged,only-lawyer" ]
  [ "$(jq -r '.threads[0].title' "$P")" = "pointer shared" ]
  [ "$(jq -r '.threads[1].question_ref' "$P")" = n6 ]
  [ "$(jq -c '.threads[1].links.jobs' "$P")" = '[]' ]
  [ "$(jq -r '.aliases.s1' "$P")" = shared-thread ]
  [ "$(jq -r '.aliases.s2' "$P")" = shared-thread-merged ]
  [ "$(jq -r '.aliases | has("shared-thread")' "$P")" = false ]
  [ "$(jq -r '.aliases.n5' "$P")" = only-lawyer ]
  # ledger.md rendered, source in place and unchanged apart from the marker
  [ -s "$SD/pointer/ledger.md" ]
  [ "$(cksum < "$SD/lawyer/ledger.json")" = "$FROM_SUM" ]
  grep -q '^pointer ' "$SD/lawyer/.merged-into"
}

@test "merge: a second run is refused (no duplicate rows)" {
  run merge lawyer pointer
  [ "$status" -eq 0 ]
  run merge lawyer pointer
  [ "$status" -eq 3 ]
  grep -q "already merged" <<<"$output"
  [ "$(jq '.next | length' "$SD/pointer/ledger.json")" = 4 ]
}

@test "merge into a missing folder creates it" {
  run merge lawyer newslot
  [ "$status" -eq 0 ]
  [ "$(jq '.next | length' "$SD/newslot/ledger.json")" = 2 ]
  [ "$(jq -r '[.next[].ref] | join(",")' "$SD/newslot/ledger.json")" = "n1,n2" ]
}

@test "refuses a source with running jobs; nothing is written" {
  P_SUM="$(cksum < "$SD/lawyer/ledger.json")"
  run merge pointer lawyer
  [ "$status" -eq 4 ]
  grep -q "running jobs" <<<"$output"
  [ "$(cksum < "$SD/lawyer/ledger.json")" = "$P_SUM" ]
  [ ! -e "$SD/pointer/.merged-into" ]
}

@test "refuses a source that is a live session's anchor, and this session's own CCXP_SESSION" {
  spawn_sleeper 30; local pid=$SPAWNED_PID
  jq -n --argjson p "$pid" '{session:"sid-1", pid:$p, pid_start:"", repo:"", label:"lawyer", cwd:"/x", last_seen_ts:0}' > "$SD/sid-1.json"
  run merge lawyer pointer
  kill "$pid" 2>/dev/null
  [ "$status" -eq 4 ]
  grep -q "live session" <<<"$output"
  rm -f "$SD/sid-1.json"
  CCXP_SESSION=lawyer run merge lawyer pointer
  [ "$status" -eq 4 ]
  grep -q "own anchor" <<<"$output"
  [ "$(jq '.next | length' "$SD/pointer/ledger.json")" = 2 ]
}

@test "a dead session record does not block the merge" {
  jq -n '{session:"sid-2", pid:999999, pid_start:"", repo:"", label:"lawyer", cwd:"/x", last_seen_ts:0}' > "$SD/sid-2.json"
  run merge lawyer pointer
  [ "$status" -eq 0 ]
}

@test "usage errors, same slot, missing source, corrupt target" {
  run merge; [ "$status" -eq 2 ]
  run merge lawyer; [ "$status" -eq 2 ]
  run merge lawyer lawyer; [ "$status" -eq 2 ]
  run merge nosuch pointer; [ "$status" -eq 2 ]
  run merge lawyer pointer --bogus; [ "$status" -eq 2 ]
  echo 'not json' > "$SD/pointer/ledger.json"
  run merge lawyer pointer; [ "$status" -eq 3 ]
  [ "$(cat "$SD/pointer/ledger.json")" = "not json" ]
}

@test "both ledger locks are released after a merge and after a refusal" {
  run merge lawyer pointer
  [ "$status" -eq 0 ]
  [ ! -e "$SD/lawyer/ledger.json.lock" ] && [ ! -e "$SD/pointer/ledger.json.lock" ]
  run merge pointer lawyer
  [ ! -e "$SD/lawyer/ledger.json.lock" ] && [ ! -e "$SD/pointer/ledger.json.lock" ]
}

@test "a source alias or question_ref that would shadow a live ref of the target is dropped" {
  jq '.done += [{"ref":"n1","text":"old","context":"","closed_at":"x"}] | .aliases = {"n1":"only-lawyer"} | .threads[1].question_ref = "n1"' "$SD/lawyer/ledger.json" > "$SD/l.n" && mv "$SD/l.n" "$SD/lawyer/ledger.json"
  jq '.next = (.next | map(select(.ref != "n1")))' "$SD/lawyer/ledger.json" > "$SD/l.n" && mv "$SD/l.n" "$SD/lawyer/ledger.json"
  run merge lawyer pointer
  [ "$status" -eq 0 ]
  P="$SD/pointer/ledger.json"
  [ "$(jq -r '.aliases | has("n1")' "$P")" = false ]
  [ "$(jq -r '.threads[] | select(.slug == "only-lawyer") | .question_ref' "$P")" = "" ]
}

# two queued jobs in the source, one in the target; the source's q3 clashes with a number the target has used
queued_rows() {
  mkdir -p "$SD/lawyer/prompts" "$SD/pointer/prompts" "$SD/lawyer/ledger.json.checks"
  echo "prompt of three" > "$SD/lawyer/prompts/3.md"
  echo "prompt of nine" > "$SD/lawyer/prompts/9.md"
  echo "prompt of five" > "$SD/pointer/prompts/5.md"
  echo '{"sha":"s"}' > "$SD/lawyer/ledger.json.checks/3.json"
  jq --arg p "$SD/lawyer/prompts" '.lifetime_jobs = 9 | .queued = [
      {job: 3, title: "three", context: "", prompt: "${CLAUDE_CONFIG_DIR}/ccxp-sessions/lawyer/prompts/3.md", agent: "general-purpose/sonnet",
       flags: "repo-changing", task: "", no_task: "n", queued_at: "09:00", queued_on: "2026-12-01", session: "s-old"},
      {job: 9, title: "nine", context: "", prompt: ($p + "/9.md"), agent: "general-purpose/sonnet", flags: "", task: "", no_task: "n",
       queued_at: "09:05", queued_on: "2026-12-01"}]' "$SD/lawyer/ledger.json" > "$SD/l.n" && mv "$SD/l.n" "$SD/lawyer/ledger.json"
  jq --arg p "$SD/pointer/prompts/5.md" '.queued = [{job: 5, title: "five", context: "", prompt: $p, agent: "general-purpose/sonnet",
      flags: "", task: "", no_task: "n", queued_at: "08:00", queued_on: "2026-12-01"}]' "$SD/pointer/ledger.json" > "$SD/p.n" && mv "$SD/p.n" "$SD/pointer/ledger.json"
}

@test "merge: queued jobs come along with their prompts, order and flags, under free job numbers" {
  queued_rows
  run merge lawyer pointer --dry-run
  [ "$status" -eq 0 ]
  grep -q "queued q3 -> q10" <<<"$output"
  [ ! -e "$SD/pointer/prompts/10.md" ]
  run merge lawyer pointer
  [ "$status" -eq 0 ]
  grep -q "2 queued job(s)" <<<"$output"
  grep -q "verified" <<<"$output"
  P="$SD/pointer/ledger.json"
  [ "$(jq -r '[.queued[].job | tostring] | join(",")' "$P")" = "5,10,9" ]
  [ "$(jq -r '[.queued[].title] | join(",")' "$P")" = "five,three,nine" ]
  [ "$(jq -r '.queued[1].flags' "$P")" = repo-changing ]
  [ "$(jq -r '.queued[1] | has("session")' "$P")" = false ]
  [ "$(jq .lifetime_jobs "$P")" = 10 ]
  [ "$(jq -r '.queued[1].prompt' "$P")" = '${CLAUDE_CONFIG_DIR}/ccxp-sessions/pointer/prompts/10.md' ]
  [ "$(cat "$SD/pointer/prompts/10.md")" = "prompt of three" ]
  [ "$(cat "$SD/pointer/prompts/9.md")" = "prompt of nine" ]
  [ -f "$SD/pointer/ledger.json.checks/10.json" ]
  [ -f "$SD/lawyer/prompts/3.md" ]
  # the merged queue pops in order, each with its prompt
  run env CCXP_LEDGER_FILE="$P" bash "$REPO_ROOT/hud/scripts/ledger.sh" queue pop
  [ "$(jq .job <<<"${lines[${#lines[@]} - 1]}")" = 5 ]
  run env CCXP_LEDGER_FILE="$P" bash "$REPO_ROOT/hud/scripts/ledger.sh" queue pop
  [ "$(jq -r .prompt <<<"${lines[${#lines[@]} - 1]}")" = "$SD/pointer/prompts/10.md" ]
}

@test "merge: refused, and nothing written, when a queued job's saved prompt is gone" {
  queued_rows
  mv "$SD/lawyer/prompts/9.md" "$BATS_TEST_TMPDIR/9.md"
  P_SUM="$(cksum < "$SD/pointer/ledger.json")"
  run merge lawyer pointer
  [ "$status" -eq 4 ]
  grep -q "queued r9" <<<"$output"
  grep -q "CCXP_LEDGER_FILE=$SD/lawyer/ledger.json ledger.sh queue drop 9" <<<"$output"
  [ "$(cksum < "$SD/pointer/ledger.json")" = "$P_SUM" ]
  [ ! -e "$SD/pointer/prompts/10.md" ]
  [ ! -e "$SD/lawyer/.merged-into" ]
}

@test "merge: the check after writing counts queued jobs" {
  run bash -c '. "$1"; ms_verify "$2" "{\"next\":0,\"parked\":0,\"threads\":0,\"done\":0,\"queued\":0}" \
    "{\"counts\":{\"next\":0,\"parked\":0,\"threads\":0,\"done\":0,\"queued\":1},\"oldrefs\":[],\"threads_new\":[],\"jobs\":[{\"new\":10}]}"' \
    _ "$REPO_ROOT/_session/merge-slot.sh" "$SD/pointer/ledger.json"
  [ "$status" -ne 0 ]
}
