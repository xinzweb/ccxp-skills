---
status: In Progress
estimation: 5
source: owner request in conversation, 2026-12-11
type: feature
description: /inbox-clean learns owner-defined inbox rules (private profile file), applies them first, proposes new ones
claimed_by: cc1-50ac6891:bea21729d09ce1d2
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-188420: /inbox-clean owner-defined inbox rules

## TLDR

- **Type**: feature
- **Problem**: `/inbox-clean` has no memory of the owner's mail routing ("mail to a recruiting alias goes under label Resumes"); the model re-decides every run.
- **Solution**: a private YAML rules file in the profile, a `rules` verb family in `inbox-clean.sh`, rule hits applied first by `plan`, learning proposals in the report.
- Design approved in-conversation 2026-12-11 (owner wording quoted in Problem).

## Problem

- Owner ask: "for /inbox-clean ... help create inbox rules ... stored" ("index" means inbox); example: mail to a recruiting alias goes under the label "Resumes".
- Evidence: the plan grammar accepts only `ccxp/*` labels (`inbox-clean/scripts/inbox-clean.sh`, `ic-plan` label case), so an owner label such as `Resumes` cannot be expressed today (verified).
- Rules carry vendor, partner and personal addresses, so they must never live in this repo or a shared one.

## Context

- Verified: `ic-plan` validates the model's TSV line by line, writes the undo note before any call, and checks capabilities only under `--routine` (`inbox-clean.sh`).
- Verified: PyYAML is already a test prerequisite (`tests/inbox_clean.bats` setup), so `rules.py` may use it; the shell has no YAML parser.
- Verified: the profile dir helper is `_session/profile-dir.sh`; the undo notes already live there.

## Solution

- Rules file: `--file F`, else `$CCXP_INBOX_RULES_FILE`, else `<profile>/ccxp-inbox-rules.yml`, mode 600, written atomically with a `.bak`.
- Rule: `name`, `match` (`to|from|from_domain|subject_contains|list_id`, AND, case-insensitive, first rule wins), `action` (`label|archive|label+archive`), `label`, `origin` (`owner|proposed`), `added`.
- `inbox-clean/scripts/rules.py` holds all rule logic (`validate|list|add|remove|match|export-gmail|expand|check-labels`); `inbox-clean.sh rules ...` forwards to it.
- `plan` accepts `thread_id<TAB>rule<TAB>name`: the label and archive come from the rules file, never from the plan line, so the model cannot smuggle an owner label; calls are `create_label`, `label_thread`, `unlabel_thread`; capabilities are the existing `gmail.label` and `gmail.archive`.
- System labels (INBOX, TRASH, SPAM, SENT, DRAFT, STARRED, IMPORTANT, CATEGORY_*, any case) are refused in the rules file and in `undo`; a rule has no draft, send, trash or delete action.
- Unattended runs cannot change rules: `add|remove` exit 5 under `CCXP_CRON_MODE=1`.
- Privacy: reports name rules by `name`; `list` prints match keys, not values; tests and the example use example.com.
- Alternatives rejected:
  - Rules in a shared repo: leaks addresses.
  - A bash YAML parser: fragile; Python plus PyYAML is already a prerequisite.
  - Free-form owner labels on plan lines: the model could invent labels; the rules file is the single allow-list.
  - New routine capability for applying rules: the actions already map to `gmail.label` and `gmail.archive`.

## Root cause

- The plan grammar was written for the skill's own `ccxp/*` namespace only (`inbox-clean/scripts/inbox-clean.sh`, `ic-plan` label case; introduced with T20261116-391393), a deliberate safety choice; owner routing was out of scope then, not an oversight.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `inbox-clean/scripts/rules.py` | all | rule load, validate, match, export, add, remove |
| `inbox-clean/scripts/inbox-clean.sh` | `ic-rules`, `ic-plan`, `ic-undo` | forwards `rules`, expands `rule` plan lines, validates owner labels in undo |
| `inbox-clean/SKILL.md` | "Owner rules" | short pointer and the first-run rules |
| `inbox-clean/rules.md` | all | full rule format, verbs, learning, Gmail export (kept out of SKILL.md for its size budget) |
| `inbox-clean/rules.example.yml` | all | example file, example.com only |
| `tests/inbox_clean_rules.bats` | all | tests |

## Test plan

- [x] `tests/inbox_clean_rules.bats`: validate, add/remove, match, export-gmail XML, plan expansion, capability gate, undo, privacy.
- [x] `tests/inbox_clean.bats` still passes (no regression in plan/undo).
- [ ] CI: Markdown Lint, skill-quality, identifier-scan green on the PR.

## Done criteria

- [x] Owner label allowed only via a rule, system labels refused: `tests/inbox_clean_rules.bats` `tests/inbox_clean_rules.bats` ("validate: system labels...", "plan: the model cannot smuggle...").
- [x] `rules validate|list|add|remove|match|export-gmail` exist: `inbox-clean/scripts/rules.py:main`, `tests/inbox_clean_rules.bats`.
- [x] Plan applies rule hits and the undo note records their labels: `tests/inbox_clean_rules.bats` ("plan: rule hits expand...", "undo: the note records rule labels...") and `inbox-clean/scripts/inbox-clean.sh:ic-plan`.
- [x] Routines cannot add rules; applying needs no new capability: `tests/inbox_clean_rules.bats` ("add: writes mode 600..." exit 5, "plan: rule hits need the capabilities...").
- [x] No real address in repo or tests: `tests/inbox_clean_rules.bats` ("privacy: no real address...", the example-file test).
- [x] Docs: `inbox-clean/SKILL.md` "Owner rules", `inbox-clean/rules.md` and `inbox-clean/rules.example.yml` (validated by `tests/inbox_clean_rules.bats`).
- [ ] Release cut and the owner's file seeded (post-merge, outside the repo).
