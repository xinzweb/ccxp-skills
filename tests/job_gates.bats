#!/usr/bin/env bats
# Tests for agent-pairing/scripts/job-gates.sh and its callers (T20261124-290097).

load test_helper
JG="$REPO_ROOT/agent-pairing/scripts/job-gates.sh"

@test "print names every gate" {
  run bash "$JG"
  [ "$status" -eq 0 ]
  [[ "$output" == *"fresh independent review"* ]]
  [[ "$output" == *"ALL required checks finished"* ]]
  [[ "$output" == *"never merge while any check is pending"* ]]
  [[ "$output" == *'gh pr merge --rebase'* ]]
  [[ "$output" == *'never `--admin`'* ]]
  [[ "$output" == *'`--auto`'* ]]
  [[ "$output" == *"separate task-close PRs"* ]]
  [[ "$output" == *"only where the user authorized it"* ]]
}

@test "repo, task and authz options are quoted into the paragraph; print subcommand is optional" {
  run bash "$JG" print --repo o/r --task T1 --authz '"merge ok"'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Authorization in o/r for T1: \"merge ok\""* ]]
  [ "$(wc -l <<<"$output")" -eq 1 ]
}

@test "bad option is a usage error" {
  run bash "$JG" --nope
  [ "$status" -eq 2 ]
}

@test "dispatch-prompt and ci-failures prompt carry the whole shared paragraph, no placeholder left" {
  gates="$(bash "$JG" --authz "owner's standing autopilot rule: push, open PRs and merge through /drive's gates for this repo only" --task T1)"
  run bash "$REPO_ROOT/autopilot/scripts/autopilot-state.sh" dispatch-prompt /tmp/c T1
  [ "$status" -eq 0 ]
  [[ "$output" == *"$gates"* ]]
  [[ "$output" != *"__GATES__"* ]]
  run bash "$REPO_ROOT/autopilot/scripts/autopilot-state.sh" dispatch-prompt /tmp/c
  [ "$status" -eq 0 ]
  [[ "$output" == *"gh pr merge --rebase"* && "$output" != *"__GATES__"* ]]
  run bash "$REPO_ROOT/agent-pairing/scripts/ci-failures.sh" prompt 7
  [ "$status" -eq 0 ]
  [[ "$output" == *'never `--admin`'* && "$output" == *"ALL required checks finished"* ]]
}

@test "the owner's words come from a file or stdin, as they are (T20261230-418512)" {
  run bash -c 'printf "%s\n" "merge it, \`not\` \$(this)" | bash "$1" --authz-file -' _ "$JG"
  [ "$status" -eq 0 ]
  [[ "$output" == *'Authorization: merge it, `not` $(this).'* ]]
  run bash "$JG" --authz-file - </dev/null
  [ "$status" -eq 2 ]
}
