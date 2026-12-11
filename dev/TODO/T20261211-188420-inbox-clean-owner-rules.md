---
status: In Progress
estimation: 1
source: owner request in conversation, 2026-12-11
type: feature
description: /inbox-clean learns owner-defined inbox rules (private profile file), applies them first, proposes new ones
claimed_by: cc1-50ac6891:bea21729d09ce1d2
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-188420: /inbox-clean owner-defined inbox rules

## Problem

- **Type**: feature
- Owner ask: "/inbox-clean ... help create inbox rules, stored"; example: mail to a recruiting alias goes under label "Resumes".
- Rules live in the owner's private profile (`$CLAUDE_CONFIG_DIR/ccxp-inbox-rules.yml`, mode 600; optional override via env or flag), never in a shared repo: they carry vendor, partner and personal addresses.
- Rule format: YAML list of `{name, match{to,from,from_domain,subject_contains,list_id}, action label|archive|label+archive, label, origin owner|proposed, added}`; match keys AND together, case-insensitive.
- Labels: any owner-named label allowed besides `ccxp/*`; system labels (INBOX add, TRASH, SPAM, CATEGORY_*, STARRED, IMPORTANT) still refused; a rule never drafts, sends, trashes or deletes.
- `inbox-clean.sh rules list|validate|add|remove|match|export-gmail`; the plan applies rule hits first, the model classifies the rest; undo notes record rule labels.
- Learning: after a run propose at most 3 rules as `proposed`, saved only on owner yes; routines never add rules; applying needs no new capability.
- Privacy: no addresses in repo, tests (example.com) or Slack; reports name a rule by name.
- Done: BATS tests, SKILL.md and an example doc section (example.com), then a release.
