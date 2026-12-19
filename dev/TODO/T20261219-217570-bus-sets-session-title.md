---
status: In Progress
estimation: 2
source: owner request 2026-12-19 ("707 go")
description: the bus SessionStart hook sets the session title to its bus address
claimed_by: cc1-9f320372:9b6f8ce73251f930
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261219-217570: Bus sets the session title to its bus address

## Problem

- **Type**: feature
- Owner: "in the ccxp bus when we initialize it, can we also rename the session name to be consistent with the bus name?"
- The bus address is `<profile>/<anchor>` (e.g. `home/ccxp-skills`), not the repo slug.

## Design

- Hook: a SessionStart hook may return `{"hookSpecificOutput":{"hookEventName":"SessionStart","sessionTitle":"<title>"}}`, same effect as `/rename` (https://code.claude.com/docs/en/hooks).
  - Applies when `source` is startup, resume or fork.
  - Hook input carries `session_title` when a custom title is set: then emit nothing.
  - A plugin hook's `sessionTitle` is ignored if the plugin finished installing after SessionStart hooks ran: document it.
- Change in `_bus/bus.sh deliver --register`:
  - Emit the title after a successful registration only; one merged JSON object with any `additionalContext` / `systemMessage`.
  - Skip: custom `session_title`, other sources, not registered, `CCXP_BUS_TITLE=0`.
  - `hooks/hooks.json` matcher gains `fork`.
- `ccx` launcher: pass `-n <profile>/<anchor>` (CLI `--name`) without overriding an explicit `-n`/`--name`, if it lives in this repo; otherwise report only (it does not live here).
- Tests: `tests/bus_title.bats`; docs: `bus/SKILL.md`, `_bus/README.md`.
