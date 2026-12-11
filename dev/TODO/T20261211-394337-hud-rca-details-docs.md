---
status: Open
estimation: 1
depends_on: [T20261211-346648]
source: split of T20261123-424791 (HUD shows RCA progress per Slack failure alert)
related: T20261123-424791
description: /hud details lists each alert with its RCA state; README and HELP.md document the cell
---

# T20261211-394337: `/hud details` rows and docs for the RCA cell

## Problem

- `/hud details` lists each alert (run id, workflow, state, age); `hud/README.md` gets an "RCA cell" section and `hud/HELP.md` a line.
- Done when: details rows render from `rca.items` (`hud/show.ts`), docs describe the cell, the 7-day window and the red rule; `tests/` doc lints pass.

## Test plan

- [ ] `claude plugin test hud` for the details rows; markdown lint on the docs.
