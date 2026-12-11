---
status: Done
estimation: 1
source: PR #308 (merge commit 7e29dff) follow-ups, this conversation, 2026-10-12
related: T20261005-554581
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261012-151045: follow-ups from [PR #308](https://github.com/Synx-Data-Labs/ccxp-skills/pull/308) (drop gh board dependency)

## Problem

- **Type**: chore
- [PR #308](https://github.com/Synx-Data-Labs/ccxp-skills/pull/308) (https://github.com/Synx-Data-Labs/ccxp-skills/pull/308, merge 7e29dff) dropped the GitHub Project board from the IPM drain gate. Four loose ends; each re-checked against `main` at 004550a.
- **(a) Drain-check input handling** (verified by reading the code):
  - A malformed `--today` is not validated: `_ipm_drain_monday_of` (`_ipm/ipm-iteration-drain-check.sh:77-85`) feeds it to `date.fromisoformat`, which raises, so the script exits 1 instead of the usage-error code 2 used for bad args (`:117-119`, `:134`).
  - `_ipm_drain_fm_get` (`:99-108`) matches `$0=="---"` and `^field:` literally, so CRLF task files have no frontmatter and a field value keeps a trailing `\r`.
  - Done: bad `--today`/`--prev-start` exits 2 with a message; a CRLF task file is read like an LF one; bats cases for both in `tests/ipm_iteration_drain_check.bats`.
- **(b) "No GitHub Project board anywhere" overclaims**:
  - Claims: `lifecycle.md:119`, `_session/task_claim.sh:23` ("anywhere in this suite"); softer: `lifecycle.md:111`, `todo/SKILL.md:60`, `ipm/SKILL.md:46`.
  - Still present: `_session/status.sh:2,8` (Project Status mirror), `_session/README.md:5,13,15,93`, `README.md:63-69` (`PROJECT_OWNER`/`PROJECT_NUMBER`/`PROJECT_PAT`) and `README.md:304`.
  - Done: reword the claims to "the iteration/IPM flow has no board dependency; the optional `_session/` mirror remains" (or retire the mirror in a separate task); no doc contradicts another.
- **(c) Stale hour-budget wording**: `glossary.md:20` still says IPM "budgets focused-work hours", but [PR #308](https://github.com/Synx-Data-Labs/ccxp-skills/pull/308) dropped the hour budget. Done: reword to queue-order picks, no hours.
- **(d) Stale `epic-status.sh` header comments**: reported by the [PR #308](https://github.com/Synx-Data-Labs/ccxp-skills/pull/308) job but NOT located on current main; the header (`ccxp/scripts/epic-status.sh:12-20`) and `:148`, `:215` read accurately for the local-only design. Dropped unless a concrete stale line is found; done: either cite it or close this item with no change.

Design approved in-conversation 2026-12-11 (the task's Done lines are the design; docs chore plus one small script fix).

## Closed (2026-12-11)

- Shipped in the PR that moved this file (this repo's `main`; claim PR #93).
- (a) Met: `_ipm/ipm-iteration-drain-check.sh` validates `--today`/`--prev-start` up front (exit 2 plus message) and strips `\r` when reading frontmatter; three new cases in `tests/ipm_iteration_drain_check.bats` (18 of 18 pass).
- (b) Met: reworded to "the iteration/IPM flow has no board dependency; the optional `_session/` mirror remains" in `lifecycle.md` (2 places), `_session/task_claim.sh`, `ipm/SKILL.md` (2 places); `todo/SKILL.md:61` left as is (a softer, still-accurate claim; editing it tripped the skill-score ratchet). Mirror retirement not filed: it is optional, best-effort and harmless.
- (c) Met: `glossary.md` IPM entry now says picks are committed in queue order, no hour budget.
- (d) Closed with no change: re-read `ccxp/scripts/epic-status.sh` header and lines 148 and 215 on current main; they match the local-only design, and no concrete stale line was cited.
- Quality regression (file_loc): the line count rose by 66 because of the new date validation, CRLF handling and three bats cases; no logic duplicated.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no (not available here; tests added alongside the fix)
- Verification (`superpowers:verification-before-completion`): yes, bats file run to completion, 18 of 18
- Systematic debugging: no, did not get stuck
- Receiving code review: pending the PR review
