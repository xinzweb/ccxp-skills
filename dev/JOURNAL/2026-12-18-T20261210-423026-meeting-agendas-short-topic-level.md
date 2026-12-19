---
status: Done
estimation: 1
source: /distill apply 2026-12-10 (job 1921), decision d107
description: Record the meeting-agenda rule (short, topic-level, audience-focused) and settle where it lives
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261210-423026: Meeting agenda rule (d107), decide where it lives

## Problem

- **Type**: chore
- Owner decision d107: meeting agendas (engineering and leadership) must be short, topic-level and audience-focused, not detailed status reports; no skill for agendas for now.
- The review (job 1919) judged it a better fit for keep-in-log than a skill; this task exists so the owner's call is recorded, not silently dropped.
- Done: either a short line in the relevant doc/skill that drafts agendas, or the task closes with the decision kept in the log (owner approves either).

## Decision

- Searched the repo (`grep -ril agenda`, excluding JOURNAL): no skill or doc here drafts meeting agendas, so there is no natural place for a rule line.
- d107 stays as a kept-in-log decision (the task's second accepted outcome): meeting agendas, engineering and leadership alike, are short, topic-level and audience-focused, never detailed status reports; no agenda skill for now.
- Revisit only if a skill that drafts agendas is ever added: put the rule in that skill's SKILL.md then.

## Closed (2026-12-18)

- Shipped in: claim PR #677 and this close PR; no code or skill change (docs-only, decision recorded in this entry).
- Done criterion (decision kept in the log, owner approves either outcome): met, see Decision above.
- External/unverified: none. Follow-up tasks: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class
- Verification (`ccxp-skills:verification-before-completion`): yes, grep evidence for the decision; /address-pr gates
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, clean bill, no findings
