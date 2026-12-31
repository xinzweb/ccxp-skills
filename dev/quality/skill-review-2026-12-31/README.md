# Skill self-check, 2026-12-31

Second full run of `/check skills`, on `c16bea9b` (release 11.1.0): 18 batches, 18 reviewers, 16 checkers. Nothing was mended.

## Counts

- As the gate prints them: found 467, proven 115 (severe 3, medium 112), low 214, dropped 4, mended 134, unsettled 0
- Tasks filed 12; lines added to open tasks 3; causes proven but not filed 7 (the cap is 12); low findings listed 144

## Mended, still open, new

| | severe | medium | low | all |
|---|---:|---:|---:|---:|
| Mended since 2026-12-30 (of 290 checked again, by their old severity) | 7 | 86 | 41 | 134 |
| Still open from 2026-12-30 | 0 | 44 | 112 | 156 |
| Still open, script part | 0 | 0 | 9 | 9 |
| New, from the reviewers | 3 | 68 | 93 | 164 |

- The script part alone, against last time: mended 4, still open 9, new 3 (all three new ones were refuted by a checker: the script misread a heredoc marker and an argument)

## Still open only in part

Entries marked still open carry the text and the line numbers of 2026-12-30 (as of `f95e4da8`), and `findings.json` keeps them so. In at least 13 of them a checker's note says a part was mended:

- `autopilot/scripts/autopilot-state.sh:1455`: `off` now keeps a clone with unpushed or dirty work; a clean clone another profile uses is still moved away
- `ci/verbs/nightly.md:13`: the re-run is now off; the delegated `/rca` step still files, promotes and merges a task
- `hooks/rm-guard.py:845`: the named cases are now denied; a `cd` to a folder that a failed `mktemp` never made still lets the delete through
- `agent-pairing/rulebook.md:3`: a `.bak` copy is now kept before the file is replaced; nothing reads the export
- `cleanup-branch/scripts/cleanup-branch.sh:62`: the default branch is now read from the remote; the checkout still fails when another worktree holds it
- `secrets-check/scripts/secrets-check.sh:27`: untracked files are now flagged; tracked and staged changes are not
- `verify-site/scripts/check-a11y.sh:10`: the run is now reported as not checked, not as a pass; the scripts still fail on bash 3.2
- `skill-conventions/scripts/skill_eval.py:55`: stored logins and helpers are now shut off; plain ssh, key files and HOME are not isolated
- `slack/verbs/replies.md:77`: per-thread reads now fail loudly; the standup search does not
- `task/verbs/claim.md:77`: the claim half is mended; the release command still writes Open
- `task/verbs/new.md:114`: the worktree now has the epic edit; the epic file still stays uncommitted
- `translate-patent/scripts/postprocess.py:269`: the usual and short-claim drafts are mended; a differently titled first section still shifts
- `support/lifecycle.md:32`: the display label is partly covered; no step derives the SBOM path

## What the mending broke

Each was compared with the older text or script:

- `pr/verbs/land.md:42` (severe): On a branch that already has an open PR, with commits made by hand and a clean tree, the commits are pushed to the PR with no secret check and no customer-name check: the step says to push and hand off, and the fail-closed secret check belongs to the grouping step, which is not run. A committed credential is published. The sibling no-PR state does require the secret check.
- `_worktree/self-isolate.sh:176` (medium): A regression from the cleanup mend: 'release' given the path of the main clone moves the whole clone (.git, stashes, unpushed local branches, linked worktrees under it) to the Trash when the main tree is clean and holds any git-ignored file. The main working tree passes _ws_registered, only-here checks only that tree and not its branches or stashes, and _ws_remove hands it to oh_trash. The older 'git worktree remove --force' refused a main working tree.
- `_threads/threads.sh:45` (medium): The mend for the shared thread file fails once the repo has many worktrees (about 80 with long paths, a listing over about 16 KB). awk exits at the first blank line, git gets SIGPIPE, pipefail makes the pipeline fail and the script falls back to the folder-relative path. An escalation recorded in a linked worktree then lands inside that worktree: the reply check in the main clone does not see it and releasing the worktree deletes it, with exit 0 and no message.
- `repo-conventions/scripts/mode.sh:148` (medium): Where main has classic protection that does not require a pull request (for example only a force-push block), switching to team rewrites the policy to 'Never push directly to main' without adding the requirement, and the next run reports 'already in team mode ... verified live' although direct pushes are still accepted. Any classic protection is counted as team (line 148), and the team path leaves it as it is (line 165); before the mend a solo-to-team switch wrote the pull request requirement.

Mended only in part:

- `_session/task_claim.sh:1247` (medium): With a Projects-only token configured (the README asks for a token with Projects read and write), PR ownership answers 'unknown' for every PR with a task, so the PR address flow defers on its own PRs. The recent mend gave only the PR-to-task lookup a fallback to gh's own account; the other pull request and repository reads of the claim script still use the board token (ownership, landed check, staleness, which then reads live for ever).
- `agent-pairing/assets/ccxp-agent.md:53` (low): The CI mend reached ci-failure.md and the watcher but not the persona. The persona still says to run one 'gh run list --status failure' per repo, pipe it into ci-failures.sh plan without --default-branch, and that no background watcher exists (line 68 and idle-wake.md start one). ci-failure.md is only to be read before the first dispatch, so on user turns and autopilot wakes a dispatcher following the persona never sees timed_out or startup_failure runs, and in a repo whose default branch is not main, push failures are filtered out and the doc that would correct it is never opened.
- `repo/verbs/conventions.md:234` (low): The setup step still says env setup replaces a differing .envrc without asking. Since the mend a hand-written one is kept and an edited generated one is copied first, so the two texts contradict each other and a user may be warned off the step.

- 35 new findings, 15 of them severe or medium, cite a line changed since `f95e4da8` (`git blame`); that alone does not prove the change broke it
- The other two severe faults (`hold-gate.sh`, `_gh/go/implicit.go`) are in files unchanged since the last run: that run missed them

## Not done, and limits

- Every batch was reviewed and every finding due for a check got a verdict
- Part of the verdicts rest on reading the code or text: nothing was run against GitHub, Slack, mail or a real browser, and `jscpd` and `gitleaks` were not installed
- One reviewer's bus test wrote to the real profile and was put back; see the finding on the reviewer rules in `check/verbs/skills.md`

## Score trend

- Static score, 69 skills in both: mean 95.5 before, 95.5 now; 0 fell, 0 rose

## Tasks

| Task | Severity | Findings | Cause |
|---|---|---:|---|
| T20261231-333234 | severe | 15 | A secret or customer name gets past the checks |
| T20261231-251909 | severe | 8 | A pull request can merge against a hold, without review, or on an unprotected branch |
| T20261231-936709 | severe | 3 | A GitHub call runs under the wrong account or token |
| T20261231-959746 | medium | 17 | A run deletes, posts or merges what nobody asked for |
| T20261231-283962 | medium | 7 | Bus notes, queued jobs, ledger rows and owner orders can be lost |
| T20261231-891167 | medium | 9 | Claims are lost, refused or released by the skills themselves |
| T20261231-208674 | medium | 11 | Skill steps leave their changes uncommitted or in the user's clone |
| T20261231-262543 | medium | 12 | /pr land, /pr address and the support gate cannot get through as written |
| T20261231-387256 | medium | 18 | Jobs, routines and autopilot cannot do or record what they are told |
| T20261231-174562 | medium | 14 | Task files written by skills fail the lint, duplicate, or lose links |
| T20261231-115790 | medium | 12 | Scripts fail on stock macOS |
| T20261231-354631 | medium | 18 | Status, probe and triage tools report a wrong result as fact |

Lines added to open tasks:

- T20261231-146364: Default branch assumed to be main (3 findings)
- T20261231-146364: A head with no checks yet reads as passed by the merge gate (1 findings)
- T20261221-316289: Project board path faults (3 findings)

## Proven, not filed

### Journal compaction breaks readers, links and the lint

- `_journal/compact.sh:260` (medium; still open): After compaction, closed tasks moved to dev/JOURNAL/archive/<month>/ are no longer found by readers that look only at the top of dev/JOURNAL: /drive on such an id reports a cross-repo task (clone it) instead of closed, and the velocity computation no longer counts them.
- `_journal/compact.sh:166` (medium; new): The digest that compaction writes fails Markdown lint beyond the known final-newline fault: the table and the list follow their headings with no blank line. With any non-task file in the month (a daily summary is enough) the plugin's own lint reports MD032, so the docs PR the skill says to open goes red (lines 166 and 170; MD022 is also enabled in the plugin's lint config).
- `_journal/compact.sh:260` (medium; still open): After compaction, relative links to and from the moved entries are broken, and an open task whose depends_on names an archived task becomes a lint violation ('not found'). The docs PR the skill says to open fails these checks, and the skill has no step to repair them.
- `_journal/compact.sh:256` (medium; still open): Other steps read only the top level of dev/JOURNAL/, so compacting a recent month changes their results: estimation velocity loses the closed points and falls back to the default, and the current weekly plan disappears when its Monday is in the compacted month. Retro metrics read the same top level.
- `_journal/compact.sh:265` (low; still open): A real (not dry) run prints nothing, so the skill step that says to review the printed summary of files archived and digest path cannot be followed.
- `_journal/compact.sh:265` (low; still open): The digest is written without a final newline, which a markdown lint on the compaction PR rejects (MD047).
- `_journal/compact.sh:190` (low; new): Adding a late entry to a digest that was made lint-clean (blank line after each heading) puts the new file directly under the 'Other files' heading, above that blank line. The list is split in two and the heading fails lint again.
- `_journal/compact.sh:94` (low; new): A closed task whose title slug ends in 'digest' is taken for a digest and is never compacted: it is not listed, not counted and not moved, with no message.

### File names that are not ASCII are not recognised

- `drive/scripts/claim-pr.sh:169` (medium; new): A task file with a non-ASCII slug (the filename lint allows any characters) cannot be claimed: git prints the name quoted and escaped, the script passes that string to git add and commit, and the claim fails with exit 4, leaving the claim branch and the uncommitted edit behind.
- `drive/scripts/verify-close.sh:62` (medium; new): The close check always fails for a task file with a non-ASCII slug: the committed tree listing is quoted, so the moved file is not recognised, although the close is correct.
- `actions/sync-tasks/sync.py:1295` (medium; new): A task file with a non-ASCII letter in its name is ignored by the push-driven sync: no issue is created, and a later move does not close or reopen it. The run ends green.
- `_support/check-regression-commit.sh:64` (low; still open): A support commit that touches a file with a non-ASCII name is judged wrongly: git quotes the name, so a docs file no longer ends in .md and counts as source, and the merge is blocked.
- `drive/scripts/classify-change.sh:43` (low; new): A docs-only change whose file name is not ASCII is classified as code (the quoted path matches no docs pattern), which sends it down the test-first and workflow route.

### /mail clean cannot create its labels and never matches some owner rules

- `inbox-clean/scripts/inbox-clean.sh:275` (medium; new): /mail clean never creates its own ccxp/ labels: the plan prints create_label only for owner-rule labels, the verb allows create_label only for a label the plan prints, and the connector takes label IDs, not the names printed. On a mailbox that does not yet have ccxp/archived, ccxp/needs-reply or ccxp/draft-for-review the labelling calls cannot be made, while the archive call (remove INBOX) still works, so mail is archived without the tag that keeps it findable.
- `mail/verbs/clean.md:38` (medium; new): Owner rules that match on list_id (one is in the shipped example file), or on an address that appears only in Delivered-To, never match in /mail clean: the step asks for List-Id and Delivered-To headers that the Gmail connector does not return. The mail is then classified as if the owner had no rule.
- `mail/verbs/clean.md:60` (low; still open): The whole-inbox walk assumes a page of about 100 threads and a default cap of 100, but the Gmail search tool returns at most 50. If the agent leaves the default and gets no next-page token, a truncated window is accepted and coverage is reported complete.
- `mail/verbs/clean.md:29` (low; new): The allowed-calls table limits unlabel_thread to the INBOX label and says anything else is refused, but the undo the verb offers is made of unlabel_thread calls on ccxp/ and owner labels. An agent that follows the table cannot reverse the labelling.
- `mail/verbs/triage.md:41` (low; new): /mail triage never says to ask for the next page: the Gmail search returns 20 threads by default and at most 50, so a 7-day or 14-day digest can silently cover only the newest page and miss the real top action item.
- `mail/verbs/clean.md:46` (low; still open): /mail clean posts its report, with Gmail draft links and the local undo-file path, through the /slack send webhook, which /mail triage forbids for mail matters because the webhook goes to a shared channel.

### PDF output loses images, quotes or page layout

- `md-to-pdf/SKILL.md:183` (medium; still open): Images referenced by relative path are missing from the PDF. The HTML is written to /tmp and weasyprint resolves relative paths against the HTML file's folder, not the working directory the step sets.
- `md-to-pdf/SKILL.md:41` (medium; still open): The preprocessing turns curly quotes into straight ones, which changes Chinese text: pandoc then re-curls them and an opening quote after a Chinese character comes out as a closing quote.
- `md-to-pdf/SKILL.md:57` (medium; new): A listed symbol inside inline code (or an indented code block) comes out in the PDF as literal HTML: the wrap into a span skips only fenced blocks.
- `translate-patent/patent-pdf-extra.css:83` (medium; new): In the patent PDF, the part headings in front of figures (Abstract Drawing, Drawings) are left alone on a page of their own and the figure starts on the next page. h4 has 'page-break-before: always', and the comment's claim that this does nothing right after an h1 is wrong: the h1 already occupies the page. Only 'h1 + h2' is exempted.
- `translate-patent/scripts/postprocess.py:74` (medium; still open): Figure renumbering of the English file matches only 'Figure <n>', not 'Figures 1 and 2' (or the second number of a range). Those references keep their old numbers while captions and singular references move up by one. The /check docs step runs afterwards but findings are only reported.
- `md-to-pdf/SKILL.md:73` (low; new): The PDF has much wider margins than the CSS says, and images are smaller than the stated 60% of the page: pandoc --standalone adds its own body max-width 36em and 50px padding, which the injected CSS never overrides.
- `translate-patent/scripts/postprocess.py:269` (low; still open): For a draft that does not have the separate abstract drawing of a filed patent, the required post-process step damages the document: the drawings are labelled as the abstract drawing, figure numbers in the text are shifted by one while the captions are not, and a short claim can be moved out of the claims section into the specification.
- `md-to-pdf/SKILL.md:91` (low; still open): The whole conversion (preprocessing, about 90 lines of CSS, injection, font checks) is prose the model must retype on each run; it is fixed work that belongs in a script.

### /repo conventions checks more or less than its text says

- `repo/verbs/conventions.md:119` (medium; new): The text says the identifier check, --all, reads only the task and journal files. It reads every tracked file, so '--all --fix', run as documented, rewrites source files, and 'check' fails on fixtures or examples the text says are not scanned.
- `repo/verbs/conventions.md:192` (medium; new): A repository that keeps its rules in .claude/CLAUDE.md fails '/repo conventions check' as having none, and 'setup' stops and tells the user to run /init, although the file exists and Claude Code reads it. The plugin's own repository is laid out this way.
- `repo-conventions/scripts/lint_identifiers.py:247` (medium; still open): `--all` scans every tracked file and only the private-IP check has an exemption (a directory named references), so `/repo conventions check` fails a consumer repo for an ordinary private IP in a compose or infrastructure file. The conventions text says the scan covers only dev/TODO and dev/JOURNAL, and explains why a whole-repo scan was rejected.

### The task mirror syncs only the last commit of a push

- `actions/sync-tasks/sync.py:1295` (medium; new): A push that brings several commits (rebase merge, or a direct push) is synced for its last commit only. Task files added or moved in the earlier commits get no issue and no state change, and the run ends green.
- `actions/sync-tasks/sync.py:1361` (low; new): If creating an issue fails (rate limit, permission), the run still ends green; the task has no issue and later pushes do not retry it.
- `actions/sync-tasks/sync.py:1101` (low; still open): Without a Project token, reconcile does nothing and backfill repairs no open/closed state or stale body links, although that repair needs only issue rights: a close missed by a failed sync stays open.

### Changing a pin's note moves it to the last rank

- `pin/scripts/pin.sh:105` (medium; still open): Changing only the note of an existing pin (`pin <ref> --note <text>`) also moves the pin to the last rank, so a rank-1 task silently drops to the bottom in the PR. The skill calls this 'move/re-note' but never says that without --before the pin goes to the end.

## Low findings (144; the ones marked new were not checked by a second agent)

- `1password-env-setup/scripts/1password-env-setup.sh:51` (still open): When .env.tpl is missing, the error sends the user to a task in a private hub repo for the reference format, which a plugin user cannot open; the verb file says to design your own and links the public 1Password docs.
- `README.md:7` (still open): README promises no company-specific dependency and no baked-in default, but shipped skills still default to one company's repos and channels, so another team's /support or nightly checks point at repos they cannot reach.
- `README.md:141` (still open): The skill table says `ccxp` runs the Monday IPM; ccxp itself says it never does, so a user expecting it gets no weekly commit.
- `README.md:271` (new): The README says secret-guard overrides are logged under the default profile folder in the home directory, but the hook writes to the active profile's folder, so an owner of a second profile who audits overrides reads the wrong file.
- `README.md:297` (still open): 'Developing' says SKILL.md edits take effect at once in every consumer repo because it is a real checkout; the install section describes a plugin install whose cache path is version-pinned, where edits to a checkout change nothing until an update.
- `_bus/bus.sh:641` (new): The usage text of the bus leaves out the prune command and the exit codes, because it prints a fixed range of header lines that the header has outgrown.
- `_bus/bus.sh:804` (new): 'init --name' on an already named profile renames it without saying so or printing the old name (and drops the 'auto' flag), so a mistaken rename cannot be undone from the output.
- `_date/date.sh:63` (new): `date.sh add` and `date.sh ago` accept a day count with a leading zero and then read it as octal: `add 2026-01-01 010` answers 2026-01-09 (8 days, not 10) with exit 0, and `09` dies with a shell arithmetic error and exit 1 instead of the documented 2.
- `_docs/lint-docs.sh:107` (still open): The offline fallback ends a list at any fenced block, even one indented inside a list item, so a valid list with a code example in an item is reported as an MD032 violation.
- `_gh/ci-triage.sh:85` (new): /ci check now sends timed_out and startup_failure runs to /rca, but the triage lists only jobs whose conclusion is exactly 'failure', so for a job that ended otherwise it prints 'none found via gh api — run may not have failed, or jobs unavailable' and names no failed job or step.
- `_session/README.md:10` (new): The session registry is described two contradictory ways: a second session on one repo gets a label with -2 or -3, and also is refused the held anchor and left unanchored. The code does the second.
- `_session/README.md:32` (new): The documented order for finding a PR's task is branch name first; the code takes the body's Task line first. A reader renaming a branch to re-point a PR would change nothing while the body still names the old task. The header of the lookup script says the same wrong order.
- `_session/_lib.sh:174` (still open): The Project board is never set to 'In Progress'. Option names are kept as a space-separated list and split on spaces, so the two-word status never matches; the update only logs 'no Status option' and is skipped, leaving the board at the old stage. drive calls it with exactly this value.
- `_session/attribution.sh:288` (new): The standup's task attribution table never shows autonomous work for current claims. claimed_role is written at claim time exactly for this, but neither the collector nor the table reads it, so every current-format claim is classed 'interactive'.
- `_session/lint_probe.sh:1` (still open): no test names this script
- `_session/task_claim.sh:1006` (new): Release and release-others add an empty claimed_role key even when the claim left it out because the repo's pinned task lint rejects it, so the close or claim PR can fail that lint, which the key probe was added to prevent.
- `_taskid/remote.sh:1` (still open): no test names this script
- `address-pr/scripts/has-lgtm.sh:40` (new): On a PR with a long history the author's LGTM is never seen: the whole PR view, review comments and timeline are passed to jq as command-line arguments, which fails once they exceed the system limit, and that reads as 'no LGTM'.
- `address-pr/scripts/queue-merge.py:77` (new): A task that a PR adds at the very end of the queue under a last section with no tasks yet is moved above that section heading, so it lands in the higher-priority section, and the rebase reports success.
- `agent-pairing/assets/ccxp-agent.md:20` (new): The closed list of allowed Bash writes (lines 20 and 164) leaves out writes other rules require: line-counter.sh reserve and number for every reply, ci-failures.sh record after a CI dispatch, and ledger.sh context set. A dispatcher that keeps the list skips them; one that follows the other rules breaks it. (verify-delivery.sh and the report file are already known.)
- `agent-pairing/assets/ccxp-agent.md:53` (new): The CI mend reached ci-failure.md and the watcher but not the persona. The persona still says to run one 'gh run list --status failure' per repo, pipe it into ci-failures.sh plan without --default-branch, and that no background watcher exists (line 68 and idle-wake.md start one). ci-failure.md is only to be read before the first dispatch, so on user turns and autopilot wakes a dispatcher following the persona never sees timed_out or startup_failure runs, and in a repo whose default branch is not main, push failures are filtered out and the doc that would correct it is never opened.
- `agent-pairing/rulebook.md:3` (still open): A team that points the config at its own hand-written rule book, expecting the agent to follow it, has the file replaced by a render of one profile's decision log at the next export, with no backup. Nothing actually reads the file.
- `agent-pairing/scripts/dispatch.sh:375` (new): The one-time 'TELL THE OWNER' line that the local lane prints when it switches a kind off (routing gate, local coding, reading lists) is swallowed when a job is registered through dispatch.sh: the ledger's stderr is shown only if registration fails. The marker is written, so the line is never printed again and the owner is not told that the lane stopped being used. The ledger's RED reading-list reminder for a queued job is lost the same way.
- `autopilot/SKILL.md:30` (new): The hub-pin setting cannot be set the way the skill allows: it is a key in the config file, 'config set' refuses it as unknown, and the config phase says never to edit the JSON by hand.
- `autopilot/scripts/autopilot-state.sh:1455` (still open): Run state is kept per profile but the dispatch clone path is not, so two profiles running autopilot on the same repo share one clone, and /autopilot off in one removes the other's working clone.
- `biz/verbs/review.md:45` (new): The format of last_date is not given. A thread whose date is written as a mail header date (not YYYY-MM-DD) is skipped without a word, so the email section shows green while a reply is weeks overdue.
- `ccxp/SKILL.md:1` (still open): over its cap of 32768 bytes
- `ccxp/SKILL.md:4` (still open): The argument hint offers /ccxp [task-id], but nothing handles a task id: a user who passes one gets a plain standup.
- `ccxp/SKILL.md:81` (new): Persona-dispatched standups never run the dead-claim sweep. The skill skips it in a linked worktree because it 'branches off and returns to main' and says the next non-worktree tick sweeps. The script no longer does that (it works in its own temporary worktree), and the persona runs every ritual job in a worktree with no external scheduler, so no such tick comes unless a person runs /ccxp by hand. Claims of dead sessions stay In Progress.
- `ccxp/SKILL.md:145` (still open): The facts file path is kept only in a shell variable and never printed. Shell variables do not survive to the next tool call, so the agent cannot read the file or pass it to the renderer as written; a render run with empty arguments also truncates the day's summary through the redirect.
- `ccxp/SKILL.md:174` (still open): The cheap nightly peek uses '<last-tick>', a time nothing records or explains, and runs gh run list without --limit (20 runs), while the same skill says never to drop below 100 because failures fall off the page; a failure can be missed and the tick held.
- `ccxp/SKILL.md:212` (still open): In cron mode the cheap hold almost never fires when the backlog has any workable task: the gate requires zero clean /task next legs, and a non-zero count means run the full standup 'and do the work', but cron mode is forbidden to do the work. Each such hourly tick pays a full standup and a doc PR (the skill prices a standup at about 6-14 dollars) for no progress, which is what the gate was meant to prevent.
- `ccxp/SKILL.md:238` (new): On a repo with more than 100 runs since yesterday, the skill says to list the runs by hand with --limit 1000, but the renderer reads only the data file (the newest 100) and silently ignores judgment entries for other runs. A failure found by hand is analysed and then missing from the standup and the journal, which report 'Failures: 0 (None)'.
- `ccxp/SKILL.md:280` (still open): Steps 1.2.1a and 1.2.2a pass the raw shell variable SLACK_AUTOMATION_ALERTS_CHANNEL_ID to webapi.sh. When the channel is configured only in a .env file (the documented place), the agent's shell has it empty, so the existing RCA is not found and the reply is not posted. The skill's own channel section says to resolve it with ritual-job.sh channel alerts.
- `ccxp/SKILL.md:327` (still open): The daily standup step restates /task next wrongly: 'top 5, skipping blocked / peer-claimed / lint-frozen'. The verb returns the first 3 and skips neither blocked nor frozen, so the 'Top 5 next' block comes out with 3 items and can list blocked work, or the agent re-derives the walk by hand.
- `ccxp/SKILL.md:399` (new): Steps 1.3a and 1.3c still tell the agent to run the attribution and epic helpers and paste their output into the daily summary, although the renderer already writes both sections from the data file. Following them costs extra calls and puts duplicate content into the committed summary.
- `ccxp/SKILL.md:516` (still open): With the hourly cron the skill describes, the Friday retro runs again on every Friday tick that starts a session: Phase 2b is gated only on the weekday, and the cheap hold is switched off on Friday. Repeated full retros can file duplicate action items, post repeated summaries and open repeated PRs.
- `ccxp/SKILL.md:610` (still open): Large parts of the skill (cron wrapper behaviour, a line number in it, crontab entry, hung-session diagnosis, hourly cadence) describe a dev/daily-ccxp.sh that the plugin does not ship, while the persona's ritual doc says there is no external scheduler. A consumer cannot follow them, and they are loaded on every ritual run.
- `ccxp/scripts/render-standup.sh:139` (still open): The journal summary copies the judgment strings verbatim, and the skill asks for Slack link syntax <url|Tid> in them, so the committed Markdown gets links whose URL ends in '|T...' and do not open.
- `check/scripts/skills_check.py:310` (new): The scan takes a path or folder argument for a subcommand and reports a correct command as a medium 'unknown command', which a checker must then refute on every run.
- `check/scripts/skills_check.py:646` (new): A trial run limited with --only still adds the lessons that came back, which belong to no chosen unit, so they are sent to checkers and can be filed as tasks.
- `check/verbs/design.md:27` (still open): The design verb does not tell that a support task fails the gate whatever its score (missing or placeholder Repro or Regression test), so a high score with FAIL looks like a contradiction.
- `check/verbs/docs.md:90` (still open): The wall-of-text finding sends the reader to a 'Markdown writing style' section in another repository's engineering-standards.md; the plugin's engineering-standards.md has no such section.
- `check/verbs/docs.md:90` (still open): /check docs cites a style rule in a private company repo ('private-skills-repo/engineering-standards.md', section 'Markdown writing style') and puts that reference into its warnings; a user cannot open it.
- `check/verbs/docs.md:246` (still open): A caller is told to check the exit code of /check docs (0 no errors, 1 errors) to decide whether to block, but the verb is prompt-run with no script, so there is no exit code to read.
- `check/verbs/skills.md:83` (new): Every recheck finding, low ones included, needs a checker, and the list is now large: the next full run needs about 12 more checkers than the cost section states, half of that work on low findings nobody had to prove.
- `design-score/scripts/score.sh:281` (new): A support task marked only by the 'support-issue:' frontmatter key passes the design gate with no Repro and no Regression test. The support check and /drive treat it as a support task and say the gate enforces both sections, but the scorer looks only for the 'Type: support' bullet.
- `drive/SKILL.md:1` (still open): over its cap of 32768 bytes
- `drive/SKILL.md:73` (still open): drive describes auto-pick as reading all task files, building a dependency graph and scoring by readiness, priority and unblocks. The script it calls is a flat walk of queue.md order; an agent may score by hand and pick a different task.
- `drive/SKILL.md:75` (still open): Phase 1 flips Open to Design in the file before the claim. claim-pr.sh then treats Design as the earlier status and keeps it, so a task whose design PR is skipped lands on main as Design instead of In Progress while it is being implemented.
- `drive/SKILL.md:576` (still open): Phase 7 closes the source issue only for a task with `Source: GitHub issue #N`, but tasks filed from an issue URL carry `source-url:`, so the step's trigger does not match them. The step also has no exception for support tasks, whose issues the support lifecycle reserves for the support team to close; an agent that treats source-url as the source would close one.
- `drive/SKILL.md:654` (still open): Two rules conflict after a test fails twice: Phase 3.5 says invoke /diagnose and continue, the Escalation Rules table says send Slack and stop.
- `drive/scripts/claim-pr.sh:167` (new): The claim commit takes every modified tracked file under dev/TODO and dev/PARKING, not only task files. After /task sweep in the same tree (already-isolated or --no-isolate run), the re-written queue file goes into the claim PR, which the skill requires to be a pure status change.
- `epic/scripts/epic.sh:118` (new): An epic run treats a task that waits on the owner or an outside party (a non-task entry in depends_on) as ready to drive. It starts an agent on it, and because the agent is given an explicit task id, the unattended gate that would skip such a task does not apply.
- `eta/scripts/eta.sh:181` (still open): A task that was released and later claimed again by the same clone is timed from its first claim ever, so elapsed time and 'overdue by' include the whole gap.
- `help-net/scripts/probe.sh:162` (still open): vpn.active_services counts VPN services that are enabled, not connected. A configured but disconnected VPN reads as active: /net help can pick 'VPN interference', and the post-trip check for 0 never passes.
- `help-net/scripts/probe.sh:165` (still open): Process names are matched loosely against whole command lines, so the Warp terminal app is reported as a running VPN (vpn.running.warp).
- `hooks/bus-origin-guard.sh:76` (still open): Read-only commands that only mention the bus-origin names are refused as an attempt to fake an owner note: searching the guard or bus.sh for them, or running the repository's own test file tests/bus_origin.bats.
- `hooks/checks-guard.sh:26` (still open): A sub-agent working on code or docs that only mention the acceptance-check names is refused: a commit message, a grep pattern or a Bash heredoc that contains the sealed folder name under state/, or the ledger 'checks read <n>' wording with a number. The refusal tells the job to leave the files alone and go on, so the commit or edit can be dropped.
- `hooks/secret-guard.py:212` (still open): A prose heredoc (notes, a PR body file) is scanned as a shell script whenever any other part of the same command runs any script or program by path, even one that never touches that file. A note that merely mentions reading .env then gets the whole command refused.
- `hud/HELP.md:110` (new): The HUD help tells the user to run scripts by a path relative to the plugin's own folder, which does not exist in the repo the user is working in, so the command cannot be followed as written (same for the trend script in the trend topic).
- `hud/README.md:466` (still open): The README's 'only network use' list is wrong: it leaves out the behind/ahead git fetch, the nightly `gh run list` (on by default, against a fixed organisation repo), and the opt-in issues and trend `gh issue list` calls, so a user checking what the HUD sends out is misled.
- `hud/README.md:472` (still open): Users are told plugins cannot register a UserPromptSubmit hook and to add one by hand with a version-numbered plugin path, which has to be re-pointed after every update or the last-input cell goes stale or disappears. The plugin already registers UserPromptSubmit hooks itself.
- `hud/register.tsx:132` (still open): The HUD still writes a heartbeat file per session under state/hud-active/ on its refresh ticks, but the only reader (the old statusline) was retired: the writes do nothing and the files pile up, one per session.
- `hud/register.tsx:414` (still open): When a project's ccxp-hud.json sets `enabled`, `/hud off` (or `on`) writes only the user file, which the project file overrides, and then answers `ccxp-hud on ... Takes effect now.` (or `off`): the command does nothing and does not say why.
- `hud/scripts/last-input-hook.sh:2` (still open): The `lastat` cell is on by default but never appears on a fresh install: the plugin does not register its UserPromptSubmit hook, and the user must add it by hand to settings.json with a path that contains the plugin version, to be re-pointed after every update. The reason the README gives (a plugin cannot register such a hook) is contradicted by the plugin's own hooks.json, which registers several UserPromptSubmit hooks.
- `hud/scripts/ledger.md:197` (new): The ledger reference describes HUD text that is never drawn: line 197 gives the finished-tasks line as `last 24h: 12 tasks finished ... / 28d average 9.3/day`, and line 7 describes a `tot` value (highest job number ever started) on the jobs cell. The HUD draws `12/24h ... AVG(28d) = 9.3/day` and shows no total. A user looking for the documented words does not find them.
- `hud/scripts/ledger.md:201` (still open): The ledger reference says the ccxp-agent ends every reply with a `Ledger: <path>` line; the agent's own instructions say never to end a reply with that footer. An agent that follows the reference adds the line the owner is told will not be there.
- `hud/scripts/ledger.md:214` (new): The ledger reference says the ledger is not locked (lines 214 and 67: only `context set` takes the lock; start, finish, next and park are unlocked, last write wins, so there must be a single writer and repoints should wait until the dispatcher is idle). The script's own header says the opposite and its code does the opposite: every write runs under <ledger>.lock. A reader of the reference holds back work that is safe to run.
- `hud/scripts/ledger.sh:614` (new): Closing a Next item by a ref that does not exist reports success, so a mistyped ref reads as done while the item stays open ('next set' on the same ref is refused).
- `hud/show.ts:60` (new): /hud config never reports an invalid 'ci', 'queue' or 'issues' value: it shows the setting as 'unset' from that file with no warning. An invalid project value also silently hides a valid user value, so the report does not say why the CI row is gone.
- `hud/web/page.js:98` (still open): The web dashboard shows the next free job number under the label 'Next:', which everywhere else in the HUD and ledger means the list of open Next items, so it reads as an item that does not exist.
- `ipm/SKILL.md:50` (new): The IPM skill says it runs unattended through the daily loop's cron and reports its sweep summary through that loop's standup Phase 1, but the same file (and the loop skill) say the loop no longer invokes the IPM, so the summary step has no carrier.
- `ipm/SKILL.md:52` (new): IPM is told to run sweep's 'Phase 1' verbatim to strike resolved blockers, citing a section 'Phase 1: Fix stale blockers'. No such section exists: sweep's Phase 1 adds and removes queue rows, and stale blockers are Phase 2. Following the step as written changes queue membership and leaves the stale blockers in place.
- `ipm/SKILL.md:52` (new): IPM step 0.1 tells the agent to run the sweep verb's Phase 1 'Fix stale blockers' verbatim. No such section exists: Phase 1 now syncs queue.md (appends and removes rows), and the blocker fix is Phase 2, which never touches the Status field. Following the step edits the queue and leaves resolved blockers in place.
- `ipm/SKILL.md:83` (still open): IPM step 2 says to run /task next for the top 5 tasks, but /task next lists 3 and has no option for 5.
- `ipm/SKILL.md:83` (still open): The IPM asks /task next for the top 5 candidates, but the verb returns only 3, so the candidate pool is short.
- `ipm/SKILL.md:135` (still open): Two rules disagree on whether a claimed carry-over may be deferred.
- `ipm/SKILL.md:191` (new): The IPM drain gate only looks for tasks scheduled exactly one week before the current Monday. The IPM is now run on demand, so after one or more skipped weeks, unfinished tasks of the last committed iteration are not listed and the hard gate reports clean.
- `ipm/scripts/ipm-carry.sh:38` (new): A cut task whose title contains a pipe character gets a wrong 'prior cut reason' at the next IPM: the writer escapes the pipe, but the reader splits the table row on every pipe, so part of the title is reported as the reason and the real reason is lost.
- `ipm/scripts/ipm-cut.sh:131` (still open): For a task file without frontmatter, ipm-cut.sh reports that scheduled was advanced but writes nothing.
- `ipm/templates/ROADMAP.md:16` (new): In a repo without its own markdownlint settings, the ROADMAP template fails the pre-commit lint that IPM step 5b requires, even before any edit.
- `iterate/SKILL.md:1` (still open): no-scripts
- `journal-compact/SKILL.md:1` (still open): no-scripts
- `lifecycle.md:80` (new): lifecycle.md says parked tasks are reviewed periodically by /drive (the sweep verb says /drive reviews one after each task), but /drive states that this review was removed, so nobody reviews parked tasks though the docs say someone does.
- `lifecycle.md:93` (new): lifecycle.md says /drive and /pr address write a 'which session is on this task' note to the Project item, a layer that was retired; two lines earlier it says there is no external mirror, while the Project status mirror still exists. A reader looks for a session note that never appears and thinks the board is not written.
- `lifecycle.md:93` (new): lifecycle.md says an unreclaimed claim goes stale after 12 hours without activity, leaving out that a holder whose session is alive keeps it for 48 hours; an agent following it expects a takeover that is refused.
- `lifecycle.md:115` (still open): lifecycle.md and glossary.md say `/task stage` sets `scheduled:` to next Monday, and that repos without an IPM therefore get correct values. The stage verb and the task template say it never writes the field.
- `lifecycle.md:175` (still open): The canonical lifecycle for all consumer repos says CI fails a PR that leaves a queue row behind or files a task without one. The check is wired only into this repo's own workflow; no action or template ships it, so consumer repos have no such guard.
- `md-to-pdf/SKILL.md:1` (still open): no-scripts
- `memory/verbs/distill.md:37` (new): Two steps contradict each other when a clone has no memory folder: step 1 says to report 'no memory to review' and stop, step 2b says this does not skip the captured lessons. Following step 1, open lessons are never reviewed from such a clone.
- `net/SKILL.md:24` (new): The skill now loads on intent (a degraded network while travelling), but a load from such a request carries no verb, and the router then prints its one-row table and stops instead of running the live diagnostic. The user with a broken connection gets no diagnosis until they type /net help; the old alias now triggers only when typed.
- `nightly-rca/scripts/nightly-rca.sh:65` (new): 'last-green' takes the newest successful run of the workflow on any branch. A manual run of the nightly on a feature branch is then used as the last green baseline, and the input diff blames the wrong changes.
- `pr/verbs/address.md:215` (still open): The text tells consumer repos to use or extend their own pre-merge-check.sh, but both address.md and merge.sh always run the plugin's copy. A repo's own gate is never run, and the plugin's script does no pipeline verification despite the text saying it is the source of truth for it.
- `pr/verbs/address.md:215` (new): The verb tells the agent that repositories without the gate script fall back to a manual gate, and that consumers can change their own copy of it. The script runs from the plugin for every repository and the merge script always runs it, so an agent may skip the check or edit a file that is never used.
- `pr/verbs/address.md:298` (still open): The independent review, a required step before merge, names the agent type code-improvement-scanner, which the plugin does not ship. On a machine without a user-defined agent of that name the dispatch fails for an ordinary code diff; general-purpose is offered only for workflow or config changes.
- `pr/verbs/address.md:313` (still open): Findings from the review require invoking superpowers:receiving-code-review, a skill of another plugin that this plugin neither ships nor declares as a dependency, so the step cannot be followed where it is not installed.
- `pr/verbs/address.md:313` (new): The review step requires a skill from another plugin (and names a reviewer agent type this plugin does not ship) without declaring either or giving a fallback for a missing skill, so users without them cannot follow the step as written.
- `pr/verbs/address.md:414` (still open): After merging a PR that does not finish its task (the claim PR of the `free` flow, a /task stage or design PR, a claim-only or parked docs PR), step 3.4 sets the task's board status to Done. Only claim-takeover PRs are excepted.
- `quality-probe/scripts/probe.sh:111` (still open): max_fn_lines counts braces inside strings and comments and does not reset between files, so one unbalanced brace stretches a 'function' across the following files and the recorded number is far too large.
- `quality-probe/scripts/probe.sh:122` (still open): max_fn_lines is wrong when a function holds an unbalanced brace inside a string or comment: the function then runs to the end of the input (and over the following files).
- `rca/SKILL.md:1` (still open): unreferenced-script:midweek-add.sh
- `rca/scripts/action-plan.sh:110` (new): Asked for the plan after the retry has already finished (--retry-result pass or fail), the script prints RETRY again as the first action, and /rca says to run each action in order, so a failed job can be re-run a second time.
- `refresh/scripts/refresh.sh:46` (new): Refresh does not check cited paths that have no file extension (for example a script under bin/), so a removed one is not reported stale, although the skill says every cited repo path is classed.
- `refresh/scripts/refresh.sh:71` (new): A parked task cannot be refreshed: only the open and closed folders are searched, although reviving a parked task is when its citations are most likely stale.
- `refresh/scripts/refresh.sh:96` (new): Refresh compares the baseline with the local HEAD and neither the script nor the skill fetches or says to, so in a clone that is behind it reports that nothing changed and nothing is stale.
- `repo-conventions/scripts/lint_links.py:122` (still open): `--fix` replaces the first occurrence of the target string in the link. When the link text is the path itself, only the text is rewritten, the target stays broken, and the run reports success with exit 0.
- `repo-conventions/scripts/lint_paragraphs.py:128` (still open): The reported file:line is counted from the end of the frontmatter, so it is wrong for every task file.
- `repo-conventions/scripts/migrate-estimation-to-points.sh:65` (still open): A range such as `estimation: 1h-2h` is half converted to `1-2h`, which the lint rejects and a re-run does not repair.
- `repo-conventions/templates/DEPRECATIONS.md:7` (still open): A repo that copies the template as upgrades.md section 9 says, before it has any deprecation, fails the registry lint because of the example row.
- `repo-conventions/templates/design-doc.md:14` (still open): The template points the reader to a reference exemplar journal file to study that is not in this repo or a consumer repo, so it cannot be opened.
- `repo-conventions/templates/task.md:65` (new): The templates say 'scheduled:' is written only by the IPM and never by hand, while lifecycle.md has /task stage and /drive write it too, and the task lint tells the user to stamp it when work starts. In a repo that runs no IPM a reader of the template cannot tell how to clear that lint failure. design-doc.md line 52 says the same as the template.
- `repo/scripts/repo-sync.sh:182` (still open): '/repo sync <name>' with a name that matches several repos says no registered repo matches it, instead of listing the candidates, so the user is sent to rescan although the repos are registered.
- `repo/verbs/conventions.md:234` (new): The setup step still says env setup replaces a differing .envrc without asking. Since the mend a hand-written one is kept and an edited generated one is copied first, so the two texts contradict each other and a user may be warned off the step.
- `retro/SKILL.md:1` (still open): over its cap of 32768 bytes
- `retro/SKILL.md:187` (new): The focus-list grade divides actual hours by an estimate that is now story points. The IPM file's Est column is copied from the task's estimation (1, 2, 3, 5 or 8 points), while the retro compares it with PR created-to-merged time and flags ratios above 2x or below 0.5x, with examples in hours. A 1-point task merged after 6 hours reads as 6x over, so the estimation findings and action items are wrong. The hours-per-point figure that could convert is computed later (Phase 2c) and not used here.
- `retro/SKILL.md:392` (new): The quality-trend phase fetches each scoreboard with a shell variable for the owner that nothing sets. The settings are now read with 'ritual-job.sh setting <NAME>', which only prints the value; when the owner is configured in a .env file the command as written asks for 'repos//<repo>/...', fails, and the retro reports that no scoreboard is reachable.
- `retro/SKILL.md:406` (new): The remediation-chore step stages the new task with a reason string as a second argument, which /task stage rejects as a usage error. The step is also redundant: the Phase 4 task-creation steps it just used already added the queue row.
- `retro/scripts/compute-velocity.sh:138` (new): Velocity silently drops every task whose estimation has trailing text such as '2 (S)', a form the task lifecycle declares valid and the lint accepts, so points per week and hours per point are computed from fewer tasks or fall back to the bootstrap defaults.
- `retro/scripts/single-skill-rules.sh:37` (still open): Phase 4g runs the audit in the repo under review, but the script only reads <repo>/*/SKILL.md. In an ordinary repo with skills under .claude/skills it scans nothing and reports 'candidates: 0' as if clean.
- `session/SKILL.md:22` (still open): The design link points to dev/TODO, but the task file has moved to dev/JOURNAL, so the reference leads nowhere.
- `site/verbs/verify.md:37` (new): Step 2 says to make a clean worktree and run 'gh pr checkout <PR>' in it. When the PR branch is already checked out in the user's clone (the no-argument case, 'the current branch's open PR'), git refuses to check the same branch out twice. '--detach' is not mentioned.
- `site/verbs/verify.md:61` (new): A failing site build exits with the build tool's own code and no report. A build that exits 2 (usual for a type error) matches the table row 'a setting or a usage error: fix .verify-site.json', so the agent is sent to change settings instead of reporting a broken build.
- `site/verbs/verify.md:62` (new): The remedies the exit-code table gives cannot be followed: editing .verify-site.json to set another port, fix a setting or list routes (or adding the file) makes the checkout dirty, and the next run refuses with exit 5. Only a commit into the PR would pass, which the verb does not say.
- `skill-conventions/SKILL.md:11` (still open): skill-conventions still defers all generic skill-authoring rules to superpowers:writing-skills, which is not a declared or installed dependency; a user editing a skill is sent to a skill that is not there.
- `skill-conventions/scripts/skill_eval.py:55` (still open): Skill evals run unattended with Bash, Write and Edit pre-allowed, but only token variables are removed from the environment. The stored gh login, SSH keys and git credential helper stay usable, so a misbehaving eval can change real GitHub repos, although the text says the credentials are scrubbed.
- `slack/scripts/slack-notify.sh:30` (still open): When curl itself fails (network down, timeout, refused), /slack send exits with curl's code and prints nothing, although the function is documented to warn and be non-fatal.
- `slack/verbs/replies.md:77` (still open): In a headless run a bot that is not in the channel, or a bad token, looks like 'No standup thread found', so blockers answered there are taken as unanswered.
- `slack/verbs/replies.md:116` (new): The fallback for a stale thread reference searches the standup channel for the task id, takes the newest match and writes it over the stored reference. Escalations are posted to a separately configured channel, and standup summaries cite task ids, so the record can be permanently repointed at a standup message instead of the escalation thread.
- `slack/verbs/send.md:86` (new): The documented examples that post to the channel named 'cloud' are refused with the shipped channel list: nothing is sent unless the owner has added the name first, which the examples do not say.
- `support/lifecycle.md:18` (still open): The text promises that a delivering engineer can never accept their own delivery, but the gate only checks membership of the support-team list, so an engineer on that list can.
- `support/lifecycle.md:29` (still open): The documented way to reject an unlabeled issue at triage time fails: reject refuses an issue with no status label.
- `support/lifecycle.md:32` (still open): /support links takes an issue reference, but the worker needs an SBOM path and an entitlement label and no step says how to get them from the issue.
- `task/scripts/todo-list.sh:120` (still open): After '/task sweep' has resolved a dependency, '/task list' keeps warning about it and keeps telling the user to run sweep, which cannot clear it: list counts ids in struck-through lines of '## Dependencies'.
- `task/scripts/todo-list.sh:120` (new): A task whose '## Dependencies' names a parked task gets a permanent '/task list' warning telling the user to run sweep, which keeps parked dependencies by design and so can never clear it. This is separate from the struck-line case already known.
- `task/verbs/migrate.md:21` (still open): The documented 'owner/repo' form of the migrate target does not work without a registered local clone: nothing resolves it through GitHub.
- `task/verbs/migrate.md:82` (still open): The new command for removing the source queue row has no <skills-root> prefix and no 'bash', so run as written from the source repo it finds no such file.
- `task/verbs/stage.md:56` (still open): stage.md, top.md and bottom.md justify auto-merge by a 'dev/branch-merge-policy.md' that the repo conventions never create; /pr address takes the merge policy from dev/guidelines.md.
- `task/verbs/sweep.md:41` (new): Sweep's auto-close moves a finished task to dev/JOURNAL without re-syncing epic links, so an epic naming that task is left with a link to a file that no longer exists. Only the parking step says to run the sync; /task migrate's source-side move has no such step either.
- `task/verbs/top.md:67` (still open): Skills send the agent to dev/branch-merge-policy.md for the auto-merge carve-out and the 'full rule'. No such file exists here and no template creates it, so the rule cannot be read.
- `tools/ledger-tools.ts:151` (still open): job_start throws away the script's standard output. For a job's own start line (title and context only) ledger.sh start prints the local first-pass part of the brief where that lane is set up, so a job that uses the tool, as the rules say to prefer, never sees it.
- `translate/verbs/patent.md:10` (still open): The --target-lang option is advertised but no step uses it: translation, headings, file layout and the post-processor are English-only, so another value is silently ignored or cannot be processed.
- `verify-site/scripts/ensure-deps.sh:11` (new): If the Chromium download fails on the first run (after npm install succeeded), later runs skip the browser install for good, and the accessibility and responsive checks keep failing to launch.
- `workers-best-practices/SKILL.md:26` (new): The added 'Not for ...' note was inserted inside the bash block of the 'FIRST: Fetch Latest References' step. Running the block is a shell syntax error on that line, so the types fetch that the skill requires before any work never runs.

## Left out of the review

- `.claude-plugin/icon.png`
- `.gitignore`
- `.markdownlint-cli2.jsonc`
- `LICENSE`
- `_gh/go/VERSION`
- `_gh/go/go.mod`
