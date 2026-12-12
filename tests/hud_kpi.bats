#!/usr/bin/env bats
# Tests for the ops KPI cell data (hud/scripts/hud-kpi.sh). Sample JSON in temp dirs only.

load test_helper
KPI="$REPO_ROOT/hud/scripts/hud-kpi.sh"
# 2026-12-10T08:00:00Z
T0=1796889600

setup() {
  export HUD_KPI_DIR="$BATS_TEST_TMPDIR/ccxp-kpi" HUD_KPI_NOW=$((T0 + 3600))
  unset HUD_KPI_OFF HUD_KPI_MAX_AGE
  mkdir -p "$HUD_KPI_DIR"
}
kpi() { bash -c "source '$KPI'; hud-kpi-json $1"; }
FULL='{"generated_at":"2026-12-10T08:00:00Z","ci":{"green_of_7":6},"support":{"backlog":4,"ttfr":{"p90_hours":28.8},"ttr":{"median_hours":120}}}'

@test "a fresh file gives the four values and the time" {
  echo "$FULL" >"$HUD_KPI_DIR/proj.json"
  run kpi proj
  [ "$status" -eq 0 ]
  [ "$output" = "{\"at\":$T0,\"ci_green\":6,\"backlog\":4,\"ttfr_h\":28.8,\"ttr_h\":120}" ]
}

@test "fractional seconds and an epoch generated_at both parse" {
  echo '{"generated_at":"2026-12-10T08:00:00.250Z","ci":{"green_of_7":7}}' >"$HUD_KPI_DIR/a.json"
  run kpi a
  [ "$output" = "{\"at\":$T0,\"ci_green\":7}" ]
  echo "{\"generated_at\":$T0,\"support\":{\"backlog\":0}}" >"$HUD_KPI_DIR/b.json"
  run kpi b
  [ "$output" = "{\"at\":$T0,\"backlog\":0}" ]
}

@test "missing or wrongly typed fields are skipped, not errors" {
  echo '{"generated_at":"2026-12-10T08:00:00Z","ci":"red","support":{"backlog":"many","ttfr":{"p90_hours":-1},"ttr":{"median_hours":5}}}' >"$HUD_KPI_DIR/p.json"
  run kpi p
  [ "$output" = "{\"at\":$T0,\"ttr_h\":5}" ]
}

@test "absent (null): no file, stale, future, no time, no value, bad JSON, bad name, off" {
  run kpi nope; [ "$output" = null ]
  echo "$FULL" >"$HUD_KPI_DIR/p.json"
  HUD_KPI_NOW=$((T0 + 172801)) run kpi p; [ "$output" = null ]
  HUD_KPI_NOW=$((T0 + 172800)) run kpi p; [ "$output" != null ]
  HUD_KPI_NOW=$((T0 - 5)) run kpi p; [ "$output" = null ]
  echo '{"ci":{"green_of_7":6}}' >"$HUD_KPI_DIR/q.json"; run kpi q; [ "$output" = null ]
  echo '{"generated_at":"2026-12-10T08:00:00Z"}' >"$HUD_KPI_DIR/r.json"; run kpi r; [ "$output" = null ]
  echo 'not json' >"$HUD_KPI_DIR/s.json"; run kpi s; [ "$output" = null ]
  echo '[1]' >"$HUD_KPI_DIR/t.json"; run kpi t; [ "$output" = null ]
  echo '{"generated_at":"junk","ci":{"green_of_7":6}}' >"$HUD_KPI_DIR/u.json"; run kpi u; [ "$output" = null ]
  run kpi "'../p'"; [ "$output" = null ]
  run kpi "''"; [ "$output" = null ]
  HUD_KPI_OFF=1 run kpi p; [ "$output" = null ]
}

@test "hud-data carries kpi from the repo-named file and null otherwise" {
  export CCXP_ACTIVE_REPO_FILE="$BATS_TEST_TMPDIR/no-active-repo" HUD_BEHIND_STATE_DIR="$BATS_TEST_TMPDIR/b" HUD_NIGHTLY_OFF=1 HUD_NIGHTLY_STATE_DIR="$BATS_TEST_TMPDIR/n"
  R="$BATS_TEST_TMPDIR/myrepo"; mkdir -p "$R"; git -C "$R" init -q
  echo "$FULL" >"$HUD_KPI_DIR/myrepo.json"
  run bash -c "cd '$R' && echo '{\"cwd\":\"$R\"}' | bash '$REPO_ROOT/hud/scripts/hud-data.sh' | jq -c .kpi"
  [ "$output" = "{\"at\":$T0,\"ci_green\":6,\"backlog\":4,\"ttfr_h\":28.8,\"ttr_h\":120}" ]
  rm "$HUD_KPI_DIR/myrepo.json"
  run bash -c "cd '$R' && echo '{\"cwd\":\"$R\"}' | bash '$REPO_ROOT/hud/scripts/hud-data.sh' | jq -c .kpi"
  [ "$output" = null ]
}
