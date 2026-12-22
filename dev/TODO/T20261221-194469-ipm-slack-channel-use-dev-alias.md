---
status: In Progress
estimation: 1
source: owner request "fix ipm channel", 2026-12-21
description: /ipm posts the Weekly Focus to a placeholder channel; route it through /slack send --channel dev
type: bug
claimed_by: cc1-50ac6891:d78f62698f20dd51
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-21
---

# T20261221-194469: /ipm posts to placeholder channel `#acme-dev-notifications`

## Problem

- **Type**: bug
- Owner: "fix ipm channel".
- `ipm/SKILL.md:232` (step 6) sends the Weekly Focus to the literal `#acme-dev-notifications`, a template placeholder.
  - On 2026-12-21 the post was skipped: no such channel exists.
- Same hard-coded placeholder elsewhere:
  - `ipm/SKILL.md:113` (escalation)
  - `task/verbs/next.md:55` (P0 escalation)
  - `ccxp/scripts/reclaim-sweep-pr.sh:21` (comment)
- Done: these name the configured `dev` channel of `/slack send` (`slack/verbs/send.md`), not a literal channel; no skill hard-codes an `acme-` channel (the `send.md` table and examples are labelled "e.g.").
- No release in this task; it lands for the next one.
