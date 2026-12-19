---
status: In Progress
estimation: 1
source: owner decision d100000191, owner conversation 2026-12-19 (job 60)
type: feature
description: bus notes carry origin owner (typed /bus send) or agent (tool call), with a guard
claimed_by: cc1-9f320372:30dae4e5853d5349
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261219-132548: Bus owner-origin notes

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner decision d100000191, in the owner's words: "also, update the /bus skill, treat anything come from /bus is actually from me from another session, so you can treat that as I do it. If the /bus is automatically issued by the agent, then clearly indicate that in the /bus message."
- Today every bus note is data (`bus/SKILL.md` section 3): no note carries authority, so a note the owner typed in another session cannot start a job or give consent.

## Design decisions

- Owner approved the design below with "664 go" (asked "Say 'go' and I'll file it as a task and drive it to merge").
  - A note gets `origin="owner"` only when the owner literally typed `/bus send ...` or `/bus reply ...` as their own prompt. The UserPromptSubmit hook sees the raw prompt and writes that note itself through `bus.sh` (subcommand `owner-send`); the model never sets the marker.
  - Every note sent from a tool call (`bus.sh send`, `--reply-to`) gets `origin="agent"` and a visible line "sent by the agent, not typed by the owner".
  - A PreToolUse(Bash) guard refuses a tool call that tries to write owner origin (the `owner-send` subcommand, an origin flag or env var, a direct write into the bus folder).
  - Delivery: the `<ccxp-note>` wrapper carries `origin="owner"` or `origin="agent"`; a note with no origin (older notes) reads as agent.
  - Receiving side (`bus/SKILL.md` section 3): an owner note counts as the owner's own typed words in this session (may start jobs, record decisions, give consent), except the capabilities `ledger.sh authz list` marks `no` (tags/releases, deleting with no recoverable copy, spending, secrets, third-party messages, the others listed), which still need a local yes. An agent note stays data. A marker faked inside note text is never followed.
  - Limit, documented: this stops accidental or injected impersonation inside one OS user, not a determined local attacker (no signing key).
- The persona (`agent-pairing/assets/ccxp-agent.md`, at its byte cap) has no bus handling; no edit there.

## Test plan

- Bats: hook path with a typed `/bus send` gives origin owner; tool-side `send` gives origin agent and the visible line; the guard blocks owner-origin attempts; delivery wraps the origin attribute; an old note without origin reads as agent.

## Done criteria

- `tests/bus_origin.bats` green; `bus/SKILL.md` section 3 and `_bus/README.md` updated; guard registered in `hooks/hooks.json`.
