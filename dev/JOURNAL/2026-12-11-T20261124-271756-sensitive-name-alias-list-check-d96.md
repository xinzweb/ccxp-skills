---
status: Done
estimation: 1
source: owner request 2026-11-24 (job 1524), epic E4
related: [T20261121-412600]
description: Customer, partner-name and PII check in /secrets-check or sensitivity-audit driven by an alias list; no real names in the repo
type: feature
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261124-271756: Customer and partner name check driven by an alias list (d96)

## Problem

- **Type**: feature
- Implements decision d96 (2026-11-12): no customer or partner names, compensation, candidate PII, tax ids, addresses or contract terms in any repo, ledger, context or Slack file (use aliases).
- Today `gcpr-prep.sh sensitivity-check` reads a private deny-list from an env path, and `/secrets-check` covers secrets only; there is no shared alias list and no check on ledger, context or Slack text.
- Wanted: one check (in `/secrets-check` or `synx-skills:sensitivity-audit`, decide in design) that reads the owner's private alias map from a path outside the repo and flags real names, emails and the PII classes above in the diff, PR text, context files and Slack drafts; it prints the file and line, never the matched term.
- No real names in the repo or its tests: fixtures use made-up tokens injected through the env at test time.
- Retire when shipped: nothing; d96 stays as the rule the check enforces (owner decides).

## Done criteria

- Check merged with bats tests using synthetic aliases; `/secrets-check` or the audit runs it; docs say where the private list lives.

## Closed (2026-12-11)

- Shipped in the PR that carries this file (claim: PR #233); design in-task, design PR skipped (self-evident extension of the existing d96 deny-list engine).
- Decision: the check lives in `/secrets-check` (which now runs `gcpr/scripts/sensitivity_check.py --pii`) and `gcpr-prep.sh sensitivity-check`; one engine.
- Met:
  - Private alias map outside the repo: `SENSITIVE_NAMES_DENYLIST_FILE`, `SENSITIVE_NAMES_DENYLIST`, else `~/.config/ccxp/sensitive-aliases`; `term => alias` entries print the alias, never the term (`tests/gcpr_sensitivity.bats`, `tests/secrets_check.bats`).
  - PII classes: e-mail (reserved/allow-listed domains skipped) and SSN-shaped numbers via `--pii`.
  - Other text (context, ledger, Slack draft): `--text-file F`, path redacted when it matches.
  - Tests use synthetic tokens only; docs in `secrets-check/SKILL.md` and `gcpr/SKILL.md`.
- Owner action (not done here): create `~/.config/ccxp/sensitive-aliases` with the real names; until then the names half reports `SENSITIVITY=skipped`.
- Not done: automatic scanning of ledger/context/Slack-draft files by a hook (callers pass `--text-file`); tax ids, addresses and compensation have no pattern (list terms only).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside
- Verification (`ccxp-skills:verification-before-completion`): yes, bats run fresh before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no
