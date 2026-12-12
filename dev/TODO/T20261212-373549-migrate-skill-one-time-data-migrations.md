---
status: In Progress
estimation: 1
source: this conversation, 2026-12-12 (owner request, jobs after T20261212-144625)
related: T20261212-144625
type: feature
description: /migrate skill runs one-time data migrations after a manual plugin update; SessionStart nudges when legacy data is found
claimed_by: cc1-9f320372:c449ccbc3d476841
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261212-373549: Build the /migrate skill (one-time data migrations after a plugin update)

## Problem

- **Type**: feature
- Owner request: "I expect a skill to do the migration, and this should be part of the upgrade process for the ccxp from release x to release y, thoughts?"
- Owner's proposed shape: "I am thinking something like a plugin update (manually done by the user), then a skill like /migrate or something like that to do the migration steps after the update? thoughts? Also, the plugin can recommend /migrate if it detects legacy data?" Go-ahead: "L74 go".
- Today the session-isolation move exists only as `session.sh migrate-isolation` (T20261212-144625) and the owner hand-edits `migration-review.md` for rows that cannot be placed; no skill ties one-time data steps to an upgrade.
- Agreed shape (owner approved in conversation; recorded here, d85):
  - The user updates the plugin by hand (`/plugin`), then runs `/migrate`.
  - Each migration is `migrate/migrations/<version>-<slug>.sh` and provides a read-only `detect` probe (due = legacy data present, not a version or applied record, so skipped releases, manual edits and rollbacks work), a dry run, idempotent apply with backup first, verify, rollback. A run log (no secrets) records what ran.
  - Nudge: SessionStart runs the detect probes (read-only, fast, silent on failure) and prints one line such as `legacy data found (session isolation): run /migrate`. It never applies anything.
  - `/migrate` (no args) lists due migrations with their dry-run summary, asks only the judgment items, applies, verifies. `/migrate --rollback <id>`, `/migrate status`.
  - First migration: session isolation, wrapping `session.sh migrate-isolation`; unplaceable rows are asked interactively (`slot: <label>` or `skip`); `migration-review.md` may stay as the backing store.
  - Release side: the release procedure in `dev/guidelines.md` says a change that needs a one-time data step must ship a migration; release notes list due migrations.
  - `/migrate` and `/migrate-task` get clearly distinct descriptions; `/migrate-task` is not renamed (a /task consolidation is designed elsewhere).
- Leftover from the PR #327 review: `agent-pairing/hud-ledger.md:7` still names `ccxp-ledger.md`.
- Constraints: d98, d82 (no hardcoded profile path; use `$CLAUDE_CONFIG_DIR`), d101 (`depends_on` only). Tests use temp dirs and never read or write a real profile.
