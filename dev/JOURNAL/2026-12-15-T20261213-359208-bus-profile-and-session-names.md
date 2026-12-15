---
estimation: 3
scheduled: 2026-12-07
status: Done
source: owner request, this conversation, 2026-12-13
description: Bus address is <profile>/<session>; profile renamable without hand edits; session name is the anchor and the ledger slot name
claimed_by:
claimed_role:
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

## Closed (2026-12-15)

- Shipped in PR #400 (commits `dc0fe239`, `da594537`): `_bus/bus.sh` (`name`, `bus_cmd_name`, `bus_rename_registry`, `bus_known_profiles`, `prune --registry`), `_session/session.sh` (anchor is a bus-safe key, anchor rename moves the bus mailbox), `tests/bus_names.bats`. Claim in PR #502.
- Closed in a later run: the task file stayed in `dev/TODO/` after #400 merged, so this run checked every done criterion against `main` and only closed it, no new code.
- Done criteria, each checked on `main` (2026-12-15):
  - `bus.sh name <new>` renames: `tests/bus_names.bats` cases 1-6, 14 (registry and mailbox carried over, exit 7 for a used name, bad name and email refused, `allow_from` kept); `bus/SKILL.md` line 20 and 72 document `/bus name`.
  - `info` shows `<profile>/<session>` and lists only real profiles and anchors: cases 2, 7, 8, 9.
  - Session name = anchor = ledger slot = bus slug: cases 10 to 13 and 15, including `/session anchor` rename and `merge-slot`.
  - Docs and bats with temp profile and bus root: `_bus/README.md` Names paragraph, `dev/docs/cross-account-bus-spec.md` lines 308-310, `bus/SKILL.md`; tests use `mktemp` dirs and sleep pids.
- Verified now: `bats tests/bus_names.bats tests/bus.bats` ran with a temp `CLAUDE_CONFIG_DIR`, 0 failures.
- Quality probe: not re-run (no code change in this close); no record for this task exists in `dev/quality/metrics.jsonl`.
- Follow-ups: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class close (the code and its tests landed in PR #400).
- Verification (`ccxp-skills:verification-before-completion`): yes, fresh bats run and per-criterion evidence at close.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck.
- Receiving code review (`superpowers:receiving-code-review`): no, the claim PR review was a clean bill.
