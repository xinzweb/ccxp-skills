---
status: Done
estimation: 2
depends_on: [T20261211-414345]
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: Pending-export marker: decisions-log change sets it, session hooks surface it (slice 2 of T20261112-143063)
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-419206: Pending-export marker: decisions-log change sets it, session hooks surface it (slice 2 of T20261112-143063)

## Problem

- Slice 2 of umbrella T20261112-143063: when the decisions log changes (add, supersede, retire), record "rulebook export pending".
  - Surface it on the next session start and reply through the existing hooks so the dispatcher dispatches the export (one export per burst).
  - The marker clears when an export completes; no-op when the config key (T20261211-414345) is unset.
- Scope
  - Marker is a file beside the decisions log; written by `ledger.sh decision` writes, read by a hook script.
  - Bats tests with temp files only.
- Done looks like
  - Changing the log yields a marker shown at next start or reply and cleared after export; unset key means no marker and no output.

## TLDR

- **Type**: feature
- **Problem**: a decisions-log change leaves the customer rule book stale, and nothing tells the agent to re-export it.
- **Solution**: `ledger.sh decision add|supersede|retire` writes a marker file beside the log; a session hook surfaces it once per change; `rulebook-pending.sh export` renders and clears it. Key unset: no marker, no output.

## Context

- Builds on the merged slices: `agent-pairing/scripts/rulebook-path.sh` (config key, PR #144) and `agent-pairing/scripts/render-rulebook.sh` (renderer, PR #149); *verified* by reading both.
- Existing hooks to match: `hooks/terms-hook.sh` (UserPromptSubmit, silent on failure) and `hooks/hooks.json`.
- Decision writers: `hud/scripts/ledger.sh` `decision add`, `supersede`, `retire` (all go through `decisions-update`).

## Solution

- `agent-pairing/scripts/rulebook-pending.sh` with `mark|status|surface|export|clear`; marker is `<decisions log>.rulebook-pending`, a `.surfaced` stamp makes the reminder fire once per marker change (one export per burst).
- `ledger.sh` calls `mark` after the three writers (best-effort, never fails the write); `mark` is a no-op when `rulebook-path.sh` prints nothing.
- `hooks/rulebook-hook.sh` registered for SessionStart (`startup|resume`) and UserPromptSubmit; emits `additionalContext` telling the agent to dispatch one export job.
- `export` renders to the configured path via `render-rulebook.sh --out` and clears the marker only on success.
- Alternatives rejected:
  - Hook computes staleness by comparing log and rule book mtimes: no marker to clear, but misfires whenever the owner edits either file by hand, and costs a stat on every prompt for every user.
  - Marker inside `ccxp-decisions.json`: the writer drops unknown keys and it widens the schema for generic users.
  - Auto-export inside `ledger.sh`: a slow render inside a locked write; the owner asked for the dispatcher to run it.

## Test plan

- [x] `bats tests/rulebook_pending.bats`: key unset gives no marker and no output; add, supersede, retire set the marker; once-per-change surfacing; export clears; failed export keeps; hook silent on garbage.
- [x] `bats tests/terms_hook.bats tests/bus_hooks.bats tests/rulebook_path.bats tests/render_rulebook.bats tests/ledger.bats` still pass (hooks.json edit).
- [x] CI green on the PR.

## Done criteria

- [x] Changing the log yields a marker shown at next start or reply: `tests/rulebook_pending.bats` tests 2 and 3.
- [x] Cleared after export: `tests/rulebook_pending.bats` test 4 (and test 5 for the failure case).
- [x] Unset key means no marker and no output: `tests/rulebook_pending.bats` test 1.
- [x] Hooks stay fast and silent on failure: `tests/rulebook_pending.bats` test 6, `hooks/rulebook-hook.sh:8`.

## Closed (2026-12-11)

- Shipped in **PR #153** (claim PR #150); CI green, two independent reviews posted (first found 3 real gaps, all fixed; second clean).
- All done criteria met by `tests/rulebook_pending.bats` (8 tests).
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the probe measures the whole touched files, and `hud/scripts/ledger.sh` is already large (193-line max function, 28 pre-existing shellcheck infos); the change adds a 4-line helper and 4 one-line calls there.
- Follow-up tasks filed: none. Slice 3 (persona dispatch rule, T20261211-412627) remains in the umbrella.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written alongside, code-class
- Verification (`ccxp-skills:verification-before-completion`): yes — fresh bats runs, CI, two independent reviews
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes — 3 findings fixed, 0 pushbacks
