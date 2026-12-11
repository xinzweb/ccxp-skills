---
status: Done
scheduled: 2026-12-07
estimation: 2
type: feature
source: follow-up of T20261020-260751 (self-isolation shipped for /drive, /address-pr, /autopilot)
related: [T20261020-260751, T20261211-255564]
description: give /land (/gcpr), /stage, /claim and /ipm the same worktree self-isolation as /drive
claimed_by:
claimed_role:
---

# T20261211-270773: Self-isolate /land, /stage, /claim and /ipm write paths

## TLDR

- **Type**: feature (safety hardening, second pass).
- `/drive`, a standalone `/address-pr` and `/autopilot` now isolate themselves via `_worktree/self-isolate.sh`; the persona's carve-out names only those three.
- `/land` (`/gcpr`), `/stage`, `/claim` and `/ipm` still write in whatever clone they start in, so a dispatcher that skips `isolation: "worktree"` for them is unprotected.
- Reuse the helper: `isolated`, `acquire`, `release`, and the `--no-isolate` opt-out; no new mechanism.

## Problem

- Same incident class as T20261020-260751: a write skill run in the shared clone can overwrite a peer's or the user's uncommitted work.
- Evidence: `agent-pairing/assets/ccxp-agent.md` says `/land` "does not yet" isolate itself, so jobs for it still need dispatch-level `isolation: "worktree"`.

## Solution

- Add the same short self-isolation paragraph to `land`, `stage`, `claim` and `ipm` SKILL.md files (each only on its write path), calling the helper.
- Alternative rejected: a shared include loaded by every skill; the skill-score ratchet favours a one-line pointer, and the logic already lives in the script.
- Once each is done, shorten the persona carve-out accordingly.

## Test plan

- [x] Bats: each skill's SKILL.md references `_worktree/self-isolate.sh` on its write path (grep assertion, like `tests/self_isolate.bats`).
- [x] Skill-score ratchet passes (`skill_score.py --check`).

## Done criteria

- [x] `land/SKILL.md`, `stage/SKILL.md`, `claim/SKILL.md`, `ipm/SKILL.md` call `isolated`/`acquire`/`release`, checked by the grep bats above.
- [x] `agent-pairing/assets/ccxp-agent.md` carve-out lists the final set, checked by `tests/agent_pairing.bats`.

## Closed (2026-12-11)

- Shipped in the PR for branch `t20261211-270773-self-isolate`: `land`, `stage`, `claim` and `ipm` SKILL.md call `self-isolate.sh isolated/acquire/release`; `/drive` passes `--no-isolate` to its internal `/stage`, `/claim`, `/land` calls; persona carve-out lists all seven skills.
- Evidence: `tests/self_isolate.bats` (new grep tests), `tests/agent_pairing.bats` (carve-out), `skill_score.py --check` green.
- Note: `/claim` holds the claim as the worktree path (identity is path-based); documented in claim/SKILL.md.
- Quality probe: no measured code files; no regression.

## Skills invoked

- TDD: no, grep-assertion bats added with the docs change
- Verification: yes, bats + skill-score ratchet
- Systematic debugging: no
- Receiving code review: see PR
