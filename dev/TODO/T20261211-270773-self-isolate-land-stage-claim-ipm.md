---
status: In Progress
scheduled: 2026-12-07
estimation: 2
type: feature
source: follow-up of T20261020-260751 (self-isolation shipped for /drive, /address-pr, /autopilot)
related: [T20261020-260751, T20261211-255564]
description: give /land (/gcpr), /stage, /claim and /ipm the same worktree self-isolation as /drive
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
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

- [ ] Bats: each skill's SKILL.md references `_worktree/self-isolate.sh` on its write path (grep assertion, like `tests/self_isolate.bats`).
- [ ] Skill-score ratchet passes (`skill_score.py --check`).

## Done criteria

- [ ] `land/SKILL.md`, `stage/SKILL.md`, `claim/SKILL.md`, `ipm/SKILL.md` call `isolated`/`acquire`/`release`, checked by the grep bats above.
- [ ] `agent-pairing/assets/ccxp-agent.md` carve-out lists the final set, checked by `tests/agent_pairing.bats`.

## Closed

## Skills invoked
