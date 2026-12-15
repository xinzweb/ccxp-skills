---
status: Design
estimation: 2
type: feature
source: spike T20261207-304946 (dev/docs/2026-12-12-consent-native-permission-rules-spike.md)
related: T20261207-304946, T20261019-187676, E4
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261212-318412: Authz list to native ask and deny rules (generator, owner applies)

## Problem

- The spike adopted a stricter native layer: `no` and unlisted authz keys become `ask` rules, `admin_or_bypass` a hard `deny`, `yes` keys emit nothing, never an `allow`.
- Prototype: `hud/scripts/authz-rules.sh`, `tests/authz_rules.bats`.

## Plan

- First verify two doc gaps on a throwaway session with a temp settings file: does `ask` still prompt under `bypassPermissions`, and what does `ask` do in an unattended `-p` run (autopilot jobs must stop visibly, not hang).
- Add `ledger.sh authz rules` (prints the fragment from the effective list, writes nothing); document in `hud/README.md` and `agent-pairing/consent.md` that the list stays the source of truth and the fragment is stricter only.
- Applying the fragment to any `settings.json` is an owner action: the task prints it and stops.
- Reclaim follow-up (separate, in T20261019-187676): reuse the `session.sh` pid plus pid_start liveness for immediate reclaim of a dead session's claim.

## Done criteria

- `bats tests/authz_rules.bats` green; consent wording unchanged (diff of `agent-pairing/consent.md` adds no allow).
