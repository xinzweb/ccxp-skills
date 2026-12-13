---
status: Done
estimation: 1
source: owner /migrate dry run on installed 7.9.0, 2026-12-13 (job #1103, "fix problem 2")
related: T20261212-481207, T20261212-295227
description: Regression of T20261212-481207 (PR #367) - migrate-isolation text rows starting "xinzweb/ccxp-skills ..." stay UNPLACED when no registry record backs the slug; they should place to ccxp-skills
type: bug
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261213-426486: migrate-isolation still leaves "owner/repo ..." text rows unplaced (regression of T20261212-481207)

## TLDR

- Type: bug (regression of T20261212-481207 / PR #367); `_session/migrate-isolation.sh`.
- Rows whose text opens with `owner/name` stay UNPLACED when no registry record names that repo; fix places them to the known anchor `name` (here `ccxp-skills`).
- Also (coordinator add-on, job #1103): hub discovery read `dev/HUB.md` from the working tree, so a lagging shared clone gave no members; it now reads origin/<default> via `hub-source`, read only.
- Design approved in-conversation 2026-12-13 (owner: "fix problem 2", "sure go").


## Problem

- **Type**: bug
- On installed 7.9.0, `migrate.sh dry-run 7.8.0-session-isolation` leaves rows UNPLACED ("no evidence") when the row text starts with an owner/repo slug and the row has no repo field and no context file.
  - Next rows n166-n192 (e.g. "xinzweb/ccxp-skills T20261125-288322 (migrate own blocks: ...") and done rows n175, n180, n181.
  - Rows with a repo field `xinzweb/ccxp-skills` do place (n193-n198), via the name fallback in `mig_norm_repo`.
- Regression of T20261212-481207 (PR #367): that fix (`mig_fill_slugs`) only covers a registry record with no slug whose clone exists and has an origin.
  - Suspected cause (verify by repro): slug evidence in `mig_ev_text` needs a usable registry record, so with no record for the repo the text gets no evidence at all.
- Done looks like: a text starting `owner/name` where `name` is a known anchor places to that anchor (here `ccxp-skills`) with a bats case using a synthetic temp-profile fixture (no real profile), and no other row's placement changes.

## Context

- `mig_classify_repo` (`_session/migrate-isolation.sh`) gets slug evidence only from registry records (`mig_ev_text` over `MIG_REG`); #367's `mig_fill_slugs` fills a missing slug from an existing clone's origin. With no record for the repo (verified: fixture without a ccxp-skills record, row stays UNPLACED "no evidence") nothing matches, while repo-field rows place through `mig_norm_repo`'s name fallback.
- `mig_load_anchors` gated hub discovery on `-f "$path/dev/HUB.md"` (working tree), though `hub-source` already reads `origin/<default>:dev/HUB.md` (assumed from `todo-hub.sh`, verified by test 3).

## Solution

- Add `mig_text_anchor`: a text opening with `owner/name` (name matches a known anchor, case-insensitive, owner not a path word) gives that anchor, medium confidence, only when no other evidence names a repo; `mig_route` then keeps it.
  - Rejected: placing any leading `owner/name` by its name part (would place "xinzweb/unknown-repo" rows and any path-like text).
  - Rejected: more registry heuristics (the owner's registry lacks the record, so nothing to match).
- Drop the working-tree gate in `mig_load_anchors`; `hub-source` reads origin first, working tree only without an origin ref; no HUB.md means no members.

## Test plan

- `tests/session_migrate_isolation.bats`: three new cases (leading slug with no registry record, `CCXP_MIGRATE_ANCHORS` override, HUB.md on origin/main only); run `bats tests/session_migrate_isolation.bats tests/migrate.bats`.

## Done criteria

- A row `xinzweb/ccxp-skills T<id> (...)` with no repo field places to `ccxp-skills`: `tests/session_migrate_isolation.bats` test "a row opening with an owner/repo slug places to a known anchor".
- Unknown owner/name, mid-text slug and `src/ccxp-skills-tool` rows stay UNPLACED, earlier rows unchanged: same test.
- Members route to the hub when HUB.md exists only on origin/main, clone untouched: test "hub members come from the clone's origin/main dev/HUB.md".

## Root cause

- Introduced in `_session/migrate-isolation.sh` by T20261212-295227/T20261212-344514; #367 fixed one narrower case (oversight, not deliberate). The hub `-f` gate predates `hub-source`'s origin read.

## Repo file references

| File | Change |
|---|---|
| `_session/migrate-isolation.sh` | `mig_text_anchor`, classifier branch, hub gate removed |
| `tests/session_migrate_isolation.bats` | 3 new cases |

## Closed (2026-12-13)

- Shipped in the PR carrying this file (branch `t20261213-426486-fix`); evidence: `bats tests/session_migrate_isolation.bats tests/migrate.bats` all green, 3 new cases red before the fix.
- Met: leading `owner/name` rows place to a known anchor; hub discovery reads origin/<default> `dev/HUB.md`, clone untouched.
- Unverified: the owner's real profile rerun (owner steps after the 7.9.1 release: /plugin update, /reload-plugins, /migrate).
- Follow-ups filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, code-class (tests written red first)
- Verification (`ccxp-skills:verification-before-completion`): yes, /address-pr gate
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR comments
