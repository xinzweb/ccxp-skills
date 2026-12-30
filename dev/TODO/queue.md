# TODO Queue

Ordered priority queue. Top = highest priority. One line per task, kept in
sync with `dev/TODO/` by `/todo sweep` (adds missing, strikes closed/parked).
Reordered by `/stage` (append to the end if missing) and `/top` (move to the
front). It's a plain list — hand-editing the order is a fully valid way to
reprioritize.

- [T20261226-801731](T20261226-801731-fixed-sleeps-in-tests.md): Replace the fixed sleeps in the tests with waits for a condition
- [T20261224-145829](T20261224-145829-local-reading-scout-and-supervision.md): Local reading for the tools: map, reading list before a job, pilot, supervision
- [T20261218-316573](T20261218-316573-tests-clone-lock-stale-race-instrument.md): tests workflow: clone_lock.bats stale-lock race failed once, cause unproven, add failure instrumentation
- [T20261218-257146](T20261218-257146-autopilot-verify-before-record.md): Autopilot verifies each cycle before `record`
- [T20261218-660507](T20261218-660507-delivery-verifier-subagent.md): Independent verifier subagent, GREEN usage mode only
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
- [T20260829-362863](T20260829-362863-solo-to-team-mode-conversion-checklist.md): Write the solo-mode → team-mode conversion checklist for any ccxp repo
- [T20261020-131330](T20261020-131330-customer-support-skill-automate-full-support-issue-lifecycle.md): customer-support skill: automate the full lifecycle of a support issue (triage -> deliver)
- [T20261021-164802](T20261021-164802-review-and-redesign-gh-git-wrappers.md): Review and redesign the gh/git wrappers (bash review + separate-repo Go redesign for per-repo account switching)
- [T20261211-147747](T20261211-147747-support-p2-owner-decisions-q1-q2-q4-q5-q6-q11.md): owner decisions for support P2 reporter (Q1, Q2, Q4, Q5, Q6, Q11)
- [T20261211-419771](T20261211-419771-cross-machine-memory-sharing-owner-decision.md): Cross-machine memory sharing: owner decision
- [T20261211-203779](T20261211-203779-session-brief-hook-for-persona.md): Wire the session-brief SessionStart hook and shrink two persona sections
- [T20261215-410663](T20261215-410663-bus-request-lifecycle-design.md): Bus request lifecycle (design only)
- [T20261216-360417](T20261216-360417-explicit-repo-decides-worktree-and-branch-target.md): An explicit `--repo` decides where /task new, stage, claim and release put the worktree and branch
- [T20261216-857937](T20261216-857937-claimed-session-breaks-pinned-task-lint.md): `claimed_session` in the claim breaks a consumer's pinned task lint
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
- [T20261218-839823](T20261218-839823-ci-failure-job-post-merge-manual-run-confirms-green.md): CI-failure job: after the fix merges, dispatch the affected workflow manually and confirm green
- [T20261218-383160](T20261218-383160-tests-spawn-sleeper-remaining-bg-sleep-sites.md): tests: move the remaining background sleep sites to spawn_sleeper
- [T20261219-160174](T20261219-160174-ccxp-agent-full-file-references.md): ccxp-agent shows full file references (URL if pushed, absolute path if local)
- [T20261220-420671](T20261220-420671-versioning-scheme-doc-and-guidelines-pointer.md): Versioning scheme as its own doc, guidelines.md refers to it
- [T20261220-263280](T20261220-263280-repo-sync-auto-sync-default-on.md): Auto-sync on by default
- [T20261220-303744](T20261220-303744-secret-guard-pat-false-positive-and-heredoc-gap.md): Secret guard: stop flagging `pat`, check heredoc scripts, brief the no-workaround rule
- [T20261226-712038](T20261226-712038-route-job-classes-by-script.md): Routing to the local lane decided by script
- [T20261226-121247](T20261226-121247-local-first-pass-in-job-briefs.md): First pass local inside every job brief
- [T20261227-239504](T20261227-239504-bell-question-rule-corner-cases.md): Corner cases of the terminal bell's question rule
- [T20261229-272826](T20261229-272826-hud-usage-refuses-a-drop.md): Fix stale HUD usage: a week set back within the same reset time is refused
- [T20261230-420751](T20261230-420751-local-lane-json-note-and-memory-by-sum.md): Local lane: keep a right answer, judge memory by the sum
- [T20261230-129241](T20261230-129241-dispatch-command-and-hidden-checks.md): One dispatch command, and hidden checks a job does not see
- [T20261230-324379](T20261230-324379-queue-link-day-claim-faults.md): queue rows, task links, the standup day and the claim judgment
- [T20261230-617903](T20261230-617903-quarterly-self-check.md): Quarterly self-check: `/check skills` and `once_per: quarter`
- [T20261230-413311](T20261230-413311-hud-local-row-without-why.md): HUD LOCAL row without the causes
