---
status: Design
scheduled: 2026-11-23
estimation: 1
source: owner decision 2026-11-09 (T20261107-228304 scope cut)
related: T20261107-228304
description: The old daily-ccxp usage-cost warning, as a separate follow-up to the persona-driven rituals
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261109-179471: Usage-cost warning for the persona-driven daily rituals

## TLDR

- **Type**: chore (decision; docs only, no code)
- **Problem**: the old launchd wrapper warned when rolling-7-day Claude spend crossed a USD threshold; the persona-driven rituals (T20261107-228304) have no such warning, and the task asks whether a plugin-owned equivalent is still wanted.
- **Solution**: drop it. The wrapper's warning was a log-parsing proxy for a number the plugin can now read directly (the HUD `rate` windows and `rate-limits.json`), the cost it summed no longer exists for the persona-driven rituals, and the wrapper itself is being retired. Record the decision and fix the one doc line that still says "separate follow-up task".

## Problem

- The persona-driven rituals (`agent-pairing/rituals.md:62`) say the old usage-cost warning is "not built here (separate follow-up task)"; this task decides whether to build a plugin-owned equivalent.
- What the old function did (verified, read-only look at the hub wrapper `dev/daily-ccxp.sh`, lines 94-99 and 882-900 in the local clone):
  - `usage-7d-usd` summed `cost=$X` from `DONE` markers in `.claude-ccxp-logs/ccxp-*.log` files younger than 7 days.
  - `usage-warn` posted one Slack line per day when the sum reached `CCXP_USAGE_WARN_USD` (default 700); 0 disabled it.
  - Its own comment calls it a proxy: "We can't read the subscription cap programmatically".

## Context

- The proxy's premise is gone (verified in this repo):
  - The HUD `rate` lines show the engine's real `five_hour` and `seven_day` `used_percentage` with reset times, and turn amber or red from the projected burn (`hud/README.md:280-331`, `usageTone` and `RATE_AMBER_PROJECTED_PCT = 80` in `hud/model.ts:551`).
  - Every refresh also writes `rate-limits.json` (`hud/scripts/hud-rate-cache.sh`, `hud/README.md:332-349`); the autopilot already reads it to size its parallelism (`autopilot/parallel.md:29`).
- The input no longer exists: the persona-driven rituals run as background jobs inside the owner's session, not as a wrapper writing `DONE ... cost=$X` log lines, so a plugin-side USD sum has nothing to read. The API-equivalent cost cell was retired by the owner on 2026-11-24 (`hud/README.md:26`).
- The wrapper is being retired (T20261107-431002, T20261107-406028), so the old function goes away with it.

## Solution

- Decision: **drop**; no plugin-owned usage-cost warning is built. No code, no new threshold, no Slack post.
- Why this is enough: the real signal is on screen and in a file, in percent of the actual limit instead of a USD guess, and it is account-wide (interactive and ritual jobs draw the same pool, which the old comment worried about).
- Doc change in the implementation PR: `agent-pairing/rituals.md:62` states the decision and points at the HUD `rate` lines.
- Alternatives considered and rejected:
  - Sum cost per ritual job from the ledger: the ledger records no cost, and a per-job USD figure says little about the shared weekly pool.
  - A daily Slack warning from the persona when `seven_day` crosses a percent threshold: needs a threshold the owner has not chosen, posts outward, and the HUD already colours the same condition. Can be filed as a new task if the owner wants a push alert instead of a glance.
  - Port `usage-warn` unchanged: it parses a log format the persona-driven flow does not produce.

## Test plan

- [ ] Docs only: Markdown Lint and the repo's doc checks pass on the changed files.
- [ ] `grep -n "usage-cost" agent-pairing/rituals.md` shows the line states the decision, not "separate follow-up task".

## Done criteria

- [ ] Keep or drop decided and recorded: this section plus `agent-pairing/rituals.md:62` (checked by the grep above).
- [ ] No plugin code or threshold added (diff touches only `dev/` and `agent-pairing/rituals.md`).
- [ ] External, unverified here: the hub wrapper's own removal stays with T20261107-431002 and T20261107-406028.

## Skills invoked

- To be filled at close.
