#!/usr/bin/env bats
# retro/scripts/interventions.sh: deviation rate and human-changed PR review.
# Offline: shared fake gh, temp ledger via CCXP_LEDGER_FILE. Nothing real is read.

load test_helper

S="$REPO_ROOT/retro/scripts/interventions.sh"

setup() {
  FX="$BATS_TEST_TMPDIR/ghfx"; mkdir -p "$FX"
  fake_gh "$FX"
  export INTERVENTIONS_GH=gh
  export CCXP_LEDGER_FILE="$BATS_TEST_TMPDIR/ledger.json"
  cat > "$FX/pr_list_state_all_search_created_2026_10_23_json_number_title_state_mergedAt_createdAt_headRefName_reviews_commits_limit_40.json" <<'J'
[
 {"number":1,"title":"feat: a (T20000101-000001)","state":"MERGED","mergedAt":"2026-10-24T00:00:00Z","createdAt":"2026-10-24T00:00:00Z","headRefName":"t20000101-000001-a","reviews":[],"commits":[{"messageBody":"Co-Authored-By: Claude Opus"}]},
 {"number":2,"title":"fix: b","state":"MERGED","mergedAt":"2026-10-25T00:00:00Z","createdAt":"2026-10-25T00:00:00Z","headRefName":"t20000101-000002-b","reviews":[{"state":"CHANGES_REQUESTED","author":{"login":"alice"}}],"commits":[{"messageBody":"Co-Authored-By: Claude Opus"}]},
 {"number":3,"title":"fix: c","state":"CLOSED","mergedAt":null,"createdAt":"2026-10-26T00:00:00Z","headRefName":"t20000101-000003-c","reviews":[{"state":"CHANGES_REQUESTED","author":{"login":"ci[bot]"}}],"commits":[{"messageBody":"Co-Authored-By: Claude Opus"}]},
 {"number":4,"title":"docs: d","state":"MERGED","mergedAt":"2026-10-27T00:00:00Z","createdAt":"2026-10-27T00:00:00Z","headRefName":"docs-d","reviews":[],"commits":[{"messageBody":"Co-Authored-By: Claude Opus"},{"messageBody":"manual tweak"}]},
 {"number":6,"title":"feat: e","state":"OPEN","mergedAt":null,"createdAt":"2026-10-28T00:00:00Z","headRefName":"e","reviews":[{"state":"CHANGES_REQUESTED","author":{"login":"github-actions"}}],"commits":[{"messageBody":"Co-Authored-By: Claude Opus"},{"messageHeadline":"Merge branch main into e","messageBody":""}]},
 {"number":5,"title":"old","state":"MERGED","mergedAt":"2026-10-24T00:00:00Z","createdAt":"2026-10-20T00:00:00Z","headRefName":"x","reviews":[],"commits":[]}
]
J
  cat > "$CCXP_LEDGER_FILE" <<'J'
{"running":[{"job":7,"task":"T20000101-000002","prompt":"/p/prompt.md","context":"/c/ctx.md","resumed":2}],
 "done":[{"ref":"n1","closed_at":"2026-10-25T00:00:00Z"},{"ref":"n2","closed_at":"2026-10-01T00:00:00Z"}]}
J
}

@test "interventions: deviation rate and review list" {
  run bash "$S" --since 2026-10-23T12:00:00Z
  [ "$status" -eq 0 ]
  [ "$(jq .prs.total <<<"$output")" = 5 ]
  [ "$(jq .prs.intervened <<<"$output")" = 3 ]
  [ "$(jq .prs.deviation_rate_pct <<<"$output")" = 60 ]
  [ "$(jq -r '.review[]|select(.pr==2)|.reasons|join(",")' <<<"$output")" = changes_requested ]
  [ "$(jq -r '.review[]|select(.pr==3)|.reasons|join(",")' <<<"$output")" = closed_unmerged ]
  [ "$(jq -r '.review[]|select(.pr==4)|.reasons|join(",")' <<<"$output")" = human_commit ]
}

@test "interventions: traces task and prompt from the ledger" {
  run bash "$S" --since 2026-10-23T12:00:00Z
  [ "$(jq -r '.review[]|select(.pr==2)|.task' <<<"$output")" = T20000101-000002 ]
  [ "$(jq -r '.review[]|select(.pr==2)|.prompt' <<<"$output")" = /p/prompt.md ]
  [ "$(jq -r '.review[]|select(.pr==3)|.prompt' <<<"$output")" = "" ]
}

@test "interventions: ledger counts" {
  run bash "$S" --since 2026-10-23T12:00:00Z
  [ "$(jq .ledger.human_next_closed <<<"$output")" = 1 ]
  [ "$(jq .ledger.job_restarts <<<"$output")" = 2 ]
}

@test "interventions: missing ledger is fine, gh failure exits 3, no args exits 2" {
  rm "$CCXP_LEDGER_FILE"
  run bash "$S" --since 2026-10-23T12:00:00Z
  [ "$status" -eq 0 ]
  [ "$(jq .ledger.job_restarts <<<"$output")" = 0 ]
  FAKE_GH_FAIL='pr list' run bash "$S" --since 2026-10-23T12:00:00Z
  [ "$status" -eq 3 ]
  run bash "$S"
  [ "$status" -eq 2 ]
}
