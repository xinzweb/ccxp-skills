---
status: Open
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
- Unattended routines that relied on the 7d default get an explicit `--window 7d`; `/email-triage` changes only if it shares the default (it has its own 7d default).
- Then cut the next ccxp-skills release (series per d229).
