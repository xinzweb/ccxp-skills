---
status: Design
estimation: 1
source: 'owner conversation 2026-12-20 (job 1406), asked "in our hud, do we have a queue for the WORKING due to the AMBER limit?"'
description: a queued state in the HUD ledger for jobs the usage-mode (dop) gate refused
type: feature
claimed_by: cc1-9f320372:14a6637e8cbf9ecf
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261220-268959: HUD queued jobs: a ledger queue for jobs the dop gate refused

## Problem

- **Type**: feature
- A job refused by the dop gate (`hooks/dop-hook.sh`, `agent-pairing/scripts/dop-gate.sh`) exists only in the dispatcher's head: the HUD (`hud/scripts/ledger.sh`) has no queued state, so it is lost on restart and invisible.
- Wanted: `ledger.sh queue add|list|pop|drop`; queued rows survive a restart and are never counted as running (`hud/scripts/ledger-running.sh` stays the one running-now definition).
- Wanted: the HUD shows `QUEUED n` next to WORKING with an emoji in the style of its other state emojis, in the band and in `/hud` details; the hud-data JSON gets a queued count.
- Wanted: dispatcher persona (`agent-pairing/assets/ccxp-agent.md`) and `agent-pairing/hud-ledger.md` say: gate refuses, `queue add`; a job finishes and the gate has a slot, `queue pop` and dispatch; session-start reconcile includes the queue.
- Wanted: `dop-hook.sh` refusal message names `ledger.sh queue add`.
- Done when: bats tests for add/list/pop/drop, restart persistence, HUD count and emoji, the gate not counting queued rows. MINOR change (d100000184), no version bump or release.
