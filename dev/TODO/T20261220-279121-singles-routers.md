---
status: In Progress
estimation: 1
source: owner request, job 1388, 2026-12-20
type: feature
description: Rename the single-verb domains: /site verify, /memory distill, /translate patent, /env setup, /net help, /biz review, /diagnose
depends_on: [T20261220-850180]
claimed_by: cc1-9f320372:43756ee02f1353d4
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261220-279121: Rename the single-verb domains: /site verify, /memory distill, /translate patent, /env setup, /net help, /biz review, /diagnose

## Problem

- **Type**: feature
- verify-site, memory-to-skill, translate-patent, 1password-env-setup, help-net, biz-review, diagnosing-bugs each get a router (`/diagnose` is a tier-1 verb: a plain skill, no router) and an alias.
- `/distill` and `/tdd` are unchanged.
- Part of T20261220-277266. Versioning: adds routers and aliases (MINOR); no version bump, tag or release.
