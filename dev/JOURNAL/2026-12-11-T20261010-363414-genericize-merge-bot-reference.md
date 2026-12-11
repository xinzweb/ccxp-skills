---
status: Done
estimation: 1
source: this conversation, 2026-10-10
related: T20260928-101526
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261010-363414: Replace the `synx-merge-bot` reference with a generic merge-bot explanation

## TLDR

- **Type**: chore
- **Problem**: `address-pr/SKILL.md:276` and 5 other files name the company-specific `synx-merge-bot` App, against the "no company-specific dependency" promise in `.claude/CLAUDE.md`.
- **Solution**: rename it to the generic `merge-bot` everywhere and put the why plus short setup steps into the approval-gate block.

## Problem

- **Type**: chore
- Verified by `grep -rn synx-merge-bot` (2026-12-11): live references are `address-pr/SKILL.md:276`, `address-pr/scripts/approve-dispatch.sh:3,111`, `tests/address_pr_approve_gate.bats:2`, and the same guidelines item 7 in `dev/guidelines.md:21`, `repo-conventions/templates/guidelines.md:21`, `repo-conventions/scripts/mode.sh:178`.
- `address-pr/SKILL.md:276` names a company-specific `synx-merge-bot` App, which contradicts the "no company-specific dependency" promise in `CLAUDE.md`.
- Just dropping the name would leave the approval-gate block unexplained. Readers also need to know why a merge-bot exists at all:
  - Branch protection with `required_approving_review_count: 1` blocks automation, because a PR's author cannot approve their own PR.
  - A separate bot identity can submit a real `APPROVE` review, pinned to the commit that `/address-pr` just reviewed, so automation can merge without a bypass list.
  - The bot stays mechanical. The review judgment lives in `/address-pr`, not in the bot.
- Done looks like:
  - `address-pr/SKILL.md` uses a generic name (for example `merge-bot` or `approval-bot`) for the App and a generic workflow name.
  - The block gives short setup instructions (create a GitHub App, store its credentials, add an approve workflow) and the reasoning above.
  - `grep -rn synx-merge-bot` is clean outside historical records (journal, quality, `dev/TODO`).
- Other mentions to clean up (verify with grep):
  - `dev/quality/skill-review-2026-09-28/README.md:33` and `batch2.md:42,46,137` (review records; reword or leave as dated history).
  - `dev/TODO/T20260928-101526-fix-skill-review-2026-09-28-findings.md:60` (item 6 lists this residue).

## Solution

- Rename `synx-merge-bot` to `merge-bot` in the 6 live files above (`dev/TODO/T20261124-297524-*.md:53` is a migration record, left alone; review records under `dev/quality/` stay as dated history).
- Rewrite the bullet at `address-pr/SKILL.md:276` to carry the why (author cannot approve own PR; bot gives a real `APPROVE` pinned to the reviewed commit; bot stays mechanical) and a 3-step setup (create a GitHub App, store its credentials, add `pr-approve.yml`).
- Alternatives rejected:
  - Just delete the name: leaves the gate unexplained.
  - Rename the workflow file too: `pr-approve.yml` is already generic and is matched by `approve-dispatch.sh` and the bats test.

## Test plan

- [x] `grep -rn synx-merge-bot . --exclude-dir=.git --exclude-dir=JOURNAL --exclude-dir=quality --exclude-dir=TODO` returns nothing (task files under `dev/TODO`, including this one and `queue.md`, keep the name as history).
- [x] `bats tests/address_pr_approve_gate.bats` passes.
- [x] `python3 skill-conventions/scripts/skill_score.py --check dev/quality/skill-scores.json` passes.

## Done criteria

- [x] `address-pr/SKILL.md` uses `merge-bot` and carries the reasoning and setup (`address-pr/SKILL.md:276`).
- [x] No live `synx-merge-bot` reference remains (`tests/address_pr_approve_gate.bats` plus the grep above).
- [x] Skill score ratchet still passes (`skill_score.py --check`).

## Closed (2026-12-11)

- Shipped in the PR that adds this entry (design landed in PR #56); `merge-bot` replaces the old name in the 6 live files, and `address-pr/SKILL.md` now carries the why and 3-step setup.
- Verified: the grep in the Test plan is empty; `bats tests/address_pr_approve_gate.bats` and `skill_score.py --check` pass.
- Follow-ups: none.

## Skills invoked

- TDD: no, docs-class (rename plus prose)
- Verification (`superpowers:verification-before-completion`): grep, bats and score ratchet run before the PR
- Systematic debugging: no, did not get stuck
- Receiving code review: yes, 2 findings on PR #56 fixed
