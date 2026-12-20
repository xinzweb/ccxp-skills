---
status: In Progress
estimation: 1
source: owner "keep slack", 2026-12-20 (job 189)
related: T20261220-277266
description: restore bare /slack [--channel <name>] <message> posting after the router rename
type: bug
claimed_by: cc1-50ac6891:223875af9b7ae12f
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-14
---

# T20261220-342618: Keep bare `/slack <message>` posting after the router rename

## Problem

- **Type**: bug
- Owner words: "keep slack".
- 10.0.0: `/slack [--channel <name>] <message>` posted; no `--channel` used the default webhook `SLACK_WEBHOOK_URL`.
- Now: `slack/SKILL.md` is a router; a first word that is not `send` or `replies` prints the verb table and sends nothing (`Unknown verb` step).
- Owner rule d100000193: taking a feature away is MAJOR; keeping the old form keeps the next release MINOR.
- Done looks like:
  - first word not `send`/`replies` (including `--channel`): whole argument is treated as `send`
  - bare `/slack` with no arguments still prints the verb table
  - default webhook and channel whitelist rules unchanged
  - bats test covers the routing

## Other routers (audit, no change made)

- `task` and `repo` were already routers in 10.0.0 with the same table-on-no-verb behaviour; unchanged since.
- `biz`, `check`, `ci`, `env`, `mail`, `memory`, `net`, `pr`, `site`, `support`, `translate` are new names: no 10.0.0 skill of that name, so no bare form was taken away.
- `/slack` is the only router that replaced a 10.0.0 skill of the same name; the old names (`slack-check-reply`, `design-score`, ...) stay as deprecated aliases until the next major.
