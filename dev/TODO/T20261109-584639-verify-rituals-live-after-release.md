---
status: Design
scheduled: 2026-11-23
estimation: 1
source: T20261107-228304 close (external verification)
related: T20261107-228304, T20261107-406028
description: Verify the persona-driven rituals live once per ritual after the plugin release
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 89c13ab7
---

# T20261109-584639: Verify the persona-driven daily rituals live after the release

## TLDR

- **Type**: chore (verification, docs-only, no code change)
- **Problem**: the persona's ritual check shipped in plugin 9.x but was never confirmed live once per ritual.
- **Solution**: read the local ritual markers and the merged ritual PRs, rerun the due-check, record the result in `## Closed`.

## Problem

- T20261107-228304 shipped `agent-pairing/scripts/ritual-due.sh` and the persona section "Rituals due", but the persona change only reaches installs with a plugin release (no bump was made in that task; the owner decides).
- The hub deprecation task T20261107-406028 must stay blocked until a live persona session has run each ritual once and a repeat check did nothing.
- Done looks like: after the release, one live ccxp-agent session dispatches one standup, one Monday IPM and one Friday retro (or a faked clock on a spare profile), a repeat check dispatches nothing, and the result is recorded in this task's close. Limits to keep in mind: only while a session is open and awake; worst-case lag about 1 hour under autopilot.

## Context

- Plugin installed here is 9.5.0 (`plugin.json` `"version": "9.5.0"`); the persona check is `agent-pairing/scripts/ritual-due.sh` (`agent-pairing/rituals.md`, "What runs when").
- The ritual runs claim a marker (`<ritual>-<key>.claim.<n>`) and the job writes `<ritual>-<key>.done` last, in `~/.claude-home/ccxp-rituals/ccxp-skills-213a9b3adf07a337/`.
- Hub task T20261107-406028 lives in a Synx-Data-Labs repo; the home session never writes there (d98).

## Solution

- Evidence per ritual (all *verified* by reading, 2026-12-18):
  - standup: marker `standup-2026-12-18` claim 16:52, done 17:06; PR #667 merged.
  - retro: marker `retro-2026-12-18` claim 16:52, done 17:06; PR #668 merged.
  - ipm: marker `ipm-2026-12-14` claim 12-17 07:27, done 07:31 (Monday catch-up on Thursday); PR #623 merged.
- Repeat check: `ritual-due.sh --repo . list` and `routine-due.sh --repo . list` print nothing (exit 0) at 2026-12-18 17:56 CST.
- Hub notification: closing this task is the unblock signal; no write into the Synx-Data-Labs repo (d98).
- Alternatives rejected:
  - Faked clock on a spare profile: not needed, real runs exist.
  - Editing the hub task from here: forbidden by d98, the owner relays it.

## Test plan

- Read the three marker pairs and the three merged PRs (commands above).
- Run both `list` commands and confirm empty output.

## Skills invoked

- To be filled at close.

## Done criteria

- [ ] Standup, IPM and retro each dispatched once by the persona; repeat check empty. (marker files and `ritual-due.sh list` output, see Solution)
- [ ] Result recorded; T20261107-406028 told it may proceed. (`## Closed` in the journal file; the hub is not written to)
