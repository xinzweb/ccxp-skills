# TODO Queue

Ordered priority queue. Top = highest priority. One line per task, kept in
sync with `dev/TODO/` by `/todo sweep` (adds missing, strikes closed/parked).
Reordered by `/stage` (append to the end if missing) and `/top` (move to the
front). It's a plain list — hand-editing the order is a fully valid way to
reprioritize.

- [T20261226-801731](T20261226-801731-fixed-sleeps-in-tests.md): Replace the fixed sleeps in the tests with waits for a condition
- [T20261224-145829](T20261224-145829-local-reading-scout-and-supervision.md): Local reading for the tools: map, reading list before a job, pilot, supervision
- [T20261215-241086](T20261215-241086-verify-ask-rules-under-bypass-and-p-mode.md): Verify native ask rules under bypassPermissions and in an unattended -p run
- [T20261022-287778](T20261022-287778-ccxp-hud-live-ui-smoke.md): ccxp-hud live-UI smoke test (manual)
- [T20261211-286460](T20261211-286460-cloudflare-vendored-skill-policy.md): Cloudflare vendored-skill policy: normalize or mark `upstream:`
- [T20261010-762961](T20261010-762961-cloudflare-family-router-and-dedupe.md): Cloudflare family: router description, 'not for' lines, drop duplicated references
- [T20260928-101526](T20260928-101526-fix-skill-review-2026-09-28-findings.md): Fix the 2026-09-28 skill-review findings (bugs → script paths → concision)
- [T20261001-319589](T20261001-319589-replace-slack-mcp-with-bot-token-webapi.md): Retire MCP-based Slack access for ccxp automation — move to a bot-token Web API
- [T20261008-636871](T20261008-636871-auto-bump-plugin-version.md): Auto-bump plugin.json version on release
- [T20261012-949870](T20261012-949870-support-skill-p2-reporter-dry-run.md): support skill P2: status reporter engine in dry-run (cadence, renderer, marker, tick)
- [T20261012-383399](T20261012-383399-support-skill-p3-live-reporting.md): support skill P3: live reporting (manual-approved one-shot, then scheduled tick on one real task)
- [T20261012-278418](T20261012-278418-support-skill-p4-ci-enforcement-and-tuning.md): support skill P4: CI enforcement of the regression-commit rule and cadence tuning
- [T20261020-131330](T20261020-131330-customer-support-skill-automate-full-support-issue-lifecycle.md): customer-support skill: automate the full lifecycle of a support issue (triage -> deliver)
- [T20261021-164802](T20261021-164802-review-and-redesign-gh-git-wrappers.md): Review and redesign the gh/git wrappers (bash review + separate-repo Go redesign for per-repo account switching)
- [T20261211-147747](T20261211-147747-support-p2-owner-decisions-q1-q2-q4-q5-q6-q11.md): owner decisions for support P2 reporter (Q1, Q2, Q4, Q5, Q6, Q11)
- [T20261211-419771](T20261211-419771-cross-machine-memory-sharing-owner-decision.md): Cross-machine memory sharing: owner decision
- [T20261215-410663](T20261215-410663-bus-request-lifecycle-design.md): Bus request lifecycle (design only)
- [T20261216-353529](T20261216-353529-meeting-secretary-zoom-design.md): Meeting secretary for Zoom sessions (design only)
- [T20261218-284476](T20261218-284476-fix-missed-check-gap-red-nightlies-found-late.md): Fix the missed-check gap (red nightlies found about 11 hours late)
- [T20261227-239504](T20261227-239504-bell-question-rule-corner-cases.md): Corner cases of the terminal bell's question rule
- [T20261221-316289](T20261221-316289-remove-project-board-mirror.md): Remove the GitHub Project board mirror and the `project-pat` board path
- [T20261231-146364](T20261231-146364-small-faults-found-while-working-30-and-31-december.md): Small faults found while working on 30 and 31 December
- [T20261231-959746](T20261231-959746-a-run-deletes-posts-or-merges-what-nobody-asked-for.md): A run deletes, posts or merges what nobody asked for
- [T20261231-283962](T20261231-283962-bus-notes-queued-jobs-ledger-rows-and-owner-orders-can-be-lo.md): Bus notes, queued jobs, ledger rows and owner orders can be lost
- [T20261231-891167](T20261231-891167-claims-are-lost-refused-or-released-by-the-skills-themselves.md): Claims are lost, refused or released by the skills themselves
- [T20261231-208674](T20261231-208674-skill-steps-leave-their-changes-uncommitted-or-in-the-user-s.md): Skill steps leave their changes uncommitted or in the user's clone
- [T20261231-262543](T20261231-262543-pr-land-pr-address-and-the-support-gate-cannot-get-through-a.md): /pr land, /pr address and the support gate cannot get through as written
- [T20261231-387256](T20261231-387256-jobs-routines-and-autopilot-cannot-do-or-record-what-they-ar.md): Jobs, routines and autopilot cannot do or record what they are told
- [T20261231-174562](T20261231-174562-task-files-written-by-skills-fail-the-lint-duplicate-or-lose.md): Task files written by skills fail the lint, duplicate, or lose links
- [T20261231-115790](T20261231-115790-scripts-fail-on-stock-macos.md): Scripts fail on stock macOS
- [T20261231-354631](T20261231-354631-status-probe-and-triage-tools-report-a-wrong-result-as-fact.md): Status, probe and triage tools report a wrong result as fact
- [T20270101-290825](T20270101-290825-wait-pr-settles-wrongly-on-a-stuck-or-partly-registered-chec.md): wait-pr.sh settles wrongly on a stuck or a partly registered check
- [T20270101-410462](T20270101-410462-the-standup-journal-file-fails-markdown-lint.md): The standup journal file fails markdown lint
- [T20270101-218383](T20270101-218383-retro-stale-prs-misses-a-pr-merged-before-the-retro.md): The retro's Stale PRs count misses a PR merged before the retro
- [T20270101-188431](T20270101-188431-pr-gate-cannot-see-a-task-that-the-pr-itself-closes.md): The PR gate cannot see a task that the PR itself closes
- [T20270101-368949](T20270101-368949-ipm-cut-writes-the-same-heading-once-per-cut-task.md): ipm-cut.sh writes the same heading once per cut task
- [T20270101-343739](T20270101-343739-hud-day-says-unlimited.md): The usage row says DAY unlimited on a plan with no five-hour limit
- [T20270101-109628](T20270101-109628-claim-prs-merge-on-a-scripts-proof.md): claim and release PRs merge on a script's proof
- [T20270101-358852](T20270101-358852-bell-quiet-hours-one-a-minute.md): Bell quiet at night and once a minute
