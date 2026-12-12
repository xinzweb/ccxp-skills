---
status: Done
estimation: 1
type: spike
source: follow-up of T20261207-306853 (dev/docs/2026-12-08-ccxp-best-practice-research.md), 2026-12-08
related: T20261207-306853, E2
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261207-299714: Spike: SessionStart and Notification hooks replace persona prose

## Problem

- **Type**: spike
- Persona sections for resume-on-start, repo freshness, alerts and results hold reactive rules a hook can run: `SessionStart` `additionalContext` for briefings and resume, `Notification` (`agent_completed`, `agent_needs_input`) for job events.
- Question: which persona sections can become hook scripts with tests, and by how many bytes does the persona shrink?
- Source report: `dev/docs/2026-12-08-ccxp-best-practice-research.md` (check the cited page again first; several features are research previews).
- Done looks like: a short written result (keep, adopt or drop) with a test or demo, and a follow-up implementation task if adopted.

## Closed (2026-12-11)

- Result: `dev/docs/2026-12-11-hooks-vs-persona-spike.md`. Adopt repo freshness and the alerts due test (about 700 bytes, 2% of the persona); keep routines, idle wake, CI response, follow-ups; drop resume (needs `ListAgents`, revisit after T20261207-406741) and results (`Notification` cannot inject context).
- Demo and test: `hooks/session-brief-hook.sh` prototype (not wired) with `tests/session_brief_hook.bats`, 4 tests green.
- Follow-up filed: T20261211-203779 (wire hook, shrink persona).
- Docs checked: hooks page and agent-view page (agent view is a research preview).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, spike prototype with tests alongside
- Verification (`ccxp-skills:verification-before-completion`): yes, tests run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no
- Receiving code review: pending PR review
