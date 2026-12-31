# TODO Queue

Ordered priority queue. Top = highest priority. One line per task, kept in
sync with `dev/TODO/` by `/todo sweep` (adds missing, strikes closed/parked).
Reordered by `/stage` (append to the end if missing) and `/top` (move to the
front). It's a plain list — hand-editing the order is a fully valid way to
reprioritize.

- [T20261230-965472](T20261230-965472-cleanup-paths-delete-work-that-was-never-pushed-or-keep-merg.md): Cleanup paths delete work that was never pushed, or keep merged branches
- [T20261230-380895](T20261230-380895-commits-and-rebases-carry-content-the-user-did-not-mean-to-s.md): Commits and rebases carry content the user did not mean to send
- [T20261230-292643](T20261230-292643-skills-act-on-what-the-owner-did-not-order-release-re-runs-a.md): Skills act on what the owner did not order: release re-runs and any channel member's reply
- [T20261230-383356](T20261230-383356-repo-conventions-can-remove-or-weaken-branch-protection-by-i.md): /repo conventions can remove or weaken branch protection by itself
- [T20261230-308644](T20261230-308644-the-task-to-issue-mirror-can-close-a-person-s-issue-or-dupli.md): The task-to-issue mirror can close a person's issue or duplicate every issue
- [T20261230-296451](T20261230-296451-turnstile-spin-validation-can-never-pass-and-the-widget-secr.md): turnstile-spin: validation can never pass and the widget secret is printed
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
- [T20261218-272044](T20261218-272044-autopilot-started-from-hub-follows-the-hub.md): Design how autopilot started from the hub repo follows the HUB
- [T20261218-198333](T20261218-198333-hub-pins-all-mode.md): `hub-pins.sh --all`: every member's pins in pin order
- [T20261218-423806](T20261218-423806-autopilot-qualified-task-ids.md): Autopilot state commands accept qualified ids `owner/repo:T<id>`
- [T20261218-419896](T20261218-419896-autopilot-member-sync-and-clones.md): Autopilot members: discovery, `member-sync`, namespaced clones, failure isolation
- [T20261218-280305](T20261218-280305-autopilot-next-visit-walks-member-pins.md): `next-visit` walks pins across members (`hub_walk=pins`)
- [T20261218-364467](T20261218-364467-autopilot-member-caps-and-slots.md): Per-member caps and slots, global caps shared
- [T20261218-218958](T20261218-218958-autopilot-member-tier-walk.md): Tier walk of unpinned member tasks (`hub_walk=all`)
- [T20261218-386037](T20261218-386037-autopilot-member-report-off-hud.md): `off`, final report, `report` and HUD across member clones
- [T20261218-275649](T20261218-275649-autopilot-hub-walk-docs-and-prompt.md): Docs, dispatcher prose and dispatch prompt for the hub walk
- [T20261227-239504](T20261227-239504-bell-question-rule-corner-cases.md): Corner cases of the terminal bell's question rule
- [T20261221-316289](T20261221-316289-remove-project-board-mirror.md): Remove the GitHub Project board mirror and the `project-pat` board path
- [T20261230-204727](T20261230-204727-checks-report-a-pass-they-never-established.md): Checks report a pass they never established
- [T20261230-160769](T20261230-160769-claiming-moving-and-finishing-tasks-fails-as-written-in-work.md): Claiming, moving and finishing tasks fails as written in worktrees and on takeover
- [T20261230-407320](T20261230-407320-secrets-and-risky-commands-slip-past-the-guards-and-some-ski.md): Secrets and risky commands slip past the guards, and some skills print secrets
- [T20261230-148815](T20261230-148815-gaps-in-check-skills-before-it-runs-by-itself-each-quarter.md): Gaps in /check skills before it runs by itself each quarter
- [T20261230-418512](T20261230-418512-dispatching-a-job-quoted-words-run-in-the-shell-push-rights.md): Dispatching a job: quoted words run in the shell, push rights and the ledger path are lost
- [T20261230-172672](T20261230-172672-writes-overwrite-the-user-s-own-files-without-asking-or-a-co.md): Writes overwrite the user's own files without asking or a copy
