#!/usr/bin/env bats
# Tests for customer-support/scripts/run_plan.sh (T20261211-242009).
# Pure planner: flags in, `NEXT=<step> REASON=...` out. No gh, no network;
# fixtures are plain flag sets (no real issue is read or touched).

load test_helper
setup() {
  SCRIPT="$REPO_ROOT/customer-support/scripts/run_plan.sh"
}

_next() { echo "$output" | sed -E 's/^NEXT=([^ ]+) .*/\1/'; }

_plan() { run bash "$SCRIPT" "$@"; [ "$status" -eq 0 ]; }

@test "output shape is one NEXT=<step> REASON=<text> line" {
  _plan --label status:new
  [[ "$output" =~ ^NEXT=[a-z-]+\ REASON=.+ ]]
  [ "$(echo "$output" | wc -l)" -eq 1 ]
}

@test "new/none with no task: intake" {
  _plan --label status:new; [ "$(_next)" = intake ]
  _plan --label none; [ "$(_next)" = intake ]
}

@test "new/none with a task: triage" {
  _plan --label status:new --task open; [ "$(_next)" = triage ]
  _plan --label none --task open; [ "$(_next)" = triage ]
}

@test "triaged with task: start; without task: intake" {
  _plan --label status:triaged --task open; [ "$(_next)" = start ]
  _plan --label status:triaged; [ "$(_next)" = intake ]
}

@test "in-progress: drive until the task is done or a PR merged" {
  _plan --label status:in-progress --task open; [ "$(_next)" = drive ]
  _plan --label status:in-progress --task open --pr open; [ "$(_next)" = drive ]
}

@test "in-progress, work done: evidence, then draft, then await-approval, then deliver" {
  _plan --label status:in-progress --task done; [ "$(_next)" = evidence ]
  _plan --label status:in-progress --pr merged --task open; [ "$(_next)" = evidence ]
  _plan --label status:in-progress --task done --evidence ok; [ "$(_next)" = draft ]
  _plan --label status:in-progress --task done --evidence ok --draft unapproved; [ "$(_next)" = await-approval ]
  _plan --label status:in-progress --task done --evidence ok --draft approved; [ "$(_next)" = deliver ]
}

@test "an approved draft without evidence never reaches deliver" {
  _plan --label status:in-progress --task done --draft approved
  [ "$(_next)" = evidence ]
}

@test "delivered with marker: done; customer comment after delivery: report only" {
  _plan --label status:delivered --marker yes --evidence ok; [ "$(_next)" = done ]
  _plan --label status:delivered --marker yes --customer-comment-after-delivery yes
  [ "$(_next)" = report-customer-comment ]
}

@test "premature-deliver timeline: delivered, no marker, no evidence is reported, never accepted or closed" {
  # Fixture shape of the synxdb-support#21 regression: label self-reported
  # delivered while the publish had failed silently (no verified artifact).
  _plan --label status:delivered --marker no --evidence none --task done --pr merged
  [ "$(_next)" = report-premature-delivery ]
}

@test "premature-deliver timeline step by step: only evidence lets the plan reach deliver" {
  _plan --label status:in-progress --task done --pr merged
  [ "$(_next)" = evidence ]
  _plan --label status:in-progress --task done --pr merged --evidence ok --draft approved
  [ "$(_next)" = deliver ]
  _plan --label status:delivered --marker no --evidence ok
  [ "$(_next)" = report-unmarked-delivery ]
}

@test "blocked and needs-upstream report and exit" {
  _plan --label status:blocked --task open; [ "$(_next)" = report-blocked ]
  _plan --label status:needs-upstream --task open; [ "$(_next)" = report-needs-upstream ]
}

@test "awaiting customer clarification pauses pre-delivery states" {
  _plan --label status:in-progress --task open --awaiting-customer yes
  [ "$(_next)" = report-awaiting-customer ]
}

@test "non-support issue, PR url, closed issue, terminal label: stop (change nothing)" {
  _plan --label none --kind non-support; [ "$(_next)" = stop ]
  _plan --label none --kind pr; [ "$(_next)" = stop ]
  _plan --label status:in-progress --issue-state closed; [ "$(_next)" = stop ]
  _plan --label status:wontfix; [ "$(_next)" = stop ]
  _plan --label status:duplicate; [ "$(_next)" = stop ]
}

@test "task already Done on a triaged issue: resumes from the label, not from scratch" {
  _plan --label status:triaged --task done; [ "$(_next)" = start ]
}

@test "the planner never plans accept, reject, close or request-confirm" {
  local l t pr e d m steps=""
  for l in none status:new status:triaged status:in-progress status:blocked status:needs-upstream status:delivered status:wontfix; do
    for t in none open done; do
      for e in none ok; do
        for d in none unapproved approved; do
          for m in yes no; do
            out=$(bash "$SCRIPT" --label "$l" --task "$t" --evidence "$e" --draft "$d" --marker "$m")
            steps+=" $(echo "$out" | sed -E 's/^NEXT=([^ ]+) .*/\1/')"
          done
        done
      done
    done
  done
  [[ "$steps" != *" accept"* ]]
  [[ "$steps" != *" reject"* ]]
  [[ "$steps" != *" close"* ]]
  [[ "$steps" != *" request-confirm"* ]]
}

@test "static: run_plan.sh makes no gh/curl/git call and writes nothing" {
  code=$(grep -vE '^[[:space:]]*#' "$SCRIPT" | sed -E 's/[[:space:]]#.*$//')
  if grep -qE '(^|[^a-z-])(gh|curl|git|tee|rm|mv)([[:space:]]|$)|cs-gh|labels\.sh|transition\.sh' <<<"$code"; then false; fi
  # the only redirections are to stderr
  if grep -E '>' <<<"$code" | grep -vE '>&2|<<<|echo "NEXT' | grep -q .; then false; fi
}

@test "bad usage: unknown flag, missing label, bad enum, unknown label exit 2" {
  run bash "$SCRIPT" --bogus x; [ "$status" -eq 2 ]
  run bash "$SCRIPT"; [ "$status" -eq 2 ]
  run bash "$SCRIPT" --label status:new --task maybe; [ "$status" -eq 2 ]
  run bash "$SCRIPT" --label status:weird; [ "$status" -eq 2 ]
  run bash "$SCRIPT" --label; [ "$status" -eq 2 ]
}
