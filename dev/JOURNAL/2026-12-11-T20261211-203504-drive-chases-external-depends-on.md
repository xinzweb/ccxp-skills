---
status: Done
estimation: 2
depends_on: [T20261211-351336]
source: split of T20261211-168622 (merge needs into depends_on)
related: T20261211-168622
description: Behavior step: drive Phase 6 and autopilot docs chase external conditions; third-party messages and owner actions become owner questions
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-203504: /drive pushes every dependency forward, including external conditions

## Problem

- Part of T20261211-168622. Owner decision d101: "keep depends_on, no need to distinguish task or external conditions. The idea behinds would be, no matter another task or external condition, the ccxp-agent need to chase down and try to push forward during /drive." Do not reintroduce a category split in the schema.
- Scope: `drive/SKILL.md` Phase 6 and the auto-pick gate line, `autopilot/SKILL.md`. For an external entry /drive checks the condition, drafts the message or step, and pushes what it may; where a push needs a message to a third party, a customer-visible post or the owner's own action it ends in an owner question (`NEEDS-ATTENTION` with a clear ask), never a silent skip and never an unapproved send. Guardrails stay: no Synx-Data-Labs access from the home session (d98), no HashData or upstream contact.
- Done when: the SKILL text states the chase procedure and the guardrail; a lint or bats check on the SKILL text where one exists passes.
- Constraint: the todo, autopilot and HUD scripts run live; keep existing commands working and keep reading old `needs:` lines until the migrate pass has run. Tests use temp dirs only.

## Closed (2026-12-11)

- Shipped in PR #240 (number confirmed at merge): `drive/SKILL.md` Phase 6 step 1a (check, push in-repo work, draft, ask; never send or act for the owner; no Synx-Data-Labs, HashData or upstream contact), `autopilot/SKILL.md` pointer, bats check in `tests/drive.bats`.
- Done criteria: SKILL text states the chase procedure and guardrail (`drive/SKILL.md` Phase 6 step 1a); bats check passes (`tests/drive.bats` last test); no schema category split added.
- ccxp-agent persona unchanged: /drive runs in a job, so it needs no line.
- Follow-ups: sub-task 4 of T20261211-168622 (migration pass) stays open.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class SKILL text plus one grep test
- Verification (`ccxp-skills:verification-before-completion`): yes, related bats and lint-docs run
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: no, see PR
