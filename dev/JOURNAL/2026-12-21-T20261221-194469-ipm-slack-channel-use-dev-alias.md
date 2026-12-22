---
status: Done
estimation: 1
source: owner request "fix ipm channel", 2026-12-21
description: /ipm posts the Weekly Focus to a placeholder channel; route it through /slack send --channel dev
type: bug
claimed_by:
claimed_role:
claimed_session:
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

## Closed (2026-12-21)

- Shipped in the PR titled "fix(ipm): post Weekly Focus via the configured dev channel (T20261221-194469)".
  - `ipm/SKILL.md` step 6 posts through `slack-fallback.sh` (`--channel dev`), journaling a failure; the escalation line names the `dev` channel.
  - `task/verbs/next.md` P0 line and the `ccxp/scripts/reclaim-sweep-pr.sh` comment name the `dev` channel, not a literal one.
  - `slack/verbs/send.md` `dev` row names `/ipm` Weekly Focus as a routine post, so "not for routine use" no longer contradicts it.
- Verified: no skill outside `slack/verbs/send.md` (labelled "e.g.") hard-codes an `acme-` channel; `tests/slack_send.bats` and the reclaim bats pass. The full local bats run was stopped as too slow; CI runs it.
- Not verified here: a real post (the session never posts to Slack); the owner needs `SLACK_WEBHOOK_URL_DEV` set.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class wording plus one comment
- Verification (`/check done`): partial, targeted bats and doc-impact
- Diagnosing bugs (`/diagnose`): no
- Receiving code review: see PR
