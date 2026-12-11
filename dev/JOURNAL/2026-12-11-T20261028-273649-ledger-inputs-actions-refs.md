---
status: Done
scheduled: 2026-12-07
estimation: 2
source: Conversation 2026-10-28 (i283)
description: Persist the dispatcher's open Needs input / Needs your action items and ref counters in the HUD ledger
claimed_by:
claimed_role:
---

# T20261028-273649: Ledger persists inputs, actions and ref counters

## Problem

- **Type**: feature
- The ledger file holds only job rows and parked ids; open questions, user actions and the next `i/a/s/k` refs live only in the dispatcher's context and are lost on restart.

## Solution

- `hud/scripts/ledger.sh` gains `input add|done`, `action add|done`, `ref next|bump`, `show --brief`; new fields `inputs`, `actions`, `ref_counters`.
- Old files keep working; existing subcommands unchanged. `park` bumps `ref_counters.k`.
- Docs: `hud/scripts/ledger.md`; persona wording in `agent-pairing/assets/ccxp-agent.md`.
- Out of scope: plugin version bump, tagging, updating the installed persona copy.

## Closed (2026-12-11)

- Shipped in d4f75bd (`feat(hud): ledger persists open inputs, actions and ref counters`); later evolved into `next add|done`, `ref next|bump`, `show --brief`, threads, with `input`/`action` kept as deprecated aliases of `next` (no new code in this close).
- Verified against main, each Solution bullet:
  - Subcommands and fields: `hud/scripts/ledger.sh` (`next | input | action` case, `ref next|bump`, `show`, `ref_counters`); `park` bumps `k` (`ledger.sh` park handler).
  - Old files keep working: `tests/ledger.bats` "old-shape file keeps working and gains the new fields on first write", "old-shape inputs/actions migrate into next on first write".
  - Tests: "next add/done allocate increasing n refs", "input/action are deprecated aliases", "ref next allocates ...", "park bumps k", "show --brief prints one summary line".
  - Docs: `hud/scripts/ledger.md` (Next, ref counters, threads); persona wording in `agent-pairing/assets/ccxp-agent.md` (ledger source-of-truth paragraph).
- Ran `bats tests/ledger.bats tests/ledger_threads.bats` (temp `CCXP_LEDGER_FILE`): 0 failures. Full `bats tests/` not run (can hang on gh-go/bus tests).
- Out of scope, untouched: version bump, tagging, installed persona copy.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, no code change (verification-only close)
- Verification (`superpowers:verification-before-completion`): yes, bullets checked against main and tests run
- Systematic debugging (`superpowers:systematic-debugging`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, clean bill on the claim PR
