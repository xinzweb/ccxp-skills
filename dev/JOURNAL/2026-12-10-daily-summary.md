# Daily Summary: 2026-12-10

## Resolved

Nothing merged yesterday

## Nightly health

- Runs checked: 64
- Failures: 1 (tests)
- Tasks created: 0 (None)
- Classification breakdown: 1 transient (packages.microsoft.com apt 403 during install bats; 5 later main runs green; no task)
- Alert-thread replies: 0 posted, 1 no matching alert found, 0 already replied

## PRs needing attention

None — every open PR is actionable or already in flight

## Top 5 next

1. T20261125-361713 - queue consumers read derived dependants (claim PR #33 open)
2. T20261125-187172 - HUD blocked bucket and autopilot big-task rule on depends_on
3. T20261125-366351 - todo-deps migrate for blocks with dry-run
4. T20261125-264487 - retire blocks field, depends_on only
5. T20261125-288322 - migrate own task files from blocks to depends_on

## Epic progress

### E1 — Customer support skill

Goal: customer-reported GitHub issues get intake into a `support` task type, status updates with an ETA (daily, 4h, hourly near the due date), and a simplified repro plus an e2e regression test committed with the fix
11 tasks: 6 Done · 0 Review · 1 In Progress · 0 Design · 0 Blocked/Parked · 4 Open
Leading: T20261012-109735 Done (no PR)
⚠ stale: no task under this epic changed in ≥7 days

### E2 — Persona to skills, skills to scripts

Goal: shrink the ccxp-agent persona by moving procedures into skills with scripts, let `/retro` keep the persona current from the decisions log, and turn deterministic skill prose into tested `scripts/*.sh`
5 tasks: 1 Done · 0 Review · 0 In Progress · 0 Design · 0 Blocked/Parked · 4 Open
Leading: T20261124-147908 Done (no PR)
⚠ stale: no task under this epic changed in ≥7 days

### E3 — Dependency chain replaces `Blocked by`

Goal: a task that discovers a dependency keeps its real status and records the dependency; the system shows the dependency chain (and the first open leaf to work next), and no task is ever shown as blocked
7 tasks: 1 Done · 0 Review · 2 In Progress · 0 Design · 0 Blocked/Parked · 4 Open
Leading: T20261124-320024 Done (no PR)
⚠ stale: no task under this epic changed in ≥7 days

### E4 — Decisions to code

Goal: turn standing decisions that are enforced only by prose or memory into scripts, config, skills and checks, so the rule holds without anyone remembering it and the persona stays small
7 tasks: 2 Done · 0 Review · 0 In Progress · 0 Design · 0 Blocked/Parked · 5 Open
Leading: T20261124-392722 Done (no PR)

## Task attribution by location

| Location | Class | Shipped | In-flight | Total |
|----------|-------|---------|-----------|-------|
| (unattributed) | unattributed | 0 | 10 | 10 |
| cc1-50ac6891:106b09463f085cb8 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:2405baa3ca5b7100 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:3259fb54c60ab149 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:42c26fb875d726e0 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:70c2e1ebb65a8b18 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:71a857f828aba573 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:79b7bb9124eb6646 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:7c416de3d8cab575 | interactive | 1 | 0 | 1 |
| cc1-50ac6891:9be2f5145d25b4ed | interactive | 0 | 1 | 1 |
| cc1-50ac6891:beaec3e8bffbdc37 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:e68b46eab14758b1 | interactive | 0 | 1 | 1 |

## Open escalations

- None

## Housekeeping

- No claim housekeeping needed (one session per clone)
- Slack post FAILED: SLACK_WEBHOOK_URL_DEV is not set (needed for --channel dev).
- Slack standup not posted: standup channel and SLACK_WEBHOOK_URL_DEV not configured
