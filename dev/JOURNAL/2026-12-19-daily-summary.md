# Daily Summary: 2026-12-19

## Resolved

- docs(claim,drive): remove solo-repo (no-CI) mode (T20260827-238870) (PR #626)
- feat(agent-pairing): usage-mode.sh throttling mode (T20261217-333788) (PR #646)
- fix(tests): alias registry test accepts the release version in the since column (PR #648)
- feat(hud): runout marker, mode cell and runs-out line (T20261217-416803) (PR #649)
- feat(agent-pairing): DOP limit from the usage mode (T20261217-295622) (PR #650)
- feat(agent-pairing): picker without fable or opus jobs, persona reads the usage mode (T20261217-876577) (PR #651)
- feat(hud): /hud details order top, repo, session; colours by position (T20261217-366162) (PR #652)
- docs(agent-pairing): model-picking.md as the throttling spec (T20261217-152484) (PR #653)
- chore(release): bump ccxp-skills to 9.3.0 (PR #654)
- docs(task): T20261217-307599 address-pr entry gate admit paths (design + claim) (PR #655)
- fix(address-pr): entry gate admits claim-only, own-claim, parked docs-only and dead-clone close PRs (T20261217-307599) (PR #656)
- docs(tasks): close T20261217-307599 address-pr entry gate admit paths (shipped in #656) (PR #657)
- chore(release): bump ccxp-skills to 9.4.0 (PR #658)
- fix(address-pr): entry gate admits the real shapes of the stuck PRs (T20261217-895005) (PR #659)
- docs(tasks): close T20261217-895005 entry gate real stuck PR shapes (shipped in #659) (PR #660)
- chore(release): bump ccxp-skills to 9.5.0 (PR #661)
- docs(tasks): file T20261218-284476 fix the missed-check gap (PR #662)
- docs(tasks): file T20261218-272044 autopilot follows the hub (PR #663)
- docs(tasks): option A for hub-started autopilot (T20261218-272044): decision, design, sub-tasks (PR #664)
- chore(todo): claim T20261218-272044 (hub-started autopilot design) (PR #665)
- docs(tasks): file T20261218-385153, dispatcher verifies job delivery (design) (PR #666)
- docs(journal): daily summary 2026-12-18 (PR #667)
- docs(retro): weekly retro 2026-12-18 (PR #668)
- chore(todo): claim T20261001-319589 (PR #669)
- feat(slack): token-form fallback for /rca step 5.5 (T20261001-319589) (PR #670)
- chore(todo): release claim on T20261001-319589 (remaining steps are owner or other-repo) (PR #671)
- chore(todo): claim T20260829-362863 (PR #672)
- feat(repo-conventions): mode.sh sees ruleset protection, close solo-to-team task (T20260829-362863) (PR #673)
- chore(todo): claim T20261109-584639 (verify persona rituals live) (PR #674)
- docs(tasks): design for T20261109-584639 verify persona rituals live (PR #675)

## Nightly health

- Runs checked: 100
- Failures: 2 (tests, tests)
- Tasks created: 2 (T20261218-316573, T20261218-206403)
- Classification breakdown: 1 our code: flaky test (clone_lock.bats setup race, bats shard 2/4), 1 our code: flaky test (clone_lock.bats stale-lock race, bats shard 2/4)
- Alert-thread replies: 0 posted, 0 no matching alert found, 0 already replied

## PRs needing attention

None — every open PR is actionable or already in flight

## Top 5 next

1. T20261218-316573 - clone_lock stale-race instrumentation, closed by the autopilot loop (today's journal), drops off next tick
2. T20261218-257146 - autopilot verifies each cycle before record (closed in #711 per log)
3. T20261218-660507 - independent verifier subagent, GREEN usage mode only
4. T20261218-225255 - duplicate-task and leftovers checks in verify-delivery.sh
5. T20261218-385153 - design: dispatcher verifies job delivery before relaying done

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
⚠ stale: no task under this epic changed in ≥7 days

## Task attribution by location

| Location | Class | Shipped | In-flight | Total |
|----------|-------|---------|-----------|-------|
| cc1-50ac6891:383f27c4f3acbd36 | interactive | 0 | 1 | 1 |
| cc1-50ac6891:dc9a0eccb938f1ba | interactive | 1 | 0 | 1 |
| cc1-9f320372:0e6bbba08c1a7de6 | interactive | 3 | 1 | 4 |
| cc1-9f320372:c287fb960dee64de | interactive | 1 | 0 | 1 |
| cc1-9f320372:c570c06f25e010d4 | interactive | 0 | 1 | 1 |
| cc1-9f320372:f4af0b02fba1849b | interactive | 8 | 0 | 8 |

## Open escalations

- None

## Housekeeping

- No claim housekeeping needed (one session per clone)
- Reclaim sweep skipped (linked worktree job); sync skipped
- Slack: standup channel not configured, no post (Slack post UNVERIFIED: none sent)
- Nightly: both failures are bats shard 2 clone_lock flakes, already tracked; 1.2.1a/1.2.2a skipped (no Slack access)
