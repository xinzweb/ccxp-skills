# Weekly Retro: 2026-12-18

**Period**: 2026-12-11 to 2026-12-18
**IPM commit**: `dev/JOURNAL/2026-12-14-ipm-weekly.md`

## Metrics

| Metric | Value |
|--------|-------|
| Tasks completed | 244 task-ID journal files dated in the window (incl. bulk moves) |
| PRs merged | 462 (floor: PR list hit its 500 cap) |
| PRs still open | 0 at metrics time (PR 626 was open at standup) |
| Stale PRs (>3 days open) | 0 |
| Avg PR cycle time | 0.5 h |
| CI pass rate | 96% (3140 of 3272, not truncated); delta vs prior retro (95.7%): about +0.3 pp |
| Top failing workflows | tests (83), repo-checks (41), Markdown Lint (8) |
| Deviation rate | 15% (6 of 40 PRs, capped at 40); review: #665, #659, #655, #641, #638, #636 |
| Escalations sent | 0 in this clone (floor; live Slack not reachable from this job) |
| Escalations resolved | 0 |
| Backlog size | 35 TODO |
| Parking lot size | 2 |
| Focus list grade | The 2026-12-14 IPM carried a drain list only (design-only and owner-blocked tasks, none started); no committed picks to grade |
| Cron data | no cron logs reachable from this clone; rows skipped |

## What went well

- Very high throughput with 0.5 h average cycle time and no stale PRs; the queue-stage, claim and ship loop works end to end (HUD, pick-model, clone lock, wrong-repo guard, release bumps 8.2.0 to 9.2.0 all landed).
- CI pass rate held at 96% over a much larger run count.
- Nightly runs on main were all green (100 runs checked at standup).

## What needs improvement

- `tests` and `repo-checks` account for 124 of 132 CI failures; most are likely fast-iteration PR failures, but the split is worth a look.
- Markdown Lint failed 8 times, and again today: the standup renderer's `--format journal` output breaks MD022 and MD032 (no blank lines around headings and lists). It had to be hand-fixed before CI passed.
- 15% of sampled PRs had a human step in; the six listed above were not individually traced this retro.
- The standup and retro jobs have no Slack channel, token or MCP, so nothing could be posted and thread replies could not be read.

## Delivered but not planned

Not graded: the IPM list held no committed picks, so everything shipped this week was unplanned by that list.

## What's fine as-is

- Backlog size (35) and parking lot (2) are stable.
- Journal sweep: nothing to move.

## Action items created

None filed by this unattended run. Candidates for the owner: fix `render-standup.sh --format journal` blank lines (MD022 and MD032); configure a standup channel, token or MCP for ritual jobs.

## Journal sweep

None (zero Done tasks left in `dev/TODO/`).

## Velocity

`dev/velocity.json`: hours_per_point=0.09, points_per_week=121.0, sample_size=238, bootstrap=false (inflated by bulk journal moves in the window).

## Skill quality, External scan, Persona review, Memory review

Not run in this unattended job (time-boxed). Skill quality, external scan, persona review, single-home audit and overdue-deprecation phases are deferred to the next interactive retro.

## Stale escalations

None (auto_resolved_a=0, auto_resolved_b=0, stale_surfaced=0).

## Chore review

No `dev/chore.md` handling needed this run.

## Prior retro follow-up

Prior retro `2026-12-11-retro-weekly.md` action items were not re-audited in this run.

## Housekeeping

- Slack summary: not posted (no channel configured, no MCP, no token).
