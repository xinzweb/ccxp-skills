# Roadmap

Multi-IPM view of what this repo is committing to and watching, updated in
place by `/ipm` step 5b every time the ritual runs (see `ipm/SKILL.md`). This
file lives locally in this repo; there is no separate hub repo.

**Last updated**: 2026-12-14

## Near-term

| Week of | Task | Why |
|---|---|---|
| 2026-12-14 | [T20261019-187676](https://github.com/xinzweb/ccxp-skills/blob/main/dev/TODO/T20261019-187676-claim-id-pid-orphan-reclaim.md) — Change claim-id from host-hash:path-hash to host-hash:PID so orphaned claims can be reclaimed | Carry-over |
| 2026-12-14 | [T20261215-410663](https://github.com/xinzweb/ccxp-skills/blob/main/dev/TODO/T20261215-410663-bus-request-lifecycle-design.md) — Bus request lifecycle (design only) | Carry-over |
| 2026-12-14 | [T20261217-330525](https://github.com/xinzweb/ccxp-skills/blob/main/dev/TODO/T20261217-330525-auto-model-picking-for-jobs-and-autopilot.md) — Auto model picking for ccxp-agent jobs and autopilot cycles | Carry-over |

## Deferred / on watch

| Task | Why cut | As of |
|---|---|---|
| [T20261216-353529](https://github.com/xinzweb/ccxp-skills/blob/main/dev/TODO/T20261216-353529-meeting-secretary-zoom-design.md) — Meeting secretary for Zoom sessions (design only) | Design-only, owner decision pending; re-surfaced 2026-12-21 | 2026-12-14 |
| [T20261215-241086](https://github.com/xinzweb/ccxp-skills/blob/main/dev/TODO/T20261215-241086-verify-ask-rules-under-bypass-and-p-mode.md) — Verify native ask rules under bypassPermissions and in an unattended -p run | Owner decision pending, not cron-eligible | 2026-12-14 |
| [T20261215-624512](https://github.com/xinzweb/ccxp-skills/blob/main/dev/TODO/T20261215-624512-migrate-gh-git-wrapper-call-sites-to-bare-gh-git.md) — Migrate gh.sh / git.sh call sites to bare `gh` / `git`, delete the forwarders and bash shims | Blocked on owner machine setup | 2026-12-14 |
| [T20261021-164802](https://github.com/xinzweb/ccxp-skills/blob/main/dev/TODO/T20261021-164802-review-and-redesign-gh-git-wrappers.md) — Review and redesign the gh/git wrappers (bash review + separate-repo Go redesign for per-repo account switching) | Open, not cron-eligible; drained from 2026-12-07 | 2026-12-14 |

## Recently shipped

| Week of | Task | Shipped |
|---|---|---|
| 2026-12-07 | [T20261125-264487](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261125-264487-retire-blocks-field-depends-on-only.md) — Retire `blocks`, keep only `depends_on` | 2026-12-11 |
| 2026-12-07 | [T20261124-502781](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261124-502781-hud-restore-busvariants.md) — restore busVariants in hud/model.ts | 2026-12-11 |
| 2026-12-07 | [T20261121-261197](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261121-261197-hud-redci-supersede-and-list.md) — HUD red-CI counts superseded failures; add `hud-redci.sh list` | 2026-12-11 |
| 2026-12-07 | [T20261121-359191](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261121-359191-context-file-naming-n-r-t-slug.md) — Context file naming convention `n<k>-r<job>-t<taskid>-slug` | 2026-12-11 |
| 2026-12-07 | [T20261022-349299](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261022-349299-dispatcher-detached-bg-jobs.md) — ccxp-agent dispatches detached `claude --bg` jobs | 2026-12-11 |
| 2026-12-07 | [T20261021-291375](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-15-T20261021-291375-schedule-delivered-autoclose-sweep-synxdb-support.md) — Schedule the customer-support delivered-autoclose sweep (cron) for synxdb-support | 2026-12-15 |
| 2026-12-07 | [T20261020-231370](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-15-T20261020-231370-go-rewrite-gh-git-wrappers-deprioritized.md) — Rewrite `_gh/gh.sh` / `_gh/git.sh` as a compiled Go binary (staged, opt-in) | 2026-12-15 |
| 2026-12-07 | [T20261014-144630](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-14-T20261014-144630-epic-skill-status-refresh-drive.md) — /epic skill (status, refresh, drive) | 2026-12-14 |
| 2026-12-07 | [T20261028-273649](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261028-273649-ledger-inputs-actions-refs.md) — Ledger persists inputs, actions and ref counters | 2026-12-11 |
| 2026-12-07 | [T20261103-169088](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-15-T20261103-169088-autopilot-config-and-raise-default-caps.md) — Add /autopilot config and raise autopilot default caps | 2026-12-15 |
| 2026-12-07 | [T20261122-212315](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261122-212315-hud-help-and-config-show.md) — `/hud help [topic]` and a read-only `/hud config` | 2026-12-11 |
| 2026-12-07 | [T20261123-248916](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261123-248916-hud-drop-alerts-cell.md) — drop the "alerts" cell from the HUD | 2026-12-11 |
| 2026-12-07 | [T20261122-192945](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261122-192945-hud-one-ci-with-failed-run-url.md) — HUD shows one CI, with the failed run URL when red | 2026-12-11 |
| 2026-12-07 | [T20261123-135901](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261123-135901-scrub-pii-from-public-repo.md) — Scrub PII from the public repo | 2026-12-11 |
| 2026-12-07 | [T20261123-136500](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261123-136500-configurable-ci-job-cap.md) — Configurable CI job cap | 2026-12-11 |
| 2026-12-07 | [T20261124-153489](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261124-153489-hud-details-sectioned-layout.md) — HUD details: one labeled row per section | 2026-12-11 |
| 2026-12-07 | [T20261126-213289](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20261126-213289-todo-sweep-orders-queue-by-depends-on.md) — `/todo sweep` orders queue.md by depends_on | 2026-12-11 |
| 2026-12-07 | [T20261124-363815](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-12-T20261124-363815-hud-limit-cell-gap-coloring.md) — HUD limit cell colored by the gap to runout | 2026-12-12 |
| 2026-12-07 | [T20260813-406012](https://github.com/xinzweb/ccxp-skills/blob/main/dev/JOURNAL/2026-12-11-T20260813-406012-ccxp-phase0-sync-abandons-unmerged-self-authored-pr.md) — `ccxp` Phase 0 sync silently switches away from a self-authored branch with an open, unmerged PR | 2026-12-11 |
