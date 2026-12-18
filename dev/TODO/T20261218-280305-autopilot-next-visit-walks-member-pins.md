---
status: Open
estimation: 1
depends_on: [T20261218-272044, T20261218-198333, T20261218-423806, T20261218-419896]
source: design T20261218-272044 (owner: "979 option A", 2026-12-18)
description: next-visit walks pins across members (hub_walk=pins)
---

# T20261218-280305: `next-visit` walks pins across members (`hub_walk=pins`)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Design: `dev/TODO/T20261218-272044-autopilot-started-from-hub-follows-the-hub.md` (section "Design for A").
- New config key `hub_walk` (`0|pins|all`, `_ap_config_spec` `autopilot-state.sh:1488-1491`); with `pins` on a hub repo, `ap-next-visit` (`:1042-1084`) first yields the `--all` pins as `<slug>:T<id>`, each read from its member clone's `queue.md`, then H's own order as today.
- A pin whose member is H itself is yielded as a bare `T<id>` (H's own slug is mapped back to the unqualified form), so H's state keys stay unchanged.
- New `clone-of <id> [--slot N]` prints the root to pass to `task-ready.sh --root` (H's work root for a bare id).
- Per-repo prune: `AP_JQ_VISIT_PRUNE` (`:1038`) takes `$live` per repo and never prunes a repo whose clone could not be read (`_ap_live_ids` `:1029-1036`), so qualified `visit_log` keys survive from the first stage.
- A non-`ok` member is passed over, never an error; exit 3 stays for H's own missing queue; the pin, in-flight, visited, leaf and `target-repo:` rules apply per repo (`_ap_foreign` `:1011-1021`).
- No version bump, no release; docs and tests in the same PR as the code.

## Test plan (BATS)

- `tests/autopilot_state.bats`: a pin naming H itself comes back bare, a member's pin qualified.
- `tests/autopilot_state.bats`: two members with pins give the qualified ids in pin order, then H's own tier order.
- `tests/autopilot_state.bats`: a failed member is skipped and the next pin is returned; a gated or claimed pin is passed over.
- `tests/autopilot_state.bats`: a `visit` of a qualified id survives the next `visit` of a bare one (prune); a member task deleted in its clone is pruned, an unreadable member's entries are kept.
- `tests/autopilot_state.bats`: `hub_walk` unset or `0` gives byte-identical output to today.

## Done criteria

- [ ] The listed tests exist, fail before the change and pass after; the repo's test suite is green.
