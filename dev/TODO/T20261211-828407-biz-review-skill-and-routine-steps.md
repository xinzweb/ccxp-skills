---
status: In Progress
estimation: 1
type: feature
source: Owner request "setup business routines", 2026-12-11
description: Add a /biz-review skill so routines can report SOC2, costs and the engineering scorecard
claimed_by: cc1-50ac6891:561c1ae639182f00
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-828407: `/biz-review` skill (read-only) for the business-review routine

## Problem

- **Type**: feature
- The `business-review` routine (Mondays 09:00, profile file) can only call ccxp-skills skills: `routine-config.py:149` rejects any other skill with `unknown skill`, and steps accept only `{skill, args}` (no prompt step).
- Today it runs `/todo hub` only. Four owner-requested sections have no skill that produces them read-only:
  - SOC2: Drata readiness and progress against 2027-03-31 (`/drata-boost` lives in synx-skills, so it is rejected; `report` mode also commits a log and opens a PR, so it is not read-only).
  - Costs: Cloudsmith quota % and trend (`GET /v1/quota/synx/`), GitHub Actions usage and billing (`gh api`), weekly AWS budget-alert mail, monthly vendor spend (QuickBooks read tools).
  - Engineering scorecard: CI pass rate on default branches and nightlies, open PRs by age, support issues by age, tasks closed vs filed.
  - Queue health: stale claims, 30+ day untouched tasks, lint errors beyond what `/todo hub` prints.
- The `email-digest` routine uses `/email-triage --window 7d`; it has no `needs-reply` filter, deadline/amount extraction or "unanswered over 3 days" flag. Cover it too, as an `--only-needs-reply` mode or a sibling skill.
- Done looks like:
  - `/biz-review [soc2|costs|scorecard|queue|all] --no-slack` prints one read-only report and writes nothing outside its own record.
  - It is accepted as a routine step; the profile `business-review` routine switches to it.
  - Sections without a connector say so instead of failing. No `allow:` capability beyond the Slack post.
  - Open question for design: allow synx-skills skills as routine steps, or vendor the Drata read into ccxp-skills.
