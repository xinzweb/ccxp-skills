---
status: Open
estimation: 1
source: field lessons, December 2026
type: bug
description: "render-standup.sh --format journal writes a file that fails markdown lint"
---

# T20270101-410462: The standup journal file fails markdown lint

## Problem

Run on `main` (`a7296c0d`):

- `ccxp/scripts/render-standup.sh data.json judgment.json --format journal`, with one merged PR, three green runs and `{"top5": [..]}` as judgment, then `markdownlint-cli2` with this repo's `.markdownlint-cli2.jsonc` on the output.
- `MD022` and `MD032` at `## Resolved`, `## Nightly health`, `## Open escalations` and `## Housekeeping`: no blank line between heading and list.
- `MD012` (several blank lines in a row) where the epic text is empty.
- So the PR that carries the daily summary goes red until the file is edited by hand.

Field lessons: l60, l158. The other fault those runs met, merged PRs filtered by UTC day (l1, l60), is mended on `main`.

## Wanted

- The journal output passes this repo's lint as written, also with empty sections.

## Test that is red today

- BATS in `tests/ccxp_standup.bats`: every heading in the journal output has a blank line on both sides, and no two blank lines follow each other.
