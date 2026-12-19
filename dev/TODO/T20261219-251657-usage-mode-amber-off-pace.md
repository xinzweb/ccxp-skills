---
status: In Progress
estimation: 1
source: owner decision d100000190, this conversation, 2026-12-19
type: feature
description: usage mode AMBER whenever the HUD pace marker is not at the end of the bar; early-window guard; traffic-light dots
claimed_by: cc1-9f320372:4449731357c17a3b
claimed_role: interactive
claimed_session: 89c13ab7
scheduled: 2026-12-14
---

# T20261219-251657: Usage mode: AMBER whenever the pace marker is off the end

## Problem

- **Type**: feature
- Owner decision d100000190, in the owner's words: "for the MODE GREEN, I will change it. Only the $ at the end is GREEN mode, that means our usage is below the quoted pace. If $ not at the end, then it's AMBER mode, e.g. we spend faster than the pace, and we will run out of token if we keep doing it. Keep the same condition for RED mode."
- Today (`agent-pairing/model-picking.md:17`, `agent-pairing/scripts/usage-mode.sh:22`): AMBER only when `f >= p - 1.0`, so low fill with a projected runout stays GREEN.
- Owner choices: early-window guard variant ("626 go"): stay GREEN for roughly the first 15 minutes of a window unless RED, and require the marker back at the end for a short while before AMBER returns to GREEN; traffic-light dots in the HUD mode cell and the persona's mode-change notice ("632 go").
- Out of scope: DOP caps and `dop-gate.sh`.

## Design

- Decision d100000190 recorded above; guard variant "626 go" and dots "632 go" recorded above.
- Per window: RED unchanged (`f >= p - 0.5`, same hysteresis); AMBER when `p < 10`; GREEN only when `p = 10`.
- Guard values (env-overridable like `USAGE_MODE_HYST`): `USAGE_MODE_WARMUP_MIN=15`, `USAGE_MODE_GREEN_HOLD_MIN=10`.
- Display dot is a separate flag/field; the plain word stays unchanged for scripts.
- "At the end" is the drawn marker cell: `round(p) = 10`, i.e. `p >= 9.5`, so what the owner sees on the bar decides.
- Way back from AMBER: marker at the end for `USAGE_MODE_HOLD` seconds (state `clear` in `usage-mode.json`); the 0.2 cell margin stays for RED only.
- Design approved in-conversation 2026-12-19 (owner "626 go", "632 go"); no separate design or claim PR.

## Test plan

- `tests/usage_mode.bats`: marker at end GREEN, off the end with low fill AMBER, RED unchanged, early-window guard, hold on the way back, `--display`.
- `hud/pure.test.ts`: the dot is 2 columns wide in the mode cell (not runnable locally: needs the `claude-code/testing` harness).

## Done criteria

- [x] AMBER whenever the marker is off the end, GREEN only at the end: `tests/usage_mode.bats` "new rule".
- [x] RED unchanged: `tests/usage_mode.bats` DAY 40%/h and the RED hysteresis test.
- [x] Early-window guard and hold-back: `tests/usage_mode.bats` "early-window guard", "hysteresis on the way back".
- [x] Docs and persona updated: `agent-pairing/model-picking.md`, `hud/HELP.md`, `agent-pairing/assets/ccxp-agent.md`.
- [x] HUD dot with width counted as 2: `hud/pure.test.ts` "traffic-light dot".
