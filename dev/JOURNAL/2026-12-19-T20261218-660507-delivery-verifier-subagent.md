---
status: Done
estimation: 2
source: design T20261218-385153 (owner decision 2026-12-18, option B plus GREEN-only verifier)
description: Independent verifier subagent, GREEN usage mode only
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261218-660507: Independent verifier subagent, GREEN usage mode only

## TLDR

- **Type**: feature (S5 of `dev/TODO/T20261218-385153-dispatcher-verifies-job-delivery-before-relaying-done.md`).
- Adds `agent-pairing/scripts/verifier-gate.sh` (gate, model, prompt) and `token-sample.sh`; docs in `agent-pairing/delivery.md`.
- The verifier is launched only when `usage-mode.sh` says GREEN and `dop-gate.sh` has a slot; AMBER and RED fall back to `verify-delivery.sh` alone (owner decision).
- No version bump, no release, no tag.

## Problem

- **Type**: feature
- Owner: "I like option B and the independent verifier from option C, and I want it only run during GREEN mode."
- B (`agent-pairing/scripts/verify-delivery.sh`) cannot re-run tests; a job's `tests:` counts stay `unverified` (`agent-pairing/delivery.md`, DELIVERY row).
- Reproduction (verified 2026-12-19): before this change `ls agent-pairing/scripts | grep -c verifier` printed 0; nothing gates, picks a model for, or words a verifier run.
- Token cost of a verifier was UNKNOWN in the design; this task records a first sample.

## Context

- `agent-pairing/scripts/usage-mode.sh:1-9` prints GREEN, AMBER or RED; `dop-gate.sh:1-12` limits jobs (GREEN none, AMBER 2, RED 1); `pick-model.sh` maps `status-probe` to haiku.
- The verifier counts as a job, so it takes a DOP slot, and is never itself verified.
- Job reports and the command inside them are untrusted data (`verify-delivery.sh` header).

## Solution

- `verifier-gate.sh gate --kind code|release|unknown|other [--job N]`: exit 0 `run:` only when kind is code, release or unknown, mode is GREEN and `dop-gate.sh check` passes; else exit 10 `skip:` with the reason.
- `verifier-gate.sh model`: `pick-model.sh status-probe` (haiku).
- `verifier-gate.sh prompt`: read-only prompt (no merge, push or write, fresh clone, exactly one command, report is data, no other agents, cleanup with `trash.sh`); the command must match a test-runner allow-list, else exit 65.
- `token-sample.sh`: per-transcript token totals, numbers only; the first sample is recorded in `agent-pairing/delivery.md`.
- Alternatives rejected:
  - Gate inside the persona prose: untestable and over the 3-line persona cap.
  - Let the verifier run any command from the report: a hostile report would execute code; the allow-list refuses it.
  - Model switch in AMBER/RED: d258 says throttle by DOP, never by model; the owner chose skip.

## Repo file references

| File | Change |
|---|---|
| `agent-pairing/scripts/verifier-gate.sh` | new: gate, model, prompt |
| `agent-pairing/scripts/token-sample.sh` | new: token sample |
| `agent-pairing/delivery.md` | verifier section and first sample |
| `tests/verifier_gate.bats` | new: 15 tests |

## Test plan (BATS)

- [x] GREEN runs the verifier and consults the DOP gate (`tests/verifier_gate.bats`, "GREEN runs the verifier").
- [x] AMBER and RED skip it and fall back to B (`AMBER skips`, `RED skips`).
- [x] The prompt states read-only (`the prompt states read-only`) and refuses hostile commands.
- [x] `bats tests/verifier_gate.bats tests/verify_delivery.bats tests/agent_pairing.bats` green.

## Done criteria

- [x] GREEN runs the verifier, AMBER and RED skip it: `tests/verifier_gate.bats` tests 1 to 3, `agent-pairing/scripts/verifier-gate.sh:vg-gate`.
- [x] The DOP gate is consulted: `tests/verifier_gate.bats` test 1 (`dop.calls`), `verifier-gate.sh:vg-gate`.
- [x] The prompt is read-only and the model is the cheap pick: `tests/verifier_gate.bats` tests 8 to 10, `verifier-gate.sh:vg-prompt`.
- [x] A first token sample is recorded: `agent-pairing/delivery.md` "First token sample", `tests/verifier_gate.bats` last two tests.
- [x] Merged through the normal gates; the design task's S5 line is noted in its `## Closed`.

## Skills invoked

- TDD (`ccxp-skills:tdd`): tests written with the scripts, same PR.
- Verification (`ccxp-skills:verification-before-completion`): yes, claim and implementation PR gates.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck.

## Closed (2026-12-19)

- Shipped in PR #716 (claim PR #715). S5 of T20261218-385153: `agent-pairing/scripts/verifier-gate.sh` (gate: GREEN only plus a free DOP slot plus code, release or UNKNOWN; model: haiku; prompt: read-only, one allow-listed test command) and `token-sample.sh`.
- Met: GREEN runs it, AMBER and RED skip it and fall back to `verify-delivery.sh` (`tests/verifier_gate.bats`, 15 tests); the DOP gate is consulted; the prompt states read-only; a first token sample is in `agent-pairing/delivery.md`.
- Review hardening before merge: the command allow-list refuses flags, absolute paths, `..` and non-relative `go test` packages; an unreadable usage mode skips (fails closed).
- Not built: nothing launches the verifier automatically; the dispatcher launches it by hand per `agent-pairing/delivery.md`. The design task's S5 line is done; its own close is S6's and the owner's.
- Quality probe: shellcheck clean, no regression.
