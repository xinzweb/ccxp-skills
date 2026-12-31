# Skill self-check, 2026-12-30

First full run of `/check skills`, on `f95e4da8`: 18 batches, 19 reviewers, 7 checkers. Nothing was mended.

## Counts

- Found 307; proven severe or medium 145 (7 severe, 138 medium); low 158; dropped 4
- Some proven findings are one fault seen twice; a task names both places
- Tasks filed 12; lines added to open tasks 2; causes proven but not filed 11 (the cap is 12)

## Before the release

- No severe finding sits in a file changed since `ccxp-skills--v10.14.0`: all 7 severe ones are already in 10.14.0
- Proven medium faults that are new since the tag (checked with `git blame` or by the reviewer)
  - `agent-pairing/routines.examples.yml:34`: The skills-quarterly example lacks scope: any while its comment offers the machine-local profile file as a home. Copied there, each repo gets its own marker, so the multi-million-token self-check runs once per repo per quarter instead of once.
  - `check/scripts/skills_check.py:34`: The 'full review of the whole plugin' never gives the Go gh shim (_gh/go, about 1370 lines, the code that picks the account a gh call uses), hud/web/index.html or hooks/ask-skills.txt to any reviewer, and nothing in the report says they were left out.
  - `agent-pairing/assets/ccxp-agent.md:26`: The persona says to set L 'as in HUD job ledger' and calls bash "$L" throughout (session-start reconcile, decisions, authorization list, reply tail), but the change removed the only line that defined L. Neither that section nor hud-ledger.md now says where ledger.sh is (consent.md:8 points to hud-ledger.md too), so the dispatcher has to guess or search for it.
  - `agent-pairing/assets/ccxp-agent.md:86`: A detached job started as the persona describes cannot push, open or merge a PR even though the owner authorized it: dispatch.sh writes the 'allow:' lines that job-launch.sh reads only when --allow is passed, and neither the persona's option list nor any doc beside it mentions --allow. consent.md and bg-jobs.md still tell the dispatcher to add 'allow:' lines, but the brief is now generated.
  - `agent-pairing/assets/ccxp-agent.md:78`: The persona's dispatch command puts the owner's quoted words into a double-quoted shell argument (--authz "<user's words>"). Words that hold a backtick span or $(...), common when someone quotes a command ('do not `git push` to main'), are run by the dispatcher's shell instead of being quoted, and the brief gets altered authorization text. A double quote in the words breaks the command.
  - `task/verbs/sweep.md:63`: Reviving a parked task as written puts a queue row on main without its file: the new text asks for the git mv and the queue row in one commit via '/task stage', but stage commits only queue.md (the staged rename is not 'untracked'), leaving the move uncommitted. In stage's own worktree the revived file does not exist at all.
  - `_session/task_claim.sh:908`: Plain acquire now takes over a stale claim, so the claim script can build a takeover claim PR that the PR gate cannot merge. The script also runs release-others and commits both task files; the gate admits a takeover only when the PR changes exactly one file, so it answers 'owned by another session' (exit 21) and the drive run cannot get past its claim PR. The same refusal applies when the Design status is passed for a task whose status on main was In Progress. Before the change the script stopped at the refused acquire.
  - `lifecycle.md:93`: lifecycle.md says another claimant's claim can be taken only by hand with --force and the owner's words. A plain `acquire` now takes over a reclaimable claim, so an agent or user relying on lifecycle.md believes a claim is safer than it is.
- Worth mending before the release: the two dispatch faults in `agent-pairing/assets/ccxp-agent.md` (lines 78 and 86) and the takeover claim PR that the gate cannot merge (`_session/task_claim.sh:908`)

## Tasks

| Task | Severity | Findings | Cause |
|---|---|---:|---|
| T20261230-965472 | severe | 12 | Cleanup paths delete work that was never pushed, or keep merged branches |
| T20261230-380895 | severe | 8 | Commits and rebases carry content the user did not mean to send |
| T20261230-292643 | severe | 4 | Skills act on what the owner did not order: release re-runs and any channel member's reply |
| T20261230-383356 | severe | 3 | /repo conventions can remove or weaken branch protection by itself |
| T20261230-296451 | severe | 3 | turnstile-spin: validation can never pass and the widget secret is printed |
| T20261230-308644 | severe | 2 | The task-to-issue mirror can close a person's issue or duplicate every issue |
| T20261230-204727 | medium | 21 | Checks report a pass they never established |
| T20261230-160769 | medium | 16 | Claiming, moving and finishing tasks fails as written in worktrees and on takeover |
| T20261230-407320 | medium | 13 | Secrets and risky commands slip past the guards, and some skills print secrets |
| T20261230-148815 | medium | 13 | Gaps in /check skills before it runs by itself each quarter |
| T20261230-418512 | medium | 12 | Dispatching a job: quoted words run in the shell, push rights and the ledger path are lost |
| T20261230-172672 | medium | 10 | Writes overwrite the user's own files without asking or a copy |

## Compared with 2026-09-28

- That review left no machine-readable record, so every other finding here counts as new
- Its fix-first and cross-cutting items: 13 mended, 4 still open
  - Still open: cross-cutting: paraphrasing other skills goes stale; cross-cutting: logic duplicated in prose; cross-cutting: company residue; cross-cutting: skill-conventions not self-sufficient
- Static score, 37 skills in both: mean 85.5 to 91.1; 30 rose; fell: skill-conventions 99 to 97

## Proven, not filed

### Task files and task creation break in edge cases

- `task/verbs/migrate.md:46` (medium): Migrating a task that depends on a task staying behind loses the dependency: only tasks depending on it are checked. In the target repo the next '/task sweep' removes the depends_on entry without asking and strikes it as 'Resolved', although the blocker is still open, so the task can be auto-picked.
- `_taskid/epic-links.sh:126` (medium): Adding the first member to an epic that has no member line yet fails with no message and writes nothing (/task new runs this when a task names an epic).
- `_taskid/epic-links.sh:126` (medium): Adding the first task to an epic that has no member lines fails with exit 1 and no message. new.md says a non-zero exit means the epic file does not exist, so the user is told the epic is missing and the task is not linked.
- `retro/SKILL.md:340` (medium): Retro action items are to be written as legacy bullet metadata (and with the retired Blocks field) instead of YAML frontmatter. Such files fail the task lint, so the PR goes red; the schedule stamp two steps later silently does nothing; and velocity skips them because it reads frontmatter estimation only.
- `rca/SKILL.md:147` (medium): The task file is written by hand with only 'the RCA findings': no frontmatter, status, estimation or title rule. Such a file fails the task lint on the queue PR. The caller doc claims this step follows the /task new procedure, which it does not mention.
- `ipm/SKILL.md:91` (medium): IPM is told that /task stage adds each nomination and its rationale to this week's stub under Candidates. /task stage only edits queue.md (a new task goes to the bottom), so tasks staged for the iteration never reach the IPM candidate pool through the stub and their reasons are not recorded.
- `ipm/SKILL.md:119` (medium): IPM step 3.4 claims each grilled candidate with claim-pr.sh, which always releases every other claim of the same clone. Only the last candidate stays claimed, so the earlier ones are pickable by another session (the thing the step says it prevents), and claimed in-progress carry-overs lose their claim, go back to Open and vanish from ipm-carry.sh.

### Status, triage and measuring tools report wrong results

- `hud/scripts/hud-trend.sh:147` (medium): With `issues.ghConfigDir` written as `~/...` (a documented form), the issues cell works but the weekly TREND Support row runs `gh` with the literal, unexpanded `~/...` as its config directory, which does not exist, so `gh` does not use the chosen account and the row is missing or wrong.
- `nightly-rca/scripts/nightly-rca.sh:43` (medium): A run that is still waiting to start is never classified 'queued': with no job started, start time falls back to the creation time, queue_min is 0, so it reads 'running' and, after 6 hours, 'hung' - the exact long-queue case the verdict was added to tell apart from a hang.
- `quality-probe/scripts/probe.sh:463` (medium): The quality probe reports false regressions, which then force an explanation line before a task can close. It compares this task's touched files with the previous task's (different files), so file_loc and max_fn_lines rise whenever the files are larger; secrets and dup_pct are measured over the whole repository although check probe says each probe measures touched files only.
- `quality-probe/scripts/probe.sh:463` (medium): The delta compares this task's touched files with the last record, which is another task's files. Lines of code or function size going up then counts as a 'regression', so ordinary tasks get warnings and the close check fails until someone writes an explanation for nothing.
- `help-net/scripts/probe.sh:75` (medium): The list of Google address ranges is incomplete, so a normal DNS answer is reported as possible poisoning, and /net help can then diagnose a poisoned or broken resolver on a healthy network.
- `biz-review/scripts/biz-review.sh:13` (medium): python3 -I hides per-user packages, so PyYAML installed as the README says (pip install pyyaml, a per-user install on the system Python) is not found. Without yq, /biz review then says the config does not parse, although the config is fine.
- `distill/scripts/persona-review.sh:238` (medium): Without --repo the script reads tasks and origin/main from the plugin's own directory. /distill and /retro run it without --repo, so tasks already open in the working repo are proposed again (duplicates filed), and in an installed copy, which is not a git repo, retire-enforced can never retire a file target.

### The /ccxp loop and the retro do not finish what they describe

- `ccxp/SKILL.md:175` (medium): No step drains open PRs, yet the skill says Phase 0 does. The cheap-hold input 'drainable PR' is defined as the result of a /pr address run that Phase 0 never makes, and the attention list drops every PR not flagged because 'Phase 0 will drain them'. Unmerged PRs are neither worked nor listed, and the agent has to invent the --drainable count.
- `ccxp/SKILL.md:212` (medium): In cron mode the cheap hold almost never fires when the backlog has any workable task: the gate requires zero clean /task next legs, and a non-zero count means run the full standup 'and do the work', but cron mode is forbidden to do the work. Each such hourly tick pays a full standup and a doc PR (the skill prices a standup at about 6-14 dollars) for no progress, which is what the gate was meant to prevent.
- `ccxp/SKILL.md:516` (medium): With the hourly cron the skill describes, the Friday retro runs again on every Friday tick that starts a session: Phase 2b is gated only on the weekday, and the cheap hold is switched off on Friday. Repeated full retros can file duplicate action items, post repeated summaries and open repeated PRs.
- `retro/SKILL.md:78` (medium): The memory review hard-codes ~/.claude and matches project folders by substring of the repo name. Under a non-default profile (CLAUDE_CONFIG_DIR) it misses the real memory and works on another profile's; for a short repo name it pulls in unrelated projects' memories, which the next step says to delete immediately when judged stale, even in an unattended run.
- `retro/SKILL.md:458` (medium): No step commits, pushes or opens a PR for the retro report, the action-item tasks, velocity.json or the chore updates. Other steps refer to 'this retro's own PR', but Phase 5 only says to create the file, so an unattended run in a worktree ends with everything uncommitted (or, after the journal sweep, uncommitted on the sweep branch) and the next retro cannot find the prior report.
- `retro/scripts/stale-escalations.sh:58` (medium): Rule A checks PR number N in whatever repo the retro runs in, but a '<task>-pr<N>' thread carries no repo. For a cross-repo task the PR is in the target repo, so a long-merged PR with the same number in this repo marks a still-pending owner escalation resolved; it leaves the blockers list and is pruned after 7 days.

### Scripts that fail on stock macOS

- `ccxp/scripts/epic-status.sh:294` (medium): On a Mac with only the stock bash 3.2 the epic rollup dies instead of degrading: it uses associative arrays and mapfile. Step 1.3c calls it directly and promises it never blocks; the standup shows epics as unavailable. Other scripts in the suite are kept bash 3.2 safe.
- `verify-site/scripts/check-a11y.sh:10` (medium): On stock macOS bash 3.2 the accessibility and responsive checks cannot run (mapfile) and the first-run install fails on an empty array under set -u.
- `_docs/doc-impact.sh:87` (medium): On stock macOS bash 3.2 the script cannot use its associative array. When docs are stale it prints only shell errors, no list, and exits 1, so the doc-consistency step of /drive and /pr address fails. The rest of the plugin keeps to bash 3.2.
- `eta/scripts/eta.sh:197` (medium): /eta uses GNU-only 'date -d' for both reading the claim time and printing the finish time. On macOS without GNU coreutils it fails for every claimed task ('could not parse start time'). The repo already has a portable date helper (_date/date.sh).
- `labrun-rca/scripts/labrun.sh:232` (medium): On macOS the system sed does not know \b, so '0 failed' / 'no failures' is not removed and counts as a failure word. A recovery message is classed as a failure alert, and /ci alert then acks and posts an RCA in its Slack thread.

### /rca leaves its records uncommitted or duplicated

- `rca/SKILL.md:150` (medium): The scheduled: stamp is applied after /task top has already committed, merged and left its branch, so it is never committed. On a caller branch other than main the task file is not even in the working tree, and the task stays mapped to no iteration.
- `rca/SKILL.md:173` (medium): The knowledge-base entry in dev/known-failures.md is never committed. A job running in an isolated worktree loses it, so later runs never match it and the 'open task already exists' check never fires.
- `rca/SKILL.md:139` (medium): A CI-failure job ends with two tasks for one failure: /rca files a task and tops it, then the job prompt says to file a task with /task new and top that.
- `rca/SKILL.md:70` (medium): Every new run of a failure that stays Unconfirmed files and tops another instrumentation task, because nothing looks for the earlier one.

### Single faults in migrate, pin, link lint and drive workflow

- `_session/migrate-isolation.sh:56` (medium): The session-isolation migration ships one maintainer's own answers as defaults for every user: some task rows are moved into a personally named slot.
- `pin/scripts/pin.sh:105` (medium): Changing only the note of an existing pin (`pin <ref> --note <text>`) also moves the pin to the last rank, so a rank-1 task silently drops to the bottom in the PR. The skill calls this 'move/re-note' but never says that without --before the pin goes to the end.
- `repo-conventions/scripts/lint_links.py:122` (medium): `--fix` replaces the first occurrence of the target string in the link. When the link text is the path itself, only the text is rewritten, the target stays broken, and the run reports success with exit 0.
- `drive/SKILL.md:314` (medium): The Phase 3.1 Workflow template has a new agent design the change again from a one-line goal and passes only that new design to the implement stage. The design that was written in the task file, reviewed, merged and score-gated in Phase 2 is never given to the implementer, so the code can contradict the approved design. The extra design stage also costs a whole agent for work already done.

### Journal compaction breaks readers of the journal

- `_journal/compact.sh:260` (medium): After compaction, relative links to and from the moved entries are broken, and an open task whose depends_on names an archived task becomes a lint violation ('not found'). The docs PR the skill says to open fails these checks, and the skill has no step to repair them.
- `_journal/compact.sh:256` (medium): Other steps read only the top level of dev/JOURNAL/, so compacting a recent month changes their results: estimation velocity loses the closed points and falls back to the default, and the current weekly plan disappears when its Monday is in the compacted month. Retro metrics read the same top level.
- `_journal/compact.sh:260` (medium): After compaction, closed tasks moved to dev/JOURNAL/archive/<month>/ are no longer found by readers that look only at the top of dev/JOURNAL: /drive on such an id reports a cross-repo task (clone it) instead of closed, and the velocity computation no longer counts them.

### md-to-pdf and patent translation alter the document

- `md-to-pdf/SKILL.md:183` (medium): Images referenced by relative path are missing from the PDF. The HTML is written to /tmp and weasyprint resolves relative paths against the HTML file's folder, not the working directory the step sets.
- `md-to-pdf/SKILL.md:41` (medium): The preprocessing turns curly quotes into straight ones, which changes Chinese text: pandoc then re-curls them and an opening quote after a Chinese character comes out as a closing quote.
- `translate-patent/scripts/postprocess.py:74` (medium): Figure renumbering of the English file matches only 'Figure <n>', not 'Figures 1 and 2' (or the second number of a range). Those references keep their old numbers while captions and singular references move up by one. The /check docs step runs afterwards but findings are only reported.

### Gates block legitimate work

- `_support/gate-pr.sh:27` (medium): The support merge gate blocks a support PR for ever in a clone that already ran it once, as soon as the PR branch is rebased or amended: the fetch into refs/remotes/support-gate/pr-N has no '+', so git rejects the non-fast-forward update and the gate answers 'could not fetch PR head'. /pr address rebases PRs and runs this gate again.
- `gcpr/scripts/gcpr-prep.sh:274` (medium): A change that moves a submodule pointer is always blocked by the secrets check as an unscannable binary, so /pr land cannot land a submodule bump (it is told to leave the blocked path out).
- `repo-conventions/scripts/lint_identifiers.py:247` (medium): `--all` scans every tracked file and only the private-IP check has an exemption (a directory named references), so `/repo conventions check` fails a consumer repo for an ordinary private IP in a compose or infrastructure file. The conventions text says the scan covers only dev/TODO and dev/JOURNAL, and explains why a whole-repo scan was rejected.

### Ledger and bus can lose rows or notes

- `hud/scripts/ledger.sh:319` (medium): One field of the wrong type anywhere in an otherwise valid ledger file (for example a thread's task link written as a string) makes the whole ledger read as empty, and the next write replaces the file: Next items, running rows and counters are lost, with no backup and no warning. The decisions file is guarded against this; the ledger is not.
- `_bus/bus.sh:1123` (medium): A bus note can be lost for good. bus_take_prepare saves the note id in the cursor's recent_ids (old offset) before the note is printed. If the watcher gets a signal while preparing (the branch that says it leaves the note unread), or a delivery hook is killed before printing, the next delivery reads the note again, takes it for a duplicate and skips it silently. The window is narrow (the time of a few jq calls).

### Autopilot report and job rows are wrong

- `autopilot/scripts/autopilot-state.sh:1502` (medium): The report on /autopilot off (and the Done list of /autopilot status) says no tasks were merged although they were. `done` reads the git log of the target clone, which the loop never pulls, not the freshly pulled dispatch clone that Phase 0.1 passes in AUTOPILOT_REPO_ROOT.
- `autopilot/SKILL.md:98` (medium): No autopilot step ever finishes the job-ledger row it starts for a cycle. Finished cycles stay listed as running in the HUD, and a ccxp-agent session's resume check treats such a row as a dead job and starts another cycle for it.

## Low findings (131, not checked unless noted)

- `1password-env-setup/scripts/1password-env-setup.sh:51`: When .env.tpl is missing, the error sends the user to a task in a private hub repo for the reference format, which a plugin user cannot open; the verb file says to design your own and links the public 1Password docs.
- `1password-env-setup/scripts/1password-env-setup.sh:100`: Setup writes a secrets-bearing .env (and hash files) into the repo without checking that they are git-ignored, so a later 'git add -A' can commit the secrets.
- `README.md:141`: The skill table says `ccxp` runs the Monday IPM; ccxp itself says it never does, so a user expecting it gets no weekly commit.
- `README.md:297`: 'Developing' says SKILL.md edits take effect at once in every consumer repo because it is a real checkout; the install section describes a plugin install whose cache path is version-pinned, where edits to a checkout change nothing until an update.
- `_date/date.sh:118`: On macOS `date.sh local-day` accepts an impossible instant such as 31 February and answers with a different day and exit 0, although the script and its README say impossible dates exit 2.
- `_docs/lint-docs.sh:107`: The offline fallback ends a list at any fenced block, even one indented inside a list item, so a valid list with a code example in an item is reported as an MD032 violation.
- `_docs/lint-docs.sh:155`: In the offline fallback a path that does not exist (a typo, or a glob that matched nothing) is skipped silently and the lint reports clean, although exit 2 is documented for bad input.
- `_gh/ci-triage.sh:137`: A failing gh call (bad login, wrong repo, no access) is discarded: the script prints that the run 'may not have failed' and 'no failed-step log available' and exits 0, so /rca sees an empty result instead of the real error.
- `_journal/compact.sh:265`: A real (not dry) run prints nothing, so the skill step that says to review the printed summary of files archived and digest path cannot be followed.
- `_journal/compact.sh:265`: The digest is written without a final newline, which a markdown lint on the compaction PR rejects (MD047).
- `_session/lint_probe.sh:1`: no test names this script
- `_slack/webapi.sh:175`: find-by-text with no bot token returns an empty list and success, so a caller reads 'no such message', although the README says every function fails closed without a token.
- `_support/check-regression-commit.sh:64`: A support commit that touches a file with a non-ASCII name is judged wrongly: git quotes the name, so a docs file no longer ends in .md and counts as source, and the merge is blocked.
- `_taskid/remote.sh:1`: no test names this script
- `actions/lint-tasks/action.yml:27`: On a shallow checkout (the checkout action's default) the lint gate passes without linting the changed task files: the diff error is swallowed.
- `actions/sync-tasks/sync.py:1101`: Without a Project token, reconcile does nothing and backfill repairs no open/closed state or stale body links, although that repair needs only issue rights: a close missed by a failed sync stays open.
- `address-pr/scripts/auto-pick.sh:60`: Auto-pick reports 'no open PR to address' when listing PRs failed, and with more than 30 open PRs it never sees the oldest ones (gh's default limit returns the newest 30 before the oldest-first sort).
- `address-pr/scripts/has-lgtm.sh:43`: An LGTM can count for a commit the author had not seen: the 'pushed at' time is the commit's creation time (a plain push leaves no timeline event), so a commit made before the LGTM but pushed after it still gets the bot approval path.
- `address-pr/scripts/merge.sh:113`: merge.sh without --match-head re-runs the ownership gate for our own PR but ignores its 'owned by another session' answer (exit 21): it merges anyway. A claim takeover or other diff-dependent PR that no longer qualifies (holder live again, extra commits pushed) reads exit 21 with admitted=gh-user, so the pin requirement is bypassed too and another session's claim or task is merged over.
- `address-pr/scripts/pre-merge-check.sh:151`: The gate still carries a Copilot-review requirement keyed on commit pushedDate, although the verb says 'No external bot'. Where pushedDate is set, every PR without a Copilot review is BLOCKED; where it is null, the check does nothing yet prints 'All comments resolved (Copilot Coding Agent)' for a review that never happened.
- `agent-pairing/assets/ccxp-agent.md:200`: Contradiction in the persona: judging a result needs saving the report to a file and running verify-delivery.sh, but line 20 says never to write inline, gives a closed list of allowed Bash writes that holds neither, and the persona has no Write tool. A dispatcher that keeps line 20 skips the delivery check.
- `agent-pairing/rulebook.md:3`: A team that points the config at its own hand-written rule book, expecting the agent to follow it, has the file replaced by a render of one profile's decision log at the next export, with no backup. Nothing actually reads the file.
- `agent-pairing/scripts/verifier-gate.sh:79`: The verifier prompt is announced as self-contained but its cleanup step holds the literal placeholder <plugin-dir>, so the small verifier agent cannot run the command it is given to remove its clone.
- `autopilot/scripts/autopilot-state.sh:1455`: Run state is kept per profile but the dispatch clone path is not, so two profiles running autopilot on the same repo share one clone, and /autopilot off in one removes the other's working clone.
- `biz/verbs/review.md:45`: The email digest reads at most 15 threads of the label and says nothing when there are more. Overdue threads beyond the cap are never aged, the count is wrong, and the section can show green while replies are overdue.
- `ccxp/SKILL.md:1`: over its cap of 32768 bytes
- `ccxp/SKILL.md:4`: The argument hint offers /ccxp [task-id], but nothing handles a task id: a user who passes one gets a plain standup.
- `ccxp/SKILL.md:145`: The facts file path is kept only in a shell variable and never printed. Shell variables do not survive to the next tool call, so the agent cannot read the file or pass it to the renderer as written; a render run with empty arguments also truncates the day's summary through the redirect.
- `ccxp/SKILL.md:174`: The cheap nightly peek uses '<last-tick>', a time nothing records or explains, and runs gh run list without --limit (20 runs), while the same skill says never to drop below 100 because failures fall off the page; a failure can be missed and the tick held.
- `ccxp/SKILL.md:258`: The standup invokes /rca without --no-post, so /rca posts its report to the channel root, and then step 1.2.2a posts the same RCA in the alert thread (plus the standup message). Every newly classified failure is posted twice. All other callers that own the reply pass --no-post.
- `ccxp/SKILL.md:280`: Steps 1.2.1a and 1.2.2a pass the raw shell variable SLACK_AUTOMATION_ALERTS_CHANNEL_ID to webapi.sh. When the channel is configured only in a .env file (the documented place), the agent's shell has it empty, so the existing RCA is not found and the reply is not posted. The skill's own channel section says to resolve it with ritual-job.sh channel alerts.
- `ccxp/SKILL.md:610`: Large parts of the skill (cron wrapper behaviour, a line number in it, crontab entry, hung-session diagnosis, hourly cadence) describe a dev/daily-ccxp.sh that the plugin does not ship, while the persona's ritual doc says there is no external scheduler. A consumer cannot follow them, and they are loaded on every ritual run.
- `ccxp/scripts/render-standup.sh:139`: The journal summary copies the judgment strings verbatim, and the skill asks for Slack link syntax <url|Tid> in them, so the committed Markdown gets links whose URL ends in '|T...' and do not open.
- `check/verbs/design.md:27`: The design verb does not tell that a support task fails the gate whatever its score (missing or placeholder Repro or Regression test), so a high score with FAIL looks like a contradiction.
- `check/verbs/docs.md:90`: The wall-of-text finding sends the reader to a 'Markdown writing style' section in another repository's engineering-standards.md; the plugin's engineering-standards.md has no such section.
- `check/verbs/docs.md:246`: A caller is told to check the exit code of /check docs (0 no errors, 1 errors) to decide whether to block, but the verb is prompt-run with no script, so there is no exit code to read.
- `ci/verbs/check.md:14`: Nightlies that ended timed_out or startup_failure are never listed, and /ci check reports all nightly runs green.
- `cleanup-branch/scripts/cleanup-branch.sh:62`: /pr cleanup (PR-verified sweep) cannot work in a repo whose default branch is not main, or from a worktree while main is checked out elsewhere, and both are reported as 'likely uncommitted changes'. The prune mode reads the default branch properly.
- `customer-support/scripts/deliver_gate.sh:28`: When a partner download link fails the delivery check, the full URL, entitlement token included, is printed to the terminal and transcript; the URL is also passed to curl on the command line. The sibling scripts mask such URLs and forbid both.
- `drive/SKILL.md:1`: over its cap of 32768 bytes
- `drive/SKILL.md:75`: Phase 1 flips Open to Design in the file before the claim. claim-pr.sh then treats Design as the earlier status and keeps it, so a task whose design PR is skipped lands on main as Design instead of In Progress while it is being implemented.
- `drive/SKILL.md:576`: Phase 7 closes the source issue only for a task with `Source: GitHub issue #N`, but tasks filed from an issue URL carry `source-url:`, so the step's trigger does not match them. The step also has no exception for support tasks, whose issues the support lifecycle reserves for the support team to close; an agent that treats source-url as the source would close one.
- `drive/SKILL.md:603`: The cross-repo close block commits on a new branch and calls gh pr create without ever pushing the branch, so the command fails in a non-interactive shell when run as written.
- `drive/SKILL.md:654`: Two rules conflict after a test fails twice: Phase 3.5 says invoke /diagnose and continue, the Escalation Rules table says send Slack and stop.
- `drive/scripts/claim-pr.sh:85`: A second claim of the same task in the same clone fails while the earlier local claim branch is still there (for example after a release, or a merge that did not delete it). The release script already allows for such a leftover branch; the claim script does not.
- `epic/scripts/epic.sh:285`: /epic refresh E<n> rewrites links in every epic file but reports only the requested one, so other epic files are left modified without the user knowing.
- `eta/scripts/eta.sh:181`: A task that was released and later claimed again by the same clone is timed from its first claim ever, so elapsed time and 'overdue by' include the whole gap.
- `gcpr/scripts/gcpr-prep.sh:243`: The secrets check has no rule for GitLab personal tokens (glpat-), so one written outside a key=value form passes; the RCA reply scrubber in this plugin does know the prefix.
- `gcpr/scripts/sensitivity_check.py:84`: A configured deny-list whose path is wrong or unreadable is treated like no list at all: the check is skipped with exit 0, so names go through.
- `help-net/scripts/probe.sh:162`: vpn.active_services counts VPN services that are enabled, not connected. A configured but disconnected VPN reads as active: /net help can pick 'VPN interference', and the post-trip check for 0 never passes.
- `help-net/scripts/probe.sh:165`: Process names are matched loosely against whole command lines, so the Warp terminal app is reported as a running VPN (vpn.running.warp).
- `hooks/bus-origin-guard.sh:76`: Read-only commands that only mention the bus-origin names are refused as an attempt to fake an owner note: searching the guard or bus.sh for them, or running the repository's own test file tests/bus_origin.bats.
- `hooks/checks-guard.sh:26`: A sub-agent working on code or docs that only mention the acceptance-check names is refused: a commit message, a grep pattern or a Bash heredoc that contains the sealed folder name under state/, or the ledger 'checks read <n>' wording with a number. The refusal tells the job to leave the files alone and go on, so the commit or edit can be dropped.
- `hooks/rm-guard.py:364`: A left shift inside (( )) is read as a heredoc start, so every following line is skipped as heredoc data and a plain rm on the next line is allowed.
- `hooks/secret-guard.py:212`: A prose heredoc (notes, a PR body file) is scanned as a shell script whenever any other part of the same command runs any script or program by path, even one that never touches that file. A note that merely mentions reading .env then gets the whole command refused.
- `hud/README.md:466`: The README's 'only network use' list is wrong: it leaves out the behind/ahead git fetch, the nightly `gh run list` (on by default, against a fixed organisation repo), and the opt-in issues and trend `gh issue list` calls, so a user checking what the HUD sends out is misled.
- `hud/README.md:472`: Users are told plugins cannot register a UserPromptSubmit hook and to add one by hand with a version-numbered plugin path, which has to be re-pointed after every update or the last-input cell goes stale or disappears. The plugin already registers UserPromptSubmit hooks itself.
- `hud/register.tsx:132`: The HUD still writes a heartbeat file per session under state/hud-active/ on its refresh ticks, but the only reader (the old statusline) was retired: the writes do nothing and the files pile up, one per session.
- `hud/register.tsx:414`: When a project's ccxp-hud.json sets `enabled`, `/hud off` (or `on`) writes only the user file, which the project file overrides, and then answers `ccxp-hud on ... Takes effect now.` (or `off`): the command does nothing and does not say why.
- `hud/scripts/last-input-hook.sh:2`: The `lastat` cell is on by default but never appears on a fresh install: the plugin does not register its UserPromptSubmit hook, and the user must add it by hand to settings.json with a path that contains the plugin version, to be re-pointed after every update. The reason the README gives (a plugin cannot register such a hook) is contradicted by the plugin's own hooks.json, which registers several UserPromptSubmit hooks.
- `hud/scripts/ledger.md:201`: The ledger reference says the ccxp-agent ends every reply with a `Ledger: <path>` line; the agent's own instructions say never to end a reply with that footer. An agent that follows the reference adds the line the owner is told will not be there.
- `hud/web/page.js:98`: The web dashboard shows the next free job number under the label 'Next:', which everywhere else in the HUD and ledger means the list of open Next items, so it reads as an item that does not exist.
- `ipm/SKILL.md:83`: IPM step 2 says to run /task next for the top 5 tasks, but /task next lists 3 and has no option for 5.
- `ipm/SKILL.md:135`: Two rules disagree on whether a claimed carry-over may be deferred.
- `ipm/scripts/ipm-cut.sh:131`: For a task file without frontmatter, ipm-cut.sh reports that scheduled was advanced but writes nothing.
- `iterate/SKILL.md:1`: no-scripts
- `journal-compact/SKILL.md:1`: no-scripts
- `journal-compact/SKILL.md:28`: The commit step never says to create a branch first, so following it from the default branch commits there before the PR; `git add dev/JOURNAL/` also stages any unrelated uncommitted journal files.
- `lifecycle.md:115`: lifecycle.md and glossary.md say `/task stage` sets `scheduled:` to next Monday, and that repos without an IPM therefore get correct values. The stage verb and the task template say it never writes the field.
- `lifecycle.md:152`: 'Creating a Task' says to write metadata as markdown bullets; the same file and the template require YAML frontmatter, and the lint rejects a bullet-style file. Step 3 also points to 'the table above', and there is no estimation table.
- `lifecycle.md:175`: The canonical lifecycle for all consumer repos says CI fails a PR that leaves a queue row behind or files a task without one. The check is wired only into this repo's own workflow; no action or template ships it, so consumer repos have no such guard.
- `mail/verbs/clean.md:46`: /mail clean posts its report, with Gmail draft links and the local undo-file path, through the /slack send webhook, which /mail triage forbids for mail matters because the webhook goes to a shared channel.
- `mail/verbs/clean.md:60`: The whole-inbox walk assumes a page of about 100 threads and a default cap of 100, but the Gmail search tool returns at most 50. If the agent leaves the default and gets no next-page token, a truncated window is accepted and coverage is reported complete.
- `md-to-pdf/SKILL.md:1`: no-scripts
- `md-to-pdf/SKILL.md:91`: The whole conversion (preprocessing, about 90 lines of CSS, injection, font checks) is prose the model must retype on each run; it is fixed work that belongs in a script.
- `pr/verbs/address.md:215`: The text tells consumer repos to use or extend their own pre-merge-check.sh, but both address.md and merge.sh always run the plugin's copy. A repo's own gate is never run, and the plugin's script does no pipeline verification despite the text saying it is the source of truth for it.
- `pr/verbs/address.md:298`: The independent review, a required step before merge, names the agent type code-improvement-scanner, which the plugin does not ship. On a machine without a user-defined agent of that name the dispatch fails for an ordinary code diff; general-purpose is offered only for workflow or config changes.
- `pr/verbs/address.md:313`: Findings from the review require invoking superpowers:receiving-code-review, a skill of another plugin that this plugin neither ships nor declares as a dependency, so the step cannot be followed where it is not installed.
- `pr/verbs/address.md:414`: After merging a PR that does not finish its task (the claim PR of the `free` flow, a /task stage or design PR, a claim-only or parked docs PR), step 3.4 sets the task's board status to Done. Only claim-takeover PRs are excepted.
- `pr/verbs/address.md:438`: Two rules disagree on when a fresh review is due: step d keys it to the reviewed head SHA and rejects timestamps, the closing notes key it to the review comment being older than the latest push.
- `pr/verbs/land.md:5`: The self-isolation line says step 3 renames the worktree branch, but step 3 says to stay on any branch that is not main. The PR is opened from a timestamp branch named t<ts>-land and a --branch hint is ignored.
- `pr/verbs/land.md:59`: The customer-name check never sees the PR title or body. It runs at step 1.7, before any commit or PR text is drafted, and no later step re-runs it on the body built in step 6, so a private name written there is published unchecked.
- `pr/verbs/land.md:99`: Step 3.5 (split unrelated commits) cannot be followed where step 1 put the run: in the isolation worktree `git checkout main` is refused while the primary clone is on main.
- `pr/verbs/land.md:144`: The PR body is redirected to body.md in the current directory, the repo root, and never removed. In a --no-isolate run it stays untracked, so the tree reads dirty and a later /pr land can commit it.
- `quality-probe/scripts/probe.sh:111`: max_fn_lines counts braces inside strings and comments and does not reset between files, so one unbalanced brace stretches a 'function' across the following files and the recorded number is far too large.
- `quality-probe/scripts/probe.sh:122`: max_fn_lines is wrong when a function holds an unbalanced brace inside a string or comment: the function then runs to the end of the input (and over the following files).
- `rca/SKILL.md:1`: unreferenced-script:midweek-add.sh
- `repo-conventions/scripts/lint_paragraphs.py:128`: The reported file:line is counted from the end of the frontmatter, so it is wrong for every task file.
- `repo-conventions/scripts/migrate-estimation-to-points.sh:65`: A range such as `estimation: 1h-2h` is half converted to `1-2h`, which the lint rejects and a re-run does not repair.
- `repo-conventions/templates/DEPRECATIONS.md:7`: A repo that copies the template as upgrades.md section 9 says, before it has any deprecation, fails the registry lint because of the example row.
- `repo-conventions/templates/design-doc.md:14`: The template points the reader to a reference exemplar journal file to study that is not in this repo or a consumer repo, so it cannot be opened.
- `repo/scripts/repo-sync.sh:182`: '/repo sync <name>' with a name that matches several repos says no registered repo matches it, instead of listing the candidates, so the user is sent to rescan although the repos are registered.
- `repo/verbs/conventions.md:66`: The canonical rules that '/repo conventions' prints list too few allowed task frontmatter keys and call every other key a violation. Following them would remove or refuse valid keys, including needs, tier, when, person, type and the claim keys the tooling writes (claimed_role, claimed_session, claimed_takeover_from).
- `repo/verbs/conventions.md:230`: '/repo conventions setup' can destroy a hand-written .envrc: whenever .env.tpl exists it runs env setup, which replaces any different .envrc with no backup, diff or question. If the file was not committed, the added lines are gone. The same document promises never to clobber a file silently.
- `retro/SKILL.md:1`: over its cap of 32768 bytes
- `retro/scripts/single-skill-rules.sh:37`: Phase 4g runs the audit in the repo under review, but the script only reads <repo>/*/SKILL.md. In an ordinary repo with skills under .claude/skills it scans nothing and reports 'candidates: 0' as if clean.
- `routine/scripts/run-routine.sh:79`: /routine enable or disable rewrites the owner's profile routine file through a YAML load and dump, silently dropping all comments and hand formatting, with no backup.
- `secrets-check/scripts/secrets-check.sh:27`: The fallback drops added lines whose own text starts with '+', so a token on such a line is reported clean.
- `session/SKILL.md:22`: The design link points to dev/TODO, but the task file has moved to dev/JOURNAL, so the reference leads nowhere.
- `slack/scripts/slack-notify.sh:30`: When curl itself fails (network down, timeout, refused), /slack send exits with curl's code and prints nothing, although the function is documented to warn and be non-fatal.
- `slack/verbs/replies.md:77`: In a headless run a bot that is not in the channel, or a bad token, looks like 'No standup thread found', so blockers answered there are taken as unanswered.
- `support/lifecycle.md:18`: The text promises that a delivering engineer can never accept their own delivery, but the gate only checks membership of the support-team list, so an engineer on that list can.
- `support/lifecycle.md:29`: The documented way to reject an unlabeled issue at triage time fails: reject refuses an issue with no status label.
- `support/lifecycle.md:32`: /support links takes an issue reference, but the worker needs an SBOM path and an entitlement label and no step says how to get them from the issue.
- `task/scripts/todo-list.sh:120`: After '/task sweep' has resolved a dependency, '/task list' keeps warning about it and keeps telling the user to run sweep, which cannot clear it: list counts ids in struck-through lines of '## Dependencies'.
- `task/verbs/claim.md:77`: claim.md says a claim may set status Design, but acquire always writes 'In Progress'; release.md then defaults to 'Open', so claiming and releasing a designed task loses its Design status.
- `task/verbs/claim.md:110`: '/task claim status' misses claims: the loop includes dev/PARKING files but 'read' only looks in dev/TODO (errors are discarded), and it uses 'grep -P', which stock macOS grep rejects, leaving every id empty and the answer 'no active claims'.
- `task/verbs/migrate.md:21`: The documented 'owner/repo' form of the migrate target does not work without a registered local clone: nothing resolves it through GitHub.
- `task/verbs/migrate.md:82`: The new command for removing the source queue row has no <skills-root> prefix and no 'bash', so run as written from the source repo it finds no such file.
- `task/verbs/new.md:79`: Every task file filed by '/task new' gets a stray skill-loader note ('<skills-root> = this skill's Base directory ...') between its title and '## Problem', because the line sits inside the body template.
- `task/verbs/new.md:114`: The epic member line added by '/task new' never gets committed: new.md says to stage the epic file in step 5's commit, but step 5 hands over to '/task stage', which commits only queue.md and the new task files (and in its own worktree does not even have the epic edit).
- `task/verbs/release.md:24`: '/task release' never checks who holds the claim. It skips claim.md's free-claim check and the release command clears any holder, so releasing a task another session holds commits and opens a PR that removes their claim.
- `task/verbs/stage.md:56`: stage.md, top.md and bottom.md justify auto-merge by a 'dev/branch-merge-policy.md' that the repo conventions never create; /pr address takes the merge policy from dev/guidelines.md.
- `task/verbs/track.md:63`: Tracking a URL whose task is parked files a duplicate: the duplicate check searches dev/TODO and dev/JOURNAL but not dev/PARKING.
- `tools/ledger-tools.ts:151`: job_start throws away the script's standard output. For a job's own start line (title and context only) ledger.sh start prints the local first-pass part of the brief where that lane is set up, so a job that uses the tool, as the rules say to prefer, never sees it.
- `translate/verbs/patent.md:10`: The --target-lang option is advertised but no step uses it: translation, headings, file layout and the post-processor are English-only, so another value is silently ignored or cannot be processed.
- `turnstile-spin/SKILL.md:1`: untested-script:widget-create.sh
- `turnstile-spin/SKILL.md:1`: untested-script:auth-probe.sh
- `turnstile-spin/SKILL.md:1`: untested-script:persist-skill.sh
- `turnstile-spin/SKILL.md:1`: untested-script:fetch-secret.sh
- `turnstile-spin/SKILL.md:46`: The 'save the token to a file' option cannot work: it loads the token into TOKEN, but every script reads CLOUDFLARE_API_TOKEN, so the auth probe answers missing_token. The token file is also never removed.
- `turnstile-spin/SKILL.md:95`: Step 10 as written fails: the script is run with no arguments although it requires --sitekey, and it reads TURNSTILE_SECRET while Step 8 put the secret in WIDGET_SECRET (a shell variable that also does not survive to a later tool call).
- `turnstile-spin/SKILL.md:97`: Step 11 copies the skill into the user's repo from an unpinned upstream download (not the reviewed copy already installed), which adds a second same-named skill; the README sends other agents to a path table that does not exist.
- `turnstile-spin/SKILL.md:182`: The fallback for a blocked wrangler install cannot work: passing the account id still re-runs the auth probe, which calls wrangler first and stops with missing_token before it looks at the id.
- `turnstile-spin/references/nextjs-app.md:28`: The App Router snippet submits only the token and drops the form's email field, against the skill's 'gate, don't replace' contract; its route reads `token`, not cf-turnstile-response.
- `turnstile-spin/scripts/auth-probe.sh:62`: The scope probe is only a read, so a read-only token is reported ok and fails later at widget creation; a network failure is reported as a missing permission (with invalid JSON http_code 000000), sending the user to make a new token.
- `turnstile-spin/scripts/validate.sh:39`: Validation never touches the user's app: it only asks Cloudflare about the secret and the domain list. An integration whose form has no widget or whose backend never calls siteverify still passes and is reported as working.
- `turnstile-spin/scripts/validate.sh:43`: The widget secret and the Cloudflare API token are passed as curl command-line arguments in all four API scripts, so other processes on the machine can read them from the process list. This breaks the plugin's own standing rule.
- `verify-site/scripts/check-routes.sh:17`: site/verbs/verify.md tells the agent to pass routes in a ROUTES variable and the base address in URL, but the scripts read routes from stdin and take URL from the env file. Following the text, the route check prints nothing and succeeds, and the a11y check reports 'no routes'.
- `verify-site/scripts/verify.sh:83`: All runs share fixed file names in one temp folder (env file, results, routes, sitemap). Two /site verify runs at once (two clones) stop each other's preview server and mix results, so one PR can be ticked from the other site's checks.
- `verify-site/scripts/verify.sh:125`: The PR body is read before the build and all the checks and written back whole at the end. Anything added to the description in those minutes (for example a pre-merge gate that /pr address writes into the body) is silently overwritten.

## Dropped

- b3-1 (not proven): A detached job does not get what its brief says. For a repo-changing job in the session's own repo the brief says 'You work in your own worktree of the repo', but the printed launch command is only job-launch.sh <n> <title> <brief> --model <m>: no worktree is made, and with no --cwd the job starts in the session's own folder (the repo root), although job-launch.sh says --cwd must be a trusted non-git folder. No --add-dir is printed for another repo either, so the job is not given access to it. The agent is told to run this line as printed.
- b9-2 (not proven): Auto-pick runs /task sweep first, before self-isolation. In the cwd repo sweep edits queue.md (and can git mv task files) in the user's own clone and never commits. Those edits are not in the worktree /drive then makes from origin, so they never land, stay as uncommitted changes in the user's clone, and can block a later pull there.
- b9-4 (refuted): For a cross-repo task, any merged PR that the guard finds by searching the task id makes /drive skip implementation and close the task, with no check that the PR did the work. A first PR of a two-PR task, or a PR that only mentions the id, closes the task unfinished.
- b15-14 (not proven): The plan never prints create_label for the skill's own labels (ccxp/archived, ccxp/needs-reply, ccxp/draft-for-review) and the skill allows create_label only for printed labels. On an account without them the labelling calls fail, while the following archive call still removes the thread from the inbox with no label to find it by.
