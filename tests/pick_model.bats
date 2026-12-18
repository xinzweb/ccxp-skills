#!/usr/bin/env bats
# Tests for agent-pairing/scripts/pick-model.sh: job kind (and autopilot estimation/type) to haiku|sonnet|opus.

load test_helper
PICK="$REPO_ROOT/agent-pairing/scripts/pick-model.sh"

setup() {
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  mkdir -p "$CLAUDE_CONFIG_DIR"
  export CCXP_LEDGER_FILE="$CLAUDE_CONFIG_DIR/ccxp-ledger.json"
  export CCXP_DECISIONS_FILE="$CLAUDE_CONFIG_DIR/ccxp-decisions.json"
}

function decisions() { # decisions '<json array body>' (entries listed oldest first, with ascending added_at)
  printf '{"schema":1,"counter":9,"decisions":[%s]}' "$1" >"$CCXP_DECISIONS_FILE"
}

@test "table: every kind maps to its model" {
  for pair in lookup=haiku status-probe=haiku docs=sonnet record-answers=sonnet code=sonnet review=sonnet \
    research=sonnet design=sonnet debug=sonnet rca=sonnet autopilot=sonnet; do
    run bash "$PICK" "${pair%%=*}"
    [ "$status" -eq 0 ]; [ "$output" = "${pair##*=}" ]
  done
}

@test "bad kind, missing kind and bad option are exit 2" {
  run bash "$PICK" nonsense; [ "$status" -eq 2 ]
  run bash "$PICK"; [ "$status" -eq 2 ]
  run bash "$PICK" code --bogus; [ "$status" -eq 2 ]
  run bash "$PICK" code --owner; [ "$status" -eq 2 ]
  run bash "$PICK" code extra; [ "$status" -eq 2 ]
}

@test "--explain names the source" {
  run bash "$PICK" lookup --explain; [ "$output" = "haiku table: lookup" ]
  run bash "$PICK" lookup --owner opus --explain; [ "$output" = "opus owner" ]
}

@test "owner choice wins over decision, config and table" {
  decisions '{"ref":"d1","text":"model-pick: lookup=sonnet","status":"active"}'
  echo '{"modelPick":{"lookup":"sonnet"}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" lookup --owner opus; [ "$output" = opus ]
}

@test "fable is refused everywhere: --owner exits 2, a decision or config naming it is skipped" {
  run bash "$PICK" code --owner fable; [ "$status" -eq 2 ]
  decisions '{"ref":"d1","text":"model-pick: design=fable","status":"active"}'
  run bash "$PICK" design; [ "$output" = sonnet ]
  rm "$CCXP_DECISIONS_FILE"
  echo '{"modelPick":{"code":"fable","all":"fable"}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" code; [ "$output" = sonnet ]
  rm "$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  for k in lookup docs design autopilot research; do run bash "$PICK" "$k"; [ "$output" != fable ]; [ "$output" != opus ]; done
}

@test "jobs are never opus from the table; an owner-named opus is an explicit choice and is honoured" {
  for k in lookup status-probe docs record-answers code review research design debug rca autopilot; do run bash "$PICK" "$k"; [ "$output" != opus ]; done
  run bash "$PICK" research --owner opus --explain; [ "$output" = "opus owner" ]
}

@test "bad --owner value is exit 2, never a fallback" {
  run bash "$PICK" lookup --owner gpt; [ "$status" -eq 2 ]
  run bash "$PICK" lookup --owner ""; [ "$status" -eq 2 ]
}

@test "active decision beats config and table; kind match beats all" {
  echo '{"modelPick":{"research":"haiku"}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  decisions '{"ref":"d1","text":"model-pick: all=sonnet","status":"active"},{"ref":"d2","text":"model-pick: research=opus","status":"active"}'
  run bash "$PICK" research --explain; [ "$output" = "opus decision" ]
  run bash "$PICK" lookup --explain; [ "$output" = "sonnet decision" ]
}

@test "newest active decision wins; retired and superseded ones are ignored" {
  decisions '{"ref":"d1","text":"model-pick: code=haiku","status":"active","added_at":"2026-12-01T00:00:00Z"},{"ref":"d2","text":"model-pick: code=opus","status":"active","added_at":"2026-12-02T00:00:00Z"},{"ref":"d3","text":"model-pick: code=haiku","status":"retired","added_at":"2026-12-03T00:00:00Z"},{"ref":"d4","text":"model-pick: code=haiku","status":"superseded","added_at":"2026-12-04T00:00:00Z"}'
  run bash "$PICK" code; [ "$output" = opus ]
}

@test "decision text must be exactly the model-pick line; others are ignored" {
  decisions '{"ref":"d1","text":"never use model-pick: code=opus","status":"active"},{"ref":"d2","text":"model-pick: code=gpt","status":"active"},{"ref":"d3","text":"model-pick: nonsense","status":"active"}'
  run bash "$PICK" code; [ "$output" = sonnet ]
}

@test "decision store follows CCXP_DECISIONS_FILE; a tier prefix is accepted; repo-scoped decisions never apply" {
  decisions '{"ref":"d1","text":"model-pick: code=opus","status":"active"}'
  printf '{"schema":1,"counter":2,"decisions":[{"ref":"d1","text":"[T1] model-pick: code=haiku","status":"active","scope":"global"},{"ref":"d2","text":"model-pick: code=opus","status":"active","scope":"repo:x","added_at":"2099-01-01T00:00:00Z"}]}' >"$BATS_TEST_TMPDIR/other.json"
  CCXP_DECISIONS_FILE="$BATS_TEST_TMPDIR/other.json" run bash "$PICK" code; [ "$output" = haiku ]
}

@test "config modelPick: kind, all, and invalid values fall through" {
  echo '{"modelPick":{"lookup":"sonnet","all":"opus"}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" lookup --explain; [ "$output" = "sonnet config" ]
  run bash "$PICK" docs --explain; [ "$output" = "opus config" ]
  echo '{"modelPick":{"lookup":"gpt","all":5}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" lookup; [ "$output" = haiku ]
  echo 'not json' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" lookup; [ "$output" = haiku ]
  echo '{"modelPick":"opus"}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" lookup; [ "$output" = haiku ]
}

@test "malformed or missing decisions file falls through to config then table" {
  echo 'garbage' >"$CCXP_DECISIONS_FILE"
  run bash "$PICK" design; [ "$output" = sonnet ]
  rm "$CCXP_DECISIONS_FILE"
  run bash "$PICK" design; [ "$output" = sonnet ]
}

@test "autopilot cycles are sonnet whatever the estimation, type or task file (the options are accepted and ignored)" {
  for e in 1 3 5 8; do run bash "$PICK" autopilot --estimation "$e" --type feature; [ "$output" = sonnet ]; done
  for ty in research rca spike bug; do run bash "$PICK" autopilot --estimation 8 --type "$ty"; [ "$output" = sonnet ]; done
  t="$BATS_TEST_TMPDIR/T1-x.md"
  printf -- '---\nstatus: Open\nestimation: 8\ntype: research\n---\n' >"$t"
  run bash "$PICK" autopilot --task-file "$t" --explain; [ "$output" = "sonnet table: autopilot" ]
  run bash "$PICK" autopilot --task-file "$BATS_TEST_TMPDIR/missing.md"; [ "$output" = sonnet ]
  echo '{"modelPick":{"autopilot":"haiku"}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" autopilot --estimation 8; [ "$output" = haiku ]   # an owner pin still wins
}

@test "sourceable: sourcing defines pick-model without running it" {
  run bash -c ". '$PICK' && pick-model lookup"
  [ "$output" = haiku ]
}

@test "autopilot dispatch text passes the picked model and records it in the ledger line" {
  grep -q 'pick-model.sh' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q -- '--agent general-purpose/\$MODEL' "$REPO_ROOT/autopilot/SKILL.md"
  grep -q 'pick-model.sh autopilot' "$REPO_ROOT/autopilot/parallel.md"
  grep -q -- '--agent general-purpose/\$MODEL' "$REPO_ROOT/autopilot/parallel.md"
}

@test "the docs name every kind the script accepts" {
  doc="$REPO_ROOT/agent-pairing/model-picking.md"
  for k in lookup status-probe docs record-answers code review research design debug rca autopilot; do
    grep -q "\`$k\`" "$doc"
  done
}

@test "an all pin applies to autopilot and may name any model, haiku included" {
  decisions '{"ref":"d1","text":"model-pick: all=haiku","status":"active"}'
  run bash "$PICK" autopilot --estimation 8; [ "$output" = haiku ]
  rm "$CCXP_DECISIONS_FILE"
  echo '{"modelPick":{"all":"opus"}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$PICK" autopilot --estimation 1; [ "$output" = opus ]   # an owner-set pin is an explicit choice
}

@test "model-picking.md is linked from the agent-pairing skill and is the throttling spec: DOP only, no model switch, no fable, worked examples" {
  grep -q 'model-picking.md' "$REPO_ROOT/agent-pairing/SKILL.md"
  doc="$REPO_ROOT/agent-pairing/model-picking.md"
  grep -qi 'written instruction' "$doc"
  grep -q 'AMBER: 2 jobs at a time' "$doc"
  grep -q 'RED: 1 job at a time' "$doc"
  grep -q 'There is no model switching' "$doc"
  grep -q 'fable. is refused' "$doc"
  grep -q 'steady 40%/h' "$doc"
  grep -q 'USAGE_MODE_SPAN' "$doc"
  ! grep -q '/model sonnet' "$doc"
}

@test "a failing ledger.sh falls through to config, then the table" {
  d="$BATS_TEST_TMPDIR/plug"
  mkdir -p "$d/agent-pairing/scripts" "$d/hud/scripts" "$d/_session"
  cp "$PICK" "$d/agent-pairing/scripts/"; cp "$REPO_ROOT/_session/profile-dir.sh" "$d/_session/"
  printf '#!/usr/bin/env bash\necho boom >&2\nexit 1\n' >"$d/hud/scripts/ledger.sh"
  run bash "$d/agent-pairing/scripts/pick-model.sh" research; [ "$status" -eq 0 ]; [ "$output" = sonnet ]
  echo '{"modelPick":{"research":"haiku"}}' >"$CLAUDE_CONFIG_DIR/ccxp-hud.json"
  run bash "$d/agent-pairing/scripts/pick-model.sh" research; [ "$output" = haiku ]
}

@test "model-picking.md carries the kind mapping, the sonnet fallback and the standing-preference line" {
  doc="$REPO_ROOT/agent-pairing/model-picking.md"
  grep -q 'heaviest kind involved' "$doc"
  grep -q 'means `sonnet`' "$doc"
  grep -q 'model-pick: research=sonnet' "$doc"
}
