---
status: In Progress
estimation: 2
depends_on: [T20261211-351336]
source: split of T20261211-168622 (merge needs into depends_on)
related: T20261211-168622
description: Behavior step: drive Phase 6 and autopilot docs chase external conditions; third-party messages and owner actions become owner questions
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-203504: /drive pushes every dependency forward, including external conditions

## Problem

- Part of T20261211-168622. Owner decision d101: "keep depends_on, no need to distinguish task or external conditions. The idea behinds would be, no matter another task or external condition, the ccxp-agent need to chase down and try to push forward during /drive." Do not reintroduce a category split in the schema.
- Scope: `drive/SKILL.md` Phase 6 and the auto-pick gate line, `autopilot/SKILL.md`. For an external entry /drive checks the condition, drafts the message or step, and pushes what it may; where a push needs a message to a third party, a customer-visible post or the owner's own action it ends in an owner question (`NEEDS-ATTENTION` with a clear ask), never a silent skip and never an unapproved send. Guardrails stay: no Synx-Data-Labs access from the home session (d98), no HashData or upstream contact.
- Done when: the SKILL text states the chase procedure and the guardrail; a lint or bats check on the SKILL text where one exists passes.
- Constraint: the todo, autopilot and HUD scripts run live; keep existing commands working and keep reading old `needs:` lines until the migrate pass has run. Tests use temp dirs only.
