---
status: Done
scheduled: 2026-11-23
estimation: 1
source: owner decision 2026-11-09 (T20261107-228304 scope cut)
related: T20261107-228304
description: The old daily-ccxp usage-cost warning, as a separate follow-up to the persona-driven rituals
claimed_by:
claimed_role:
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

- [x] Docs only: Markdown Lint and the repo's doc checks pass on the changed files (PR checks).
- [x] `grep -n "usage-cost" agent-pairing/rituals.md` shows the line states the decision, not "separate follow-up task".

## Done criteria

- [x] Keep or drop decided and recorded: this section plus `agent-pairing/rituals.md:62` (checked by the grep above).
- [x] No plugin code or threshold added (diff touches only `dev/` and `agent-pairing/rituals.md`).
- [ ] External, unverified here: the hub wrapper's own removal stays with T20261107-431002 and T20261107-406028.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class change
- Verification (`ccxp-skills:verification-before-completion`): yes, fresh grep of the changed doc line and PR checks, plus independent fresh review on each PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no findings on #476 and #477, two nits recorded below

## Closed (2026-12-15)

- Shipped in the claim PR #476, design PR #477 and this close PR; CI green on all (Markdown Lint, context-budget, identifier-scan, skill-quality, task-alias-scan); a fresh independent reviewer gave a clean bill on #476 and #477.
- Decision: **drop**. No plugin-owned usage-cost warning is built. Reasons: the old `usage-warn` was a USD proxy summed from wrapper logs that the persona-driven rituals do not produce; the real subscription windows are already in the HUD `rate` lines and `rate-limits.json`; the wrapper is being retired.
- Met: `agent-pairing/rituals.md` now states the decision and points at the HUD `rate` lines (see the grep in the Test plan).
- Qualifications: both the `rate` cell (`fields`) and the autopilot's quota steering (`quota_steer`) are opt-in, so a push alert is not on by default; a percent-threshold alert from the persona is a possible new task if the owner wants one (needs a threshold the owner has not chosen, so not guessed here).
- External, not verified here: the hub wrapper's removal (T20261107-431002, T20261107-406028) stays with the hub; `T20261107-431002` has no task file in this repo.
- Follow-up tasks filed: none.
