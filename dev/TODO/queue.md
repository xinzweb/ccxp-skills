# TODO Queue

Ordered priority queue. Top = highest priority. One line per task, kept in
sync with `dev/TODO/` by `/todo sweep` (adds missing, strikes closed/parked).
Reordered by `/stage` (append to the end if missing) and `/top` (move to the
front). It's a plain list — hand-editing the order is a fully valid way to
reprioritize.

- [T20261211-351336](T20261211-351336-gate-and-pick-external-depends-on.md): todo-gated, leaf and autopilot pick read external depends_on entries
- [T20261211-203504](T20261211-203504-drive-chases-external-depends-on.md): /drive pushes every dependency forward, including external conditions
- [T20261125-288322](T20261125-288322-migrate-ccxp-skills-blocks-to-depends-on.md): Migrate ccxp-skills' own task files from `blocks:` to `depends_on`
- [T20261125-315142](T20261125-315142-migrate-synxdb-build-pipeline-blocks-to-depends-on.md): Migrate synxdb-build-pipeline from `blocks:` to `depends_on`
- [T20261022-287778](T20261022-287778-ccxp-hud-live-ui-smoke.md): ccxp-hud live-UI smoke test (manual)
- [T20261021-291375](T20261021-291375-schedule-delivered-autoclose-sweep-synxdb-support.md): Schedule the customer-support delivered-autoclose sweep (cron) for synxdb-support
- [T20261020-231370](T20261020-231370-go-rewrite-gh-git-wrappers-deprioritized.md): Rewrite `_gh/gh.sh` / `_gh/git.sh` as a compiled Go binary (deprioritized)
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
- [T20261014-144630](T20261014-144630-epic-skill-status-refresh-drive.md): /epic skill (status | refresh | drive)
- [T20261020-131330](T20261020-131330-customer-support-skill-automate-full-support-issue-lifecycle.md): customer-support skill: automate the full lifecycle of a support issue (triage -> deliver)
- [T20261021-164802](T20261021-164802-review-and-redesign-gh-git-wrappers.md): Review and redesign the gh/git wrappers (bash review + separate-repo Go redesign for per-repo account switching)
- [T20261019-187676](T20261019-187676-claim-id-pid-orphan-reclaim.md): Change claim-id from host-hash:path-hash to host-hash:PID so orphaned claims can be reclaimed
- [T20261103-169088](T20261103-169088-autopilot-config-and-raise-default-caps.md): Add /autopilot config and raise autopilot default caps
- [T20261109-179471](T20261109-179471-rituals-usage-cost-warning.md): Usage-cost warning for the persona-driven daily rituals
- [T20261109-584639](T20261109-584639-verify-rituals-live-after-release.md): Verify the persona-driven daily rituals live after the release
- [T20261124-177980](T20261124-177980-blocked-by-migration-script-and-dry-run-report.md): Blocked by migration script and dry-run report
- [T20261211-125733](T20261211-125733-remove-blocked-by-status-and-compat-reader.md): Remove `Blocked by` status and the compat reader
- [T20261124-395783](T20261124-395783-ci-failure-response-skill-d148.md): CI-failure response into a skill and script (d148)
- [T20261124-290097](T20261124-290097-shared-merge-gate-prompt-snippet-d101.md): Shared job-prompt snippet for the merge gates (d101)
- [T20261124-271756](T20261124-271756-sensitive-name-alias-list-check-d96.md): Customer and partner name check driven by an alias list (d96)
- [T20261124-141354](T20261124-141354-rulebook-rerender-trigger-d113.md): Rulebook re-render trigger on decision changes (d113)
- [T20261122-192945](T20261122-192945-hud-one-ci-with-failed-run-url.md): HUD shows one CI, with the failed run URL when red
- [T20261126-213289](T20261126-213289-todo-sweep-orders-queue-by-depends-on.md): `/todo sweep` orders queue.md by depends_on
- [T20261130-125954](T20261130-125954-hud-kpi-cell-and-project-skill-routine-steps.md): HUD KPI cell from the ops KPI JSON, and routine steps that call repo skills
- [T20261207-406741](T20261207-406741-ledger-job-state-from-claude-agents-json.md): Spike: ledger and HUD job state from claude agents --json
- [T20261207-299714](T20261207-299714-hooks-for-session-briefing-and-notification.md): Spike: SessionStart and Notification hooks replace persona prose
- [T20261207-321460](T20261207-321460-routines-wake-on-native-scheduled-tasks.md): Spike: routine wake on native scheduled tasks
- [T20261207-281855](T20261207-281855-bus-transport-channels-or-cross-session-messaging.md): Spike: bus transport on Claude Code channels or cross-session messaging
- [T20261207-304946](T20261207-304946-consent-as-native-permission-rules.md): Consent list: express standing allow and deny as native permission rules
- [T20261207-514966](T20261207-514966-ci-auto-rca-scope-and-cost-caps.md): CI auto-RCA: scope and cost caps, evidence rule
- [T20261207-156817](T20261207-156817-retro-deviation-rate-and-rejected-pr-review.md): Retro: deviation rate and human-rejected PR review
- [T20261210-433758](T20261210-433758-hub-hud-cell-and-pin-helpers.md): HUD hub cell and pin helpers (`/top --hub`, `/pin`)
- [T20261210-270381](T20261210-270381-autopilot-follows-hub-pins.md): Member-repo autopilot follows hub pins
- [T20261210-153806](T20261210-153806-hud-limit-row-and-drop-stats.md): HUD limit row (runout, reset) and drop old stats and next-loop info
- [T20261210-465446](T20261210-465446-todo-sweep-orders-by-depends-on.md): /todo sweep orders queue.md from depends_on
- [T20261210-233012](T20261210-233012-persona-line-flaky-tests.md): Persona docs PR, one line on flaky tests
- [T20261210-423026](T20261210-423026-meeting-agendas-short-topic-level.md): Meeting agenda rule (d107), decide where it lives
- [T20261124-363815](T20261124-363815-hud-limit-cell-gap-coloring.md): HUD limit cell colored by the gap to runout
- [T20261124-607534](T20261124-607534-retro-distill-pipeline-enforced-by.md): Retro distill pipeline: decisions to persona to skill to script
- [T20261211-147747](T20261211-147747-support-p2-owner-decisions-q1-q2-q4-q5-q6-q11.md): owner decisions for support P2 reporter (Q1, Q2, Q4, Q5, Q6, Q11)
- [T20261211-255564](T20261211-255564-worktree-lifecycle-convention-and-sweep.md): Worktree lifecycle convention and stale-worktree sweep
- [T20261211-135837](T20261211-135837-dispatcher-lesson-capture-trigger.md): Dispatcher lesson capture trigger and promote step
- [T20261211-124446](T20261211-124446-shared-standing-rules-file-for-job-briefs.md): Shared standing-rules file for job briefs
- [T20261211-251553](T20261211-251553-memory-lint-caps-and-verify-by.md): Memory lint: size caps and verify-by dates
- [T20261211-419771](T20261211-419771-cross-machine-memory-sharing-owner-decision.md): Cross-machine memory sharing: owner decision
- [T20261211-106051](T20261211-106051-gh-sh-ignores-repo-flag-picks-account-from-cwd.md): gh.sh ignores -R/--repo/GH_REPO
- [T20261211-329948](T20261211-329948-git-wrapper-and-shim-bypass-cases.md): git wrapper and shim bypass cases
- [T20261211-332871](T20261211-332871-hud-ts-tests-fix-stale-failures-and-ci.md): HUD TS tests: fix 2 stale failures and run `claude plugin test .` in CI
- [T20261211-599533](T20261211-599533-session-registry.md): Session registry: _session/session.sh and hook entries
- [T20261211-186336](T20261211-186336-ledger-scoping-and-reconcile-safety.md): Ledger scoping (schema 5) and reconcile safety
- [T20261211-246068](T20261211-246068-reply-and-thread-filters.md): reply and thread filters: --repo, --all, footer, thread default in scope
- [T20261211-135660](T20261211-135660-bus-multi-session-per-profile.md): bus: support several live sessions on one profile (per-session address)
- [T20261211-369114](T20261211-369114-hud-session-view.md): HUD session view: label chip, per-session jobs cell, +N other sessions
- [T20261211-777743](T20261211-777743-ledger-scope-migrate.md): Ledger scope-migrate: backfill repo on legacy rows
- [T20261211-336874](T20261211-336874-small-session-scoping-fixes.md): Small scoping fixes: idle wake, rule-book stamp, alerts duty owner, persona and terms locks
- [T20261211-307689](T20261211-307689-profile-supports-multiple-concurrent-sessions.md): Profile supports multiple concurrent Claude Code sessions (session registry; ledger, bus, HUD scoping)
- [T20261211-156876](T20261211-156876-drive-claim-pr-script.md): drive claim-pr.sh: claim branch, release-others, acquire, status-preserve
- [T20261211-134169](T20261211-134169-address-pr-pr-sync-and-approve-trigger.md): address-pr: pr-sync.sh (§1.5 status and PR ref) and approve trigger decision
- [T20261211-179014](T20261211-179014-ipm-skill-prose-to-scripts.md): ipm: survey (8 bash fences, 0 scripts) and first script
- [T20261211-274104](T20261211-274104-ccxp-retro-skill-prose-to-scripts.md): ccxp and retro: survey (17 and 14 bash fences) and first script
- [T20261211-240463](T20261211-240463-inbox-clean-date-windows.md): inbox-clean window walk emits calendar dates
- [T20261211-503774](T20261211-503774-drop-legacy-needs-reader.md): drop the legacy needs: reader one release after the merge
