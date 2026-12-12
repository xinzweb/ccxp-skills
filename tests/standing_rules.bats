#!/usr/bin/env bats
# agent-pairing/standing-rules.md must stay short, numbered, carry every fixed safety rule,
# and cover each safety rule the persona's "Writing a job prompt" section lists (T20261211-124446).

load test_helper
setup() {
  RULES="$REPO_ROOT/agent-pairing/standing-rules.md"
  PERSONA="$REPO_ROOT/agent-pairing/assets/ccxp-agent.md"
  JOBSEC="$BATS_TEST_TMPDIR/jobsec.txt"
  awk '/^## Writing a job prompt/{f=1;next} /^## /{f=0} f' "$PERSONA" > "$JOBSEC"
}

@test "standing-rules file exists and stays under 40 lines" {
  [ -f "$RULES" ]
  [ "$(wc -l < "$RULES")" -le 40 ]
}

@test "rules are numbered 1..N without gaps" {
  n=$(grep -cE '^[0-9]+\. ' "$RULES")
  [ "$n" -ge 9 ]
  for i in $(seq 1 "$n"); do grep -qE "^${i}\. " "$RULES"; done
}

@test "file carries the fixed safety rules" {
  for k in 'secrets' '--admin' 'ALL required checks' 'independent review' 'trash.sh' 'TRASH <dir>' 'attribution' 'uptime' 'Workflow or ScheduleWakeup' 'NEEDS INPUT'; do
    grep -qF -- "$k" "$RULES" || { echo "missing: $k"; return 1; }
  done
}

@test "persona job-prompt section is not ahead of the file (rule parity)" {
  [ -s "$JOBSEC" ]
  # each safety keyword the persona's section lists must also be in the file
  for k in 'secrets' '--admin' 'ALL required' 'attribution' 'Workflow or ScheduleWakeup' 'NEEDS INPUT'; do
    if grep -qF -- "$k" "$JOBSEC"; then
      grep -qF -- "$k" "$RULES" || { echo "persona lists '$k' but the file lacks it"; return 1; }
    fi
  done
  # the delete-ban line lives in the persona's "Deleting things" section
  grep -qF 'trash.sh' "$PERSONA"
  grep -qF 'trash.sh' "$RULES"
}

@test "delete ban has no carve-outs and matches the persona line" {
  line=$(grep -E '^5\. ' "$RULES")
  [[ "$line" == *"Never delete with the shell. To delete anything, run"* ]]
  [[ "$line" != *"outside"* ]]
  grep -qF 'Never delete with the shell. To delete anything, run' "$PERSONA"
}

@test "merge and bypass rules keep the persona's strict clauses" {
  grep -qF 'no `--admin` and no branch-protection bypass' "$RULES"
  grep -qF 'wait for ALL required checks' "$RULES"
  grep -qF 'never judge from an assumed memory size or core count' "$RULES"
}

@test "a persona pointer, when present, names a file that exists" {
  if grep -qF 'standing-rules.md' "$PERSONA"; then
    [ -f "$REPO_ROOT/agent-pairing/standing-rules.md" ]
  fi
}

@test "persona pointer, once added, sits in the job-prompt section" {
  if grep -qF 'standing-rules.md' "$PERSONA"; then
    grep -qF 'standing-rules.md' "$JOBSEC"
  fi
}
