---
status: Done
estimation: 1
source: owner request, this conversation, 2026-12-13
related: T20261213-256493
description: HUD details show this session's ledger path; ledger.sh footer optional; persona drops the Ledger footer
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261213-344543: HUD details show this session's ledger path

## Problem

- **Type**: feature
- Owner: "in hud details, let's show the ledger location, (since we can have multiple ledgers for the same profile) then we don't need to add this extra line to each agent response."
- Decision d114 (scope repo:ccxp-skills): "HUD details show this session's ledger path; once shipped, ccxp-agent replies drop the trailing 'Ledger: <path>' footer line".
- Each session has its own ledger (`$CLAUDE_CONFIG_DIR/ccxp-sessions/<anchor>/ledger.md`), resolved by `hud/scripts/ledger.sh`; the ccxp-agent persona makes every reply end with `Ledger: <path>`.
- Scope:
  - (a) HUD details view shows the absolute ledger path (no `~`), resolved as `ledger.sh` does, with tests.
  - (b) `ledger.sh reply` / `render`: trailing `Ledger:` footer optional (flag or env), backward compatible, with tests.
  - (c) Persona edit dropping the footer rule: a separate PR, left open for owner approval.
- Out of scope: release, tag, version bump.

## TLDR

- `/hud details` gets a LEDGER row: this session's `ledger.md` as a bare absolute path.
- `ledger.sh reply` / `render` take `--no-footer` (or `CCXP_LEDGER_FOOTER=0`) to drop the trailing `Ledger:` line; default stays on.

## Solution

- `hud-lib.sh` `sl-ledger-json` adds `md` (absolute, from the same file resolution as ledger.sh); `model.ts` parses it (absolute only) and draws the LEDGER row after WORK.
- Footer toggle: `ledger-no-footer` in `ledger.sh`; alternative rejected: flipping the default off, which would break existing callers that paste the tail.

## Done criteria

- LEDGER row, absolute path, none without a ledger: `hud/pure.test.ts` (details LEDGER test), `tests/hud_data.bats` (`ledger.md` cases, slot case).
- Footer optional, backward compatible: `tests/ledger.bats` (`--no-footer`, env, `--footer`).
- Persona edit in a separate PR: #394.

## Closed (2026-12-13)

- Shipped in the HUD/ledger.sh PR for this task; persona PR #394 left open for owner approval (it follows once the flag is in main).
- Not run here: `hud/pure.test.ts` needs the claude-code test runner; its LEDGER case is unverified locally.
- Follow-up: none; no release or version bump (pending separately).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside
- Verification (`ccxp-skills:verification-before-completion`): yes, /address-pr
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no
- Receiving code review (`superpowers:receiving-code-review`): no
