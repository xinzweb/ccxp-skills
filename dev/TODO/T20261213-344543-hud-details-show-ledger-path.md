---
status: In Progress
estimation: 1
source: owner request, this conversation, 2026-12-13
related: T20261213-256493
description: HUD details show this session's ledger path; ledger.sh footer optional; persona drops the Ledger footer
claimed_by: cc1-9f320372:4429f72e33ced9ef
claimed_role: interactive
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
