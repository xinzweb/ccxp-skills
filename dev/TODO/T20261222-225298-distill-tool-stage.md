---
status: In Progress
estimation: 1
source: maintainer request, 2026-12-22
claimed_by: cc1-9f320372:15ef98591459223e
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261222-225298: the distill chain ends in tools built from skills

## Problem

- **Type**: chore (docs)
- The distill chain ends at "script": the agent reads a skill, then composes a shell command (`distill/SKILL.md`, first paragraph).
- The maintainer approved a change of the last step: build tools from the skills and let the agent call them directly.

## Solution

- `distill/SKILL.md`: the chain is decision, persona, skill, tool, with a short section that says what a tool is and when to build one.
- One line each where `retro/SKILL.md`, `memory/verbs/distill.md`, `agent-pairing/decisions.md` and `agent-pairing/concepts.md` name the chain.
- Out of scope: renaming buckets, changing scripts, building any tool. A pilot does that later.

## Test plan

- [ ] `claude plugin validate .`, markdownlint, identifier lint and both skill-score checks
- [ ] `bats` on the distill tests

## Done criteria

- [ ] `distill/SKILL.md` holds the full rule and no tool is claimed to exist
- [ ] The four other places name the same chain

## Decisions

- Full text only in `distill/SKILL.md`; the other files link or name the chain.
