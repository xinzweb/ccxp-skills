---
status: Open
estimation: 1
source: Owner, 2026-12-30
type: feature
related: [T20260928-101526]
description: Add /check skills (full self-check of the plugin, findings filed as tasks) and once_per quarter for routines
---

# T20261230-617903: Quarterly self-check: `/check skills` and `once_per: quarter`

## Problem

- **Type**: feature
- Owner, 2026-12-30: 「655 查 而且 每季度 自动检查一次，问题直接排任务。」 Check everything once more the way it was done in September, this time with the dispatcher rules (ccxp-agent) too; afterwards once a quarter by itself; what is found goes straight into tasks.
- The September review (`dev/quality/skill-review-2026-09-28/`) was done by hand once; no verb repeats it. `/retro` Phase 4c looks at one skill a week.
- `agent-pairing/scripts/routine-config.py` refuses `once_per: quarter` ("once_per must be day or week"), so no routine can run it each quarter.

Done looks like:

- `/check skills` runs the whole review and files the findings as tasks; it mends nothing by itself.
- A routine with `once_per: quarter` is due once in a quarter, with a missed run caught up in the same quarter.
- This task builds both. The first full run is a separate job.
