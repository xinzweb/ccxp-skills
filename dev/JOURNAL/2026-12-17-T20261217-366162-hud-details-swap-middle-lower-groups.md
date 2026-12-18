---
status: Done
estimation: 2
type: feature
source: owner chat 2026-12-17 (swap the middle and lower sections, colours stay by position)
description: /hud details: swap the middle and lower groups; colours stay amber, green, amber by position
related: T20261217-416803
---

# T20261217-366162: /hud details: swap the middle and lower groups, colours stay by position

## Problem

- Owner: "for ccxp, I'd like to just switch the middle section and lower section, and still keep the new middle section green, and lower section amber."
- Today the details groups are, top to bottom: top (CI, RCA, SUPPORT) amber; session group (SESSION, WORK, RELEASE, LEDGER) green; repo group (CLONE, HUB, QUEUE, AUTOPILOT) amber.
- Reading: swap the order of the middle and lower groups and keep the colours by position.

## Design

- New order: top amber, repo group green, session group amber (the colour belongs to the position, not to the group).
- NO_COLOR behaviour unchanged. Update `hud/HELP.md` (colors, details), the legend if it names the order, `hud/pure.test.ts`, `hud/hooks.test.tsx`.

## Done criteria

- `claude plugin test .` and `bats tests/hud_*.bats` pass.

## Closed (2026-12-17)

- Shipped: order top, repo (CLONE, HUB, QUEUE, AUTOPILOT), session (SESSION, WORK, RELEASE, LEDGER); `DETAIL_COLOR` = top amber, repo green, session amber (colour by position). HELP, README, `hud/render.tsx` comment and the HUD tests follow; NO_COLOR unchanged. `claude plugin test .` 378 pass.
- Reading used: the order is swapped (repo group now in the middle) and the colours stay by position (middle green, lower amber). Before this change the order was already top, session (green), repo (amber), so the alternative reading (each group keeping its own colour) would have changed nothing.
