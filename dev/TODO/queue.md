# TODO Queue

Ordered priority queue. Top = highest priority. One line per task, kept in
sync with `dev/TODO/` by `/todo sweep` (adds missing, strikes closed/parked).
Reordered by `/stage` (append to the end if missing) and `/top` (move to the
front). It's a plain list — hand-editing the order is a fully valid way to
reprioritize.

- [T20261215-376146](T20261215-376146-hud-usage-cell-test-fails-near-utc-midnight.md): HUD usage-cell test fails every day from 22:48 to 24:00 in the runner's time zone
- [T20261215-208108](T20261215-208108-registry-lint-deprecations.md): Registry lint for dev/DEPRECATIONS.md, plus removal wording in reader warnings
- [T20261215-116210](T20261215-116210-migrate-status-checklist-and-nudge.md): /migrate status prints the owner checklist; nudge says upgrade steps due
- [T20261215-215382](T20261215-215382-release-checklist-script.md): release-checklist.sh: due deprecations, units since the last tag, release notes block
- [T20261215-201828](T20261215-201828-ccxp-gh-install-unit.md): Retrofit a declinable install unit for ccxp-gh (7.17.0)
- [T20261215-425450](T20261215-425450-retro-ipm-deprecation-line.md): /retro and /ipm: overdue and waiting deprecation rows
- [T20261215-241086](T20261215-241086-verify-ask-rules-under-bypass-and-p-mode.md): Verify native ask rules under bypassPermissions and in an unattended -p run
- [T20261215-624512](T20261215-624512-migrate-gh-git-wrapper-call-sites-to-bare-gh-git.md): Migrate gh.sh / git.sh call sites to bare `gh` / `git`, delete the forwarders and bash shims
- [T20261125-315142](T20261125-315142-migrate-synxdb-build-pipeline-blocks-to-depends-on.md): Migrate synxdb-build-pipeline from `blocks:` to `depends_on`
- [T20261022-287778](T20261022-287778-ccxp-hud-live-ui-smoke.md): ccxp-hud live-UI smoke test (manual)
- [T20261021-291375](T20261021-291375-schedule-delivered-autoclose-sweep-synxdb-support.md): Schedule the customer-support delivered-autoclose sweep (cron) for synxdb-support
- [T20261016-278922](T20261016-278922-lint-forbid-bare-gh-git-remaining-wrapper-hardening.md): lint forbid bare network gh/git in skills + remaining `_gh` wrapper hardening
- [T20261211-286460](T20261211-286460-cloudflare-vendored-skill-policy.md): Cloudflare vendored-skill policy: normalize or mark `upstream:`
- [T20261010-762961](T20261010-762961-cloudflare-family-router-and-dedupe.md): Cloudflare family: router description, 'not for' lines, drop duplicated references
- [T20260928-101526](T20260928-101526-fix-skill-review-2026-09-28-findings.md): Fix the 2026-09-28 skill-review findings (bugs → script paths → concision)
- [T20261001-319589](T20261001-319589-replace-slack-mcp-with-bot-token-webapi.md): Retire MCP-based Slack access for ccxp automation — move to a bot-token Web API
- [T20261008-636871](T20261008-636871-auto-bump-plugin-version.md): Auto-bump plugin.json version on release
- [T20261012-949870](T20261012-949870-support-skill-p2-reporter-dry-run.md): support skill P2: status reporter engine in dry-run (cadence, renderer, marker, tick)
- [T20261012-383399](T20261012-383399-support-skill-p3-live-reporting.md): support skill P3: live reporting (manual-approved one-shot, then scheduled tick on one real task)
- [T20261012-278418](T20261012-278418-support-skill-p4-ci-enforcement-and-tuning.md): support skill P4: CI enforcement of the regression-commit rule and cadence tuning
- [T20260827-238870](T20260827-238870-remove-solo-repo-mode.md): Remove solo-repo (no-CI) mode; always follow the team-repo (peer/CI) process
- [T20260829-362863](T20260829-362863-solo-to-team-mode-conversion-checklist.md): Write the solo-mode → team-mode conversion checklist for any ccxp repo
- [T20261020-131330](T20261020-131330-customer-support-skill-automate-full-support-issue-lifecycle.md): customer-support skill: automate the full lifecycle of a support issue (triage -> deliver)
- [T20261021-164802](T20261021-164802-review-and-redesign-gh-git-wrappers.md): Review and redesign the gh/git wrappers (bash review + separate-repo Go redesign for per-repo account switching)
- [T20261019-187676](T20261019-187676-claim-id-pid-orphan-reclaim.md): Change claim-id from host-hash:path-hash to host-hash:PID so orphaned claims can be reclaimed
- [T20261109-584639](T20261109-584639-verify-rituals-live-after-release.md): Verify the persona-driven daily rituals live after the release
- [T20261124-177980](T20261124-177980-blocked-by-migration-script-and-dry-run-report.md): Blocked by migration script and dry-run report
- [T20261211-125733](T20261211-125733-remove-blocked-by-status-and-compat-reader.md): Remove `Blocked by` status and the compat reader
- [T20261210-423026](T20261210-423026-meeting-agendas-short-topic-level.md): Meeting agenda rule (d107), decide where it lives
- [T20261211-147747](T20261211-147747-support-p2-owner-decisions-q1-q2-q4-q5-q6-q11.md): owner decisions for support P2 reporter (Q1, Q2, Q4, Q5, Q6, Q11)
- [T20261211-124446](T20261211-124446-shared-standing-rules-file-for-job-briefs.md): Shared standing-rules file for job briefs
- [T20261211-419771](T20261211-419771-cross-machine-memory-sharing-owner-decision.md): Cross-machine memory sharing: owner decision
- [T20261211-503774](T20261211-503774-drop-legacy-needs-reader.md): drop the legacy needs: reader one release after the merge
- [T20261211-203779](T20261211-203779-session-brief-hook-for-persona.md): Wire the session-brief SessionStart hook and shrink two persona sections
- [T20261212-112084](T20261212-112084-subagent-model-by-complexity.md): Subagents choose their model by job complexity
- [T20261215-363036](T20261215-363036-claim-liveness-shorter-window-and-host-session-id.md): Claim liveness: shorter stale window, hostname and session suffix in claimed_by
- [T20261215-137322](T20261215-137322-address-pr-force-claim-option.md): `/address-pr <n> --force-claim`
- [T20261215-266416](T20261215-266416-bus-delivered-receipts.md): Bus delivered-receipts
- [T20261215-202390](T20261215-202390-hud-day-and-week-cell-density.md): HUD DAY and WEEK cell density
- [T20261215-410663](T20261215-410663-bus-request-lifecycle-design.md): Bus request lifecycle (design only)
- [T20261215-384299](T20261215-384299-hud-stats-finished-tasks-24h-and-28day-average.md): HUD stats - finished tasks in the last 24 h and a rolling 28-day average, from the journal
- [T20261215-188784](T20261215-188784-autopilot-scanner-drop-holds-probe-each-lap.md): Autopilot as a scanner: drop holds, revisit every task once per lap with a read-only probe
