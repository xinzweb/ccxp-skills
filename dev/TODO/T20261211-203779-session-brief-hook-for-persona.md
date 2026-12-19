---
status: Design
scheduled: 2026-12-14
estimation: 2
type: feature
source: spike T20261207-299714 (dev/docs/2026-12-11-hooks-vs-persona-spike.md)
related: T20261207-299714, E2
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 89c13ab7
---

# T20261211-203779: Wire the session-brief SessionStart hook and shrink two persona sections

## Problem

- The spike adopted a prototype `hooks/session-brief-hook.sh` (repo freshness fetch and alerts-due test at session start, injected as facts).
- Persona sections "Repo freshness" and "Slack alerts check" still carry the mechanics; saving about 700 bytes.

## Plan

- Add a read-only `--peek` to `alerts-due.sh check` first (the prototype consumes the rate-limit window), then add the hook to `hooks/hooks.json` (SessionStart, `startup|resume`, timeout about 20); optional `UserPromptSubmit` twin for the alerts check only if the rate limit makes it cheap.
- Shrink the two persona sections to the rules that must stay (never touch the owner's clone; d115 read-only; one `labrun-rca` job per alert); update `agent-pairing/repo-freshness.md` and `alerts.md`.
- Keep consent/authorization wording unchanged; hook text stays factual.
- Verify autopilot wake behaviour (does a wake fire `UserPromptSubmit`) before dropping any per-wake persona text.
- Tests: `tests/session_brief_hook.bats` plus the persona size/lint tests.

## Done criteria

- Hook wired and tested: `tests/session_brief_hook.bats`.
- Persona shrinks by at least 600 bytes with consent text unchanged (diff of `agent-pairing/assets/ccxp-agent.md`).
- Persona and plugin hooks change only with owner awareness: the persona runs live in the dispatcher session.
