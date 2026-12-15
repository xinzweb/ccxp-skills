---
estimation: 3
scheduled: 2026-12-07
status: In Progress
source: owner request, this conversation, 2026-12-13
description: Bus address is <profile>/<session>; profile renamable without hand edits; session name is the anchor and the ledger slot name
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261213-359208: Bus profile name and session name as one address

## Problem

- **Type**: feature
- Owner wants a bus address `<profile>/<session>`: profile name per Claude profile (`home` for the personal account, `work` for the work account), session name = the repo/folder the session works on (`home/pointer`, `home/ccxp-skills`, `work/synxdb-team`).
- Owner follow-up: the session name must be the same key as the per-session ledger slot (`ccxp-sessions/<anchor>/`): one name for anchor, ledger folder, HUD and bus session, no bus-only label.
- Gaps found:
  - no supported way to rename a profile (`init --name` only; a rename leaves the old name in `agents.json` as a stale "session" and the new name's mailbox empty)
  - `info` lists session anchors and old profile names in `others` (profiles), e.g. `home`, `pointer`, `reachy` shown as agents next to `work`
  - the bus slug (`bus_slugify`) can differ from the ledger slot name (`session_slot_name`) for an anchor with uppercase or `.`/`_`
  - no test pins bus session name == ledger slot name, across `/session anchor` rename and `merge-slot`
- Decisions: d82 never hardcode a profile path; d98 only repos under the synx org belong to `work`, everything else (xinzweb included) to `home`.

## Done when

- `bus.sh name <new>` renames this profile (mailbox and registry carried over, refuses a name another profile uses, validates the name, never an email); `/bus name` documented
- `info` shows `<profile>/<session>` and lists only real profiles in `others` and only real anchors in `sessions`
- session name == anchor == ledger slot == bus slug, tested (incl. anchor rename and merge-slot)
- docs (SKILL.md, README, spec) and bats tests with temp profile and bus root
