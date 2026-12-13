---
status: Done
estimation: 1
source: owner /migrate dry run 2026-12-12 (job #1079)
related: T20261212-346166, T20261212-295227
description: The session-isolation /migrate classifier leaves rows starting with "xinzweb/ccxp-skills" unplaced; they should place to ccxp-skills
type: bug
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-481207: /migrate classifier leaves "xinzweb/ccxp-skills ..." rows unplaced

## Problem

- **Type**: bug
- Ledger rows whose text starts with `xinzweb/ccxp-skills` (an `owner/repo` slug) come out of the `migrate-isolation` dry run as unplaced ("no evidence"), so the owner has to answer each one by hand.
  - Expected: they place to the `ccxp-skills` slot (repo name evidence).
- Suspected cause (unverified until reproduced): `mig_ev_text` matches a repo name only when the char before it is not in `A-Za-z0-9_./-` (`_session/migrate-isolation.sh:103`), so `xinzweb/ccxp-skills` fails the name test because `/` precedes the name.
  - The slug test (`_session/migrate-isolation.sh:102`) runs only when the repo registry record carries a `slug`; a record without one gives no slug evidence.
- Done looks like: a fixture row `xinzweb/ccxp-skills: ...` places to `ccxp-skills` with a bats case, and no other row's placement changes.

## Notes

- Do not drive this as a standalone fix: the anchor design (T20261212-346166, sub-task "migrate rework") rewrites the classifier to sort by anchor and hub membership. Fold this fix and its bats case into that rework; if the rework slips, drive this task alone (est 1).

## Closed (2026-12-12)

- Shipped in the T20261212-481207 fix PR (see git log). `mig_load_registry` now fills a blank registry slug from the repo's git `origin` (`owner/name`), so a row opening `xinzweb/ccxp-skills: ...` places to `ccxp-skills` through the existing slug test. Name test and every other placement rule are unchanged.
- Cause confirmed: the name test excludes a preceding `/`, and the registry record carried no slug.
- Verified: new bats case in `tests/session_migrate_isolation.bats` fails on the old script and passes on the fix; the whole file passes (19 tests).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, red on old script then green
- Verification (`ccxp-skills:verification-before-completion`): yes
- Diagnosing bugs: no
- Receiving code review: see PR
