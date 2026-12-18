# Daily Summary: 2026-12-18

## Resolved

- feat(hud): AP trend on the stats row, emoji QUEUE row, section colours instead of dividers (T20261216-917005) (PR #609)
- chore(release): bump ccxp-skills to 8.2.0 (PR #610)
- docs(queue): stage T20261216-906176 (PR #611)
- chore(todo): claim T20261216-906176 (hud details group backgrounds) (PR #612)
- feat(hud): retro amber/green look, /hud details groups by colour, fillColor retired (T20261216-906176) (PR #613)
- docs(queue): stage T20261216-143335 (PR #614)
- chore(todo): claim T20261216-143335 (HUD NO_COLOR colour-only and legend) (PR #615)
- feat(hud): NO_COLOR drops colour only, /hud help legend (T20261216-143335) (PR #616)
- feat(migrate): unit 9.0.0-hud-fillcolor-retire (retired HUD config keys) (PR #617)
- chore(release): ccxp-skills 9.0.0 (MAJOR: fillColor retired; retro HUD, NO_COLOR, /hud help legend) (PR #618)
- docs(queue): stage T20261217-330525 (PR #619)
- docs(design): auto model picking helper design (T20261217-330525) (PR #620)
- feat(agent-pairing): pick-model.sh auto model picking for jobs and autopilot (T20261217-330525) (PR #621)
- docs(ipm): weekly IPM 2026-12-14 (PR #623)
- feat(agent-pairing): persona and job-prompt pick the job model with pick-model.sh (T20261217-330525) (PR #624)
- chore(todo): claim T20260827-238870 (remove-solo-repo-mode) (PR #625)
- docs(queue): file and stage T20261217-350760 (PR #627)
- docs(claim): claim T20261217-330525 (forced takeover) persona model picking (PR #628)
- chore(todo): claim T20261019-187676 (PR #629)
- docs(design): T20261019-187676 clone-lock design sections (score 92) (PR #630)
- chore(todo): claim T20261217-350760 (task write verbs wrong-repo guard) (PR #631)
- fix(task): write verbs refuse a wrong-repo write, honour DRIVE_NO_ACTIVE / CCXP_NO_ACTIVE (T20261217-350760) (PR #632)
- feat(session): host-local clone lock for immediate orphan-claim reclaim (T20261019-187676) (PR #633)
- docs(tasks): close T20261019-187676 clone lock for orphan-claim reclaim (shipped in #633) (PR #634)
- chore(release): bump ccxp-skills to 9.1.0 (PR #635)
- docs(guidelines): SemVer rubric by what a caller relies on (T20261217-207515) (PR #636)
- docs(queue): stage T20261217-382291 (PR #637)
- docs(template): optional Release &amp; Versioning section in guidelines.md (T20261217-156499) (PR #638)
- chore(todo): claim T20261217-382291 (HUD pace tick is $) (PR #639)
- feat(hud): pace tick is $ instead of the heavy vertical (T20261217-382291) (PR #640)
- feat(repo): /repo conventions, /repo-conventions stays as a deprecated alias (T20261217-108227) (PR #641)
- docs(journal): close the SemVer rubric, template section and /repo conventions tasks (T20261217-108227) (PR #642)
- docs(queue): stage and claim T20261217-360919, HUD DAY/WEEK last-round strip design (PR #643)
- feat(hud): DAY and WEEK stay visible, last round as gray strip, bar counts used (T20261217-360919) (PR #644)
- chore(release): bump ccxp-skills to 9.2.0 (PR #645)

## Nightly health

- Runs checked: 100
- Failures: 0 (None)
- Tasks created: 0 (None)
- Classification breakdown: All green

## PRs needing attention

None — every open PR is actionable or already in flight

## Top 5 next

1. T20261022-287778 - ccxp-hud live-UI smoke test (manual), top unblocked Open task
2. T20261016-278922 - lint forbidding bare gh/git plus wrapper hardening
3. T20260928-101526 - fix the 2026-09-28 skill-review findings
4. T20261001-319589 - move Slack automation to a bot-token Web API (also unblocks standup posting here)
5. T20261008-636871 - auto-bump plugin.json version on release

## Epic progress

### E1 — Customer support skill

Goal: customer-reported GitHub issues get intake into a `support` task type, status updates with an ETA (daily, 4h, hourly near the due date), and a simplified repro plus an e2e regression test committed with the fix
11 tasks: 7 Done · 0 Review · 0 In Progress · 0 Design · 0 Blocked/Parked · 4 Open
Leading: T20261012-109735 Done (no PR)

### E2 — Persona to skills, skills to scripts

Goal: shrink the ccxp-agent persona by moving procedures into skills with scripts, let `/retro` keep the persona current from the decisions log, and turn deterministic skill prose into tested `scripts/*.sh`
16 tasks: 16 Done · 0 Review · 0 In Progress · 0 Design · 0 Blocked/Parked · 0 Open
Leading: T20261124-147908 Done (no PR)

### E3 — Dependency chain replaces `Blocked by`

Goal: a task that discovers a dependency keeps its real status and records the dependency; the system shows the dependency chain (and the first open leaf to work next), and no task is ever shown as blocked
8 tasks: 8 Done · 0 Review · 0 In Progress · 0 Design · 0 Blocked/Parked · 0 Open
Leading: T20261124-320024 Done (no PR)

### E4 — Decisions to code

Goal: turn standing decisions that are enforced only by prose or memory into scripts, config, skills and checks, so the rule holds without anyone remembering it and the persona stays small
7 tasks: 7 Done · 0 Review · 0 In Progress · 0 Design · 0 Blocked/Parked · 0 Open
Leading: T20261124-392722 Done (no PR)

## Task attribution by location

| Location | Class | Shipped | In-flight | Total |
|----------|-------|---------|-----------|-------|
| (unattributed) | unattributed | 7 | 0 | 7 |
| cc1-50ac6891:2219b25f3dc1af01 | interactive | 1 | 0 | 1 |
| cc1-50ac6891:383f27c4f3acbd36 | interactive | 0 | 1 | 1 |
| cc1-9f320372:01fb266b79bb6366 | interactive | 1 | 0 | 1 |
| cc1-9f320372:0aa1d4f5e897b7cf | interactive | 1 | 0 | 1 |
| cc1-9f320372:0b2855d8ea27630a | interactive | 1 | 0 | 1 |
| cc1-9f320372:3e90538ec06555de | interactive | 1 | 0 | 1 |
| cc1-9f320372:8dcb5053f50e4161 | interactive | 1 | 0 | 1 |
| cc1-9f320372:9415766ed40864e4 | interactive | 1 | 0 | 1 |
| cc1-9f320372:aefe1a77bfd147d9 | interactive | 1 | 0 | 1 |
| cc1-9f320372:c570c06f25e010d4 | interactive | 0 | 1 | 1 |
| cc1-9f320372:c5c4a248f214bbf4 | interactive | 1 | 0 | 1 |
| cc1-9f320372:f4af0b02fba1849b | interactive | 0 | 1 | 1 |

## Open escalations

- None

## Housekeeping

- No claim housekeeping needed (one session per clone)

- Posted: Slack not configured (no standup channel, no token, no MCP); standup not posted. Read-back and reply check (5b) skipped: no Slack access.
