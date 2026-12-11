---
status: Done
estimation: 1
source: Owner chat 2026-11-12
related: T20261103-139722
depends_on: [T20261211-414345, T20261211-106390, T20261211-419206, T20261211-412627]
description: Configurable customer-provided rule book for the ccxp-agent plugin - config key, pending-export hook, generic renderer, dispatcher rule
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261112-143063: Configurable customer-provided rule book (config key, pending-export hook, generic renderer)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature (umbrella)
- Owner ask: point the plugin at a customer-provided rule book, so the ccxp-agent persona and hooks follow it; generic users stay unaffected.
- Today the decisions log (`ccxp-decisions.json`, see `agent-pairing/decisions.md`) is exported to a rule book by hand: the dispatcher is hand-dispatched after every rule change, one export per burst. Nothing reminds it.
- The renderer is company-specific and lives outside this plugin: [Synx-Data-Labs/synxdb-team](https://github.com/Synx-Data-Labs/synxdb-team) `scripts/render-rulebook.sh`, with `tests/render_rulebook.bats` and fixture `tests/fixtures/rulebook-decisions.json` (PR #791 there). Other teams cannot reuse it.

### Scope (three slices)

- **1. Config key**
  - A plugin config key holds the rule book path: repo-relative or absolute file, read by the ccxp-agent persona and the hooks.
  - Default none; with it unset nothing changes for generic users.
- **2. Pending-export hook**
  - When the decisions log changes (decision add, supersede, retire), the hook records "rulebook export pending".
  - It surfaces that on the next session start / reply, so the dispatcher dispatches the export (replaces today's hand dispatch; one export per burst).
  - The marker clears when an export completes; no-op when the config key is unset.
- **3. Generic renderer + persona rule**
  - Ship a generic renderer in the plugin: `ccxp-decisions.json` to a markdown rule book grouped by tier codes.
  - Add a ccxp-agent persona rule (dispatcher): run the export job after rule changes.
  - The company repo keeps only its own tiers/titles config; port its bats test and fixture as the plugin's tests.

### Done looks like

- Config key documented; unset means zero behavior change (tested).
- Changing the decisions log yields a pending marker that shows up at next session start / reply and clears after export.
- Renderer output is deterministic and covered by bats tests with a synthetic fixture (no company or customer data).

### Notes

- Split 2026-12-11 (autopilot): slice 1 = T20261211-414345, slice 3a = T20261211-106390, slice 2 = T20261211-419206, slice 3b = T20261211-412627. This umbrella closes when all four are done.
- Release is cut later at the owner's decision (6.4.0 candidate, MINOR: new backward-compatible capability); this task does not publish anything.

## Closed (2026-12-11)

- Umbrella closed: all four sub-tasks are in `dev/JOURNAL/`.
  - Split into slices: PR #142 (task files).
  - Slice 1, config key and reader (T20261211-414345): PR #144.
  - Slice 3a, generic renderer (T20261211-106390): PR #149.
  - Slice 2, pending-export marker and hook (T20261211-419206): PR #153.
  - Slice 3b, persona dispatch rule and docs (T20261211-412627): PR #156.
- Done criteria: config key documented, unset means no change (`tests/rulebook_path.bats`); log change gives a marker surfaced at start or reply and cleared by export (`tests/rulebook_pending.bats`); deterministic renderer with a synthetic fixture (`tests/render_rulebook.bats`).
- Docs: `agent-pairing/rulebook.md`.
- Not done here: the release is cut later at the owner's decision (MINOR candidate); nothing was published.
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — umbrella close, no code
- Verification (`ccxp-skills:verification-before-completion`): yes — sub-task journal entries and merged PRs checked
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): no — docs-only close
