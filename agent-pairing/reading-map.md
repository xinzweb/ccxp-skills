# Which reading goes to the local lane

The reading steps of the skills that read much (T20261224-145829). Lane classes:

- **find**: which file and line; the reading list (`scripts/scout.py`, `local-lane.md`)
- **extract**: fields or quotes from named files (`local-job.py --kind extract`; many files or one long text: `--kind batch`; a closed question about a picture: `--kind picture`)
- **script**: no model needed
- **Claude**: rules, code about to be changed, the diff under review, judgment, summaries where facts matter, anything that writes, pushes or decides

| Skill / verb | Reading step | Class |
|---|---|---|
| `drive` | 1 pick: queue, blockers, readiness | script |
| `drive` | 2 design and 3 implement: where in the repo the goal lives | find |
| `drive` | the task file, design, code to change, test output | Claude |
| `task new`, `track` | is there an open task like this; related places | find, then Claude judges |
| `task list`, `next`, `sweep`, `stage`, `top` | queue and task headers | script |
| `pr address` | callers and docs outside the diff that name what changed | find |
| `pr address` | the diff, the review report, the lines to fix | Claude |
| `pr address`, `ci`, `rca` | failing lines of a CI log | script (`gh run view --log-failed`, `grep`) |
| `ci`, `rca` | where the failing test or message comes from | find |
| `ci`, `rca` | cause and fix | Claude |
| `pr land` | the uncommitted diffs | Claude |
| `retro`, `ccxp` | git log, merged PRs, metrics | script |
| `retro`, `ccxp` | per journal entry: what shipped, what went wrong | extract, then Claude grades |
| `ipm` | candidates and task headers | script; picking is Claude |
| `refresh` | what changed since the item was written | script (`git log`), then find |
| `memory distill` | per memory file: is its rule already in a skill or doc | find; the change is Claude |
| `journal-compact` | per entry: title, date, outcome line | extract; the digest is Claude |
| `support` | issue labels and markers | script; the customer's words are Claude |
| `mail` | mail content | Claude (not files of a folder; private) |
| `distill` | decision log | script; rules are Claude |
| `check done`, `secrets`, `docs`, `probe` | command output, lint, metrics | script; the verdict is Claude |

## Which verbs read most

Tool output of reading commands in one setup's transcripts, 14 days, counted to the last skill invoked (bytes / 4, so rough): `pr address` (with its old alias) about 5.4M tokens, `drive` about 4.8M, `task new` about 2.4M; the next is under 0.7M. So `drive` and `pr address` carry the reading-list step.
