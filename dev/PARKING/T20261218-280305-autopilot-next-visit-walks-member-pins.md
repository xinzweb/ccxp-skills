---
status: Parked
estimation: 1
depends_on: [T20261218-272044, T20261218-198333, T20261218-423806, T20261218-419896]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18; "n31, option B", 2026-12-19)
description: hub_walk switch; next-visit walks the pins segment across members
---

# T20261218-280305: `hub_walk` switch; `next-visit` walks the pins segment across members

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (sections "Plan", "The cursor").
- New config key `hub_walk`, `0` off (default) or `1` on: add `hub_walk 0 0 1` to `_ap_config_spec` (`autopilot/scripts/autopilot-state.sh:1553-1556`) and let `_ap_config_raw` accept `0` for it as for `quota_steer` (`:1559-1563`). Missing or `0` = today's output, byte for byte.
- Staging only: this task ships the pins segment (with `hub_walk` `1`, on a hub repo, `ap-next-visit` `:1045-1087` first yields the `--all` pins as `<slug>:T<id>`, each read from its member clone's `queue.md`, then H's own order as today); the member `queue.md` segments follow in T20261218-218958 under the same key. The old `pins`/`all` values are not config values.
- A pin whose member is H itself is yielded as a bare `T<id>` (H's slug is mapped back), so H's state keys stay unchanged.
- New `clone-of <id> [--slot N]` prints the root to pass to `task-ready.sh --root` (H's work root for a bare id).
- Per-repo prune: `AP_JQ_VISIT_PRUNE` (`:1041`) takes `$live` per repo and never prunes a repo whose clone could not be read (`_ap_live_ids` `:1032-1039`), so qualified `visit_log` keys survive.
- A not-ready member (T20261218-419896) is passed over, never an error; exit 3 (`:1056`) stays for H's own missing queue; the pin, in-flight, visited, leaf and `target-repo:` rules apply per repo (`_ap_foreign` `:1014`).
- Existing `daily_cycle_cap`, `daily_merge_cap`, `max_dop`, `reserved_slots`, `idle_retry_minutes` and `probe_recheck_hours` are untouched.
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: `config set hub_walk 1` and `0` work, `2` is refused; unset or `0` gives byte-identical `next-visit` output to today.
- `tests/autopilot_state.bats`: a pin naming H itself comes back bare, a member's pin qualified.
- `tests/autopilot_state.bats`: two members with pins give the qualified ids in pin order, then H's own tier order.
- `tests/autopilot_state.bats`: a not-ready member is skipped and the next pin is returned; a gated or claimed pin is passed over.
- `tests/autopilot_state.bats`: a `visit` of a qualified id survives the next `visit` of a bare one (prune); a member task deleted in its clone is pruned, an unreadable member's entries are kept.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.

## Parked (2026-12-31)

autopilot is off; the owner parked the hub walk on 2026-12-31 (84 go). Bring back when autopilot is switched on again for several repositories
