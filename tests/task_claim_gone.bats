#!/usr/bin/env bats
# A claim whose clone is gone is reclaimable in any status (T20261219-379897).

load test_helper
setup() {
  . "$REPO_ROOT/_session/task_claim.sh"
  ID=cc1-a1b2c3d4:9f8e7d6c5b4a3210
}

@test "gone: reclaimable in any status, with no wait" {
  local s
  for s in Open Design "In Progress" Review Blocked; do
    [ "$(_tc_reclaim_decide "$s" $ID 0 0 12 '' gone 1 48)" = "reclaimable" ] || { echo "$s"; return 1; }
  done
}

@test "a holder alive or unknown in another status stays live" {
  local h
  for h in alive unknown dead ''; do
    [ "$(_tc_reclaim_decide Design $ID 99999 99999 12 '' "$h" 1 48)" = "live" ] || { echo "$h"; return 1; }
  done
}

@test "gone yields to a live CI run and to a human claimant" {
  [ "$(_tc_reclaim_decide Design $ID 0 0 12 1 gone 1 48)" = "live" ]
  [ "$(_tc_reclaim_decide Design Alex 0 0 12 '' gone 1 48)" = "live" ]
  [ "$(_tc_reclaim_decide Design none 0 0 12 '' gone 1 48)" = "live" ]
}
