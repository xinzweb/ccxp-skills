---
status: Done
estimation: 1
source: owner request, job 1917, 2026-12-10
description: /inbox-clean --window all (whole inbox) becomes the default window
---

# T20261210-341537: /inbox-clean --window all becomes the default window

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner: "the --window all can be the default option."
- Today `/inbox-clean` searches `in:inbox newer_than:7d` (`inbox-clean/SKILL.md`); wanted is `--window all` (search `in:inbox` only) as the default; `--window 24h` and `7d` keep working.
- A whole-inbox run can be thousands of threads: page `search_threads` until exhausted, keep one undo note per run, document expected size and time.
- Owner correction 2026-12-10: "use the new default, it should sweep everything." No routine or profile is pinned to `--window 7d`; every caller uses `all`. No built-in routine calls `/inbox-clean` today.
- `/email-triage` has its own 7d default and is unchanged.
- Then cut the next ccxp-skills release (series per d229).

## Closed (2026-12-10)

- Shipped in the PR for branch `t20261210-341537-inbox-clean-window-all`: `inbox-clean.sh query` verb (default `all`), SKILL.md default, paging and size notes, tests.
- Design approved in-conversation (owner request); no separate design PR.
- Whole-inbox paging: documented (`nextPageToken`), one undo note per run, no per-run cap exists or was added.
- No routine pinned to 7d (owner correction); `/email-triage` unchanged (own 7d default).

## Skills invoked

- TDD: yes, bats tests added with the `query` verb
- Verification: yes, bats and doc lint run before the PR
