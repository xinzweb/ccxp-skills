---
status: Open
scheduled: 2026-12-21
estimation: 1
type: research
depends_on: [owner-decision]
source: follow-up of T20261212-318412 (the two doc gaps could not be checked without a live session)
related: T20261212-318412, T20261207-304946
---

# T20261215-241086: Verify native ask rules under bypassPermissions and in an unattended -p run

## TLDR

- **Type**: research
- **Problem**: `ledger.sh authz rules` prints `ask` rules, but two behaviors are unverified: whether `ask` still prompts under `bypassPermissions`, and what `ask` does in an unattended `-p` run.
- **Solution**: the owner runs both checks in a throwaway live session with a temp settings file, then records the answers in `hud/README.md` and `agent-pairing/consent.md`.

## Problem

- Not verified: `ask` under `bypassPermissions` (the permissions page says that mode skips prompts) and `ask` in `-p` (assumed denied when nothing can answer; an autopilot job could stall).
- Needs a live `claude` session; the autopilot run that shipped the generator was barred from starting one.

## Plan

- Owner: start a throwaway session with a temp `--settings` file holding one `ask` rule from `ledger.sh authz rules`, once under `bypassPermissions` and once as `claude -p`; note prompt, denial or hang.
- Then replace the two "Not verified" notes in `hud/README.md` (Authorization) and `agent-pairing/consent.md` ("Native rules fragment") with the observed results.

## Test plan

- [ ] Both observations recorded with the Claude Code version.
- [ ] `bats tests/authz_rules.bats` stays green (its docs test expects the notes to remain until replaced; update it with the wording).

## Done criteria

- [ ] Both docs state the observed behavior of `ask` under bypass and in `-p` (`hud/README.md`, `agent-pairing/consent.md`).
- [ ] If `ask` hangs or is skipped, a follow-up task covers the autopilot impact.
