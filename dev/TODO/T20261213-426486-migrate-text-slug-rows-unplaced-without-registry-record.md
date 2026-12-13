---
status: Design
estimation: 1
source: owner /migrate dry run on installed 7.9.0, 2026-12-13 (job #1103, "fix problem 2")
related: T20261212-481207, T20261212-295227
description: Regression of T20261212-481207 (PR #367) - migrate-isolation text rows starting "xinzweb/ccxp-skills ..." stay UNPLACED when no registry record backs the slug; they should place to ccxp-skills
type: bug
claimed_by: cc1-9f320372:d7d7ba7789ced43c
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261213-426486: migrate-isolation still leaves "owner/repo ..." text rows unplaced (regression of T20261212-481207)

## Problem

- **Type**: bug
- On installed 7.9.0, `migrate.sh dry-run 7.8.0-session-isolation` leaves rows UNPLACED ("no evidence") when the row text starts with an owner/repo slug and the row has no repo field and no context file.
  - Next rows n166-n192 (e.g. "xinzweb/ccxp-skills T20261125-288322 (migrate own blocks: ...") and done rows n175, n180, n181.
  - Rows with a repo field `xinzweb/ccxp-skills` do place (n193-n198), via the name fallback in `mig_norm_repo`.
- Regression of T20261212-481207 (PR #367): that fix (`mig_fill_slugs`) only covers a registry record with no slug whose clone exists and has an origin.
  - Suspected cause (verify by repro): slug evidence in `mig_ev_text` needs a usable registry record, so with no record for the repo the text gets no evidence at all.
- Done looks like: a text starting `owner/name` where `name` is a known anchor places to that anchor (here `ccxp-skills`) with a bats case using a synthetic temp-profile fixture (no real profile), and no other row's placement changes.
