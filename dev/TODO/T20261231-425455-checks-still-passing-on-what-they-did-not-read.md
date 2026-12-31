---
status: In Progress
estimation: 1
source: left over from T20261230-204727
type: bug
description: "Checks that still pass on what they did not read"
related: T20261230-204727
claimed_by: cc1-9f320372:20543a4f5777c19f
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261231-425455: Checks that still pass on what they did not read

## Problem

- Found while mending T20261230-204727 and not mended there: each needs a choice, or touches text the owner approves.
- `agent-pairing/scripts/idle-watch.sh:92` asks for `--status failure` only, so a timed out or never started run wakes nobody
  - the same command is in `agent-pairing/ci-failure.md` and `agent-pairing/assets/ccxp-agent.md`; `tests/agent_pairing.bats` expects its wording
- `actions/lint-tasks/action.yml:27`: a `git diff` that fails leaves no changed files, and the schema lint passes over none
  - a consumer with a shallow checkout may depend on this today: check that before refusing
- `address-pr/scripts/pre-merge-check.sh:192`: GitHub gives no `pushedDate`, so the gate says it does not check whether anyone reviewed, and passes
  - owner's choice: key it on another time, require a review of the head, or drop the step
- `ccxp/scripts/standup-data.sh:163`: at most 100 runs and 100 pull requests are listed, and a full page is not said
- `_docs/lint-docs.sh`: a path that does not exist is skipped without a word

## Done

- Each either refuses, says what it did not look at, or is written down as a deliberate pass.
