---
status: Done
estimation: 1
type: spike
source: follow-up of T20261207-306853 (dev/docs/2026-12-08-ccxp-best-practice-research.md), 2026-12-08
related: T20261207-306853
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261207-281855: Spike: bus transport on Claude Code channels or cross-session messaging

## Problem

- **Type**: spike
- The bus (`dev/docs/cross-account-bus-spec.md`) moves notes between profiles on one machine. Claude Code channels push events into a running session; cross-session messaging is listed among parallelism tools.
- Question: do either cover one machine, two profiles, with delivery to an idle session? Both are previews; A2A is judged too heavy.
- Source report: `dev/docs/2026-12-08-ccxp-best-practice-research.md` (check the cited page again first; several features are research previews).
- Done looks like: a short written result (keep, adopt or drop) with a test or demo, and a follow-up implementation task if adopted.

## Closed (2026-12-11)

- Verdict: drop both as a transport replacement; keep `_bus/bus.sh`. Written result: `dev/docs/2026-12-11-bus-transport-spike.md` (docs re-checked 2026-12-11; research and fixture demo only, no live channel, socket or real bus touched).
- Demo/test: `tests/bus_transport_spike.bats` (4 tests, temp dirs, fake profiles) passes.
- Why: neither native option queues for a closed receiver; messaging breaks no-auto-reply and unattended delivery; cross-profile reach is undocumented (unverified).
- Not verified: cross-profile `/list-agents` and `crossSessionInbound` behavior need a live two-profile test by the owner (optional, noted in the doc). No follow-up task filed (not adopted).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class spike (the test is a demo)
- Verification (`ccxp-skills:verification-before-completion`): yes, test run before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: pending the PR review
