---
status: Done
estimation: 1
source: self-check 2026-12-31
type: bug
description: "A run deletes, posts or merges what nobody asked for"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261231-959746: A run deletes, posts or merges what nobody asked for

## Problem

- A step that reads as read-only, as a cleanup or as following a document acts further than what was ordered.
- `_worktree/self-isolate.sh:176` (medium; new, caused by the mending of 30 and 31 December): A regression from the cleanup mend: 'release' given the path of the main clone moves the whole clone (.git, stashes, unpushed local branches, linked worktrees under it) to the Trash when the main tree is clean and holds any git-ignored file. The main working tree passes _ws_registered, only-here checks only that tree and not its branches or stashes, and _ws_remove hands it to oh_trash. The older 'git worktree remove --force' refused a main working tree.
  - Checked: Sandbox run with a local Trash folder: release on the main clone (clean tree, one stash, unpushed branch, ignored .env) moved the whole clone there and exited 128. The function before the change used 'git worktree remove --force', which refuses a main tree.
  - **Done 2026-12-31**: `release` refuses a main working tree before any check or removal. A user will notice: given the clone itself it says why and exits 1. Same pattern: `only-here.sh remove-clone` removes clones on purpose, after it has read their branches and stashes. Found in review, older, not mended: a folder under `.claude/worktrees` that lost its `.git` file is read as the clone and goes to the Trash with its uncommitted files; `release .` from inside a worktree fails.
- `hooks/rm-guard.py:905` (medium; new): The delete guard trusts a variable assignment that may never run. After an if, case, loop, function body or && that sets the variable to a temp folder, the delete is allowed, although on the other way through the variable still names a real folder, which is then removed outright. Only a cd is checked for having surely happened.
  - Checked: Fed the guard the three commands plus case and function variants: all allow, while the same delete without the conditional assignment is denied.
- `ci/verbs/check.md:36` (medium; new): /ci check promises it is read-only apart from reports, posts and task files, but for a failed run that has a Slack alert it delegates to /ci alert, which tops the task and launches a background /drive (implements, opens a PR, merges). An unattended nightly check can so change and merge code, and only for runs that happen to have an alert.
  - Checked: Read ci check.md and alert.md: check hands alerted runs to alert with --no-rerun only, and alert step 6 starts a background drive; no line in either, in the rca or labrun reference, suppresses it for this caller.
- `actions/sync-tasks/sync.py:1252` (medium; new): A dry run of the task mirror posts a real comment on an issue when the last commit moved a task from PARKING to JOURNAL. Every other write is skipped in dry-run mode; this one is not.
  - Checked: Imported sync.py with MODE=dry-run and gh replaced by a recorder: _apply_move PARKING to JOURNAL still issued 'issue comment'.
- `hooks/terms-hook.sh:34` (medium; new): The prompt hook also reads background-job notifications, which arrive as prompts. A definition in a job's report (for example text it read on a web page) is handed to the model as 'stated by the owner ... Record it', with no question to the owner, so wrong or planted wording goes into the owner's permanent term list and into later job prompts. agent-pairing/terms.md says only the owner's typed words count, never job output.
  - Checked: Ran the hook with a throwaway profile on a made-up task notification: it says 'stated by the owner ... Record it'; the terms doc says job output never counts.
- `biz/verbs/review.md:26` (medium; new): The report sent to Slack contains sender and subject text written by anyone who mails the labelled address. /slack send takes its message only as a command-line argument, and nothing says to quote it safely. The report's own action lines wrap the subject in single quotes, which invites double quotes, where $(...) or backticks in a subject run as a command.
  - Checked: Read review.md, send.md and slack-send.sh: message is argument-only and no quoting rule is given; email-flag passed a subject with $(...) and backticks through unchanged. Harm still depends on the agent choosing double quotes; that step was not run.
- `drive/SKILL.md:314` (medium; still open since 2026-12-30, line as of f95e4da8): The Phase 3.1 Workflow template has a new agent design the change again from a one-line goal and passes only that new design to the implement stage. The design that was written in the task file, reviewed, merged and score-gated in Phase 2 is never given to the implementer, so the code can contradict the approved design. The extra design stage also costs a whole agent for work already done.
  - Checked: Read the Phase 3.1 template in drive/SKILL.md: a new design agent gets only a one-line goal and only its JSON reaches the implement and verify stages; the task file's approved design is never passed.
- `retro/SKILL.md:78` (medium; still open since 2026-12-30, line as of f95e4da8): The memory review hard-codes ~/.claude and matches project folders by substring of the repo name. Under a non-default profile (CLAUDE_CONFIG_DIR) it misses the real memory and works on another profile's; for a short repo name it pulls in unrelated projects' memories, which the next step says to delete immediately when judged stale, even in an unattended run.
  - Checked: retro/SKILL.md Phase 1b still lists ~/.claude/projects/*<repo name>*/memory, ignoring CLAUDE_CONFIG_DIR and matching by substring, and still says to delete stale memories immediately.
- `_session/migrate-isolation.sh:56` (medium; still open since 2026-12-30, line as of f95e4da8): The session-isolation migration ships one maintainer's own answers as defaults for every user: some task rows are moved into a personally named slot.
  - Checked: read migrate-isolation.sh: personal row keys, anchor names, org and text rules are still built in, and apply gives an unanswered row its default, which questions never asks about
- `check/verbs/skills.md:54` (medium; new): The reviewer rules say 'never use a real profile' but give no way to obey it. Plugin scripts take the profile from the inherited CLAUDE_CONFIG_DIR, so overriding HOME or CCXP_PROFILE_DIR does nothing. A reviewer that tries a bus command in its scratch folder renames the real profile's bus address and writes a session record into the real profile.
  - Checked: Sandbox: with CCXP_PROFILE_DIR and HOME overridden, bus init wrote into the inherited CLAUDE_CONFIG_DIR (a stand-in folder); the reviewer rules never mention that variable. Effect is reversible and needs a reviewer to run a profile-writing command.
- `hooks/rm-guard.py:845` (low; still open since 2026-12-30, line as of f95e4da8): The delete guard assumes every cd into a temp folder succeeds. In `cd /tmp/gone; rm -rf data` (or with a newline, or after `if ...; then cd /tmp/x; fi`, or `false && cd /tmp/x;`) the delete is allowed, but when the cd fails or does not run it removes files in the current folder, which can be the user's repository. Checked 2026-12-31: partly mended. The cases named here are now denied; `d=$(mktemp -d <template with a missing parent>); cd "$d"; rm -rf data` is still allowed.
- `hooks/rm-guard.py:888` (low; new): A cd inside a shell function is counted where the function is defined, not where it is called, so a later cd to a temp folder hides it: the delete after the call is allowed although it runs in the function's folder.
- `ci/verbs/nightly.md:13` (low; still open since 2026-12-30, line as of f95e4da8): /ci nightly promises to be read-only (no re-run, no push) and /ci check promises never to re-run a workflow, but both delegate to /rca, which re-runs the failed jobs for an infrastructure failure and files, queues and promotes tasks. A nightly publishing workflow can be re-run without the owner asking. Checked 2026-12-31: partly mended. The re-run is now off (`--no-rerun`); the delegated `/rca` step 6 still files and promotes a task, which commits, pushes and merges.
- `md-to-pdf/SKILL.md:33` (low; new): An existing PDF with the same name as the markdown file (for example a signed or hand-edited one) is overwritten and lost: the skill only says so, without asking or keeping a copy.
- `task/verbs/release.md:24` (low; still open since 2026-12-30, line as of f95e4da8): '/task release' never checks who holds the claim. It skips claim.md's free-claim check and the release command clears any holder, so releasing a task another session holds commits and opens a PR that removes their claim.
- `retro/SKILL.md:444` (low; new): The retro tells every run, unattended ones included, to run '/distill apply', which files tasks and retires decisions. The distill skill it calls says not to run apply against the owner's live decisions file unless the owner asked for it. The agent must break one of the two rules.
- `routine/scripts/run-routine.sh:79` (low; still open since 2026-12-30, line as of f95e4da8): /routine enable or disable rewrites the owner's profile routine file through a YAML load and dump, silently dropping all comments and hand formatting, with no backup.

## Wanted

- A delete, post, merge or write happens only for what the caller asked: `release` refuses the main working tree, a dry run writes nothing, read-only checks hand off nothing that changes code, text from outside is never the owner's word or shell input, and a test run cannot reach the real profile.

## Test that is red today

- BATS: `self-isolate.sh release <main clone>` moves nothing; `rm-guard` refuses a delete whose variable was set only on one branch of an `if`. Python: the mirror dry run makes no write call.

## Findings checked again (on main at b87e2bf9, by trial or by a test red on that code)

| Finding | Then | Now |
|---|---|---|
| `release` moves the main clone to the Trash | already mended by c45d4556 and 4ccc8703 (2026-12-31) | unchanged |
| a worktree folder without its `.git` file goes to the Trash; `release .` fails (noted in that review) | still there | mended, #1038 |
| delete guard: variable set on one way through | still there | mended, #1038 |
| delete guard: `cd` counted where a function is defined | still there | mended, #1038 |
| delete guard: `cd` into a temp folder assumed to succeed | partly mended; the `mktemp` under a missing parent was still there | mended, #1038 |
| `/ci check` hands alerted runs to a path that drives and merges | still there | mended, #1030 |
| `/ci nightly` and `/ci check` reach `/rca`, which files and promotes | partly mended (re-run off by 1448446a); the filing was still there | mended, #1030 |
| task mirror dry run posts a comment | still there | mended, #1030 |
| terms hook takes a job report for the owner's word | still there | mended, #1030 |
| `/slack send` takes outside text only as an argument | still there | mended, #1030 |
| `/drive` template never gives the approved design to the implementer | still there | mended, #1039 |
| retro memory step: wrong profile, other projects, unattended delete | still there | mended, #1039 |
| retro runs `/distill apply` unasked | still there | mended, #1039 |
| isolation migration ships one person's answers | still there | mended, #1039 |
| self-check rules give no way to stay out of the real profile | still there | mended, #1039 |
| `md-to-pdf` overwrites a PDF | still there | mended, #1039 |
| `/task claim release` clears anybody's claim (`release.md` is now `claim.md` §3) | still there | mended, #1039 |
| `/routine enable`/`disable` drop comments, no backup | still there | mended, #1039 |

No finding was wrong.

## Harmless deletes that still pass

1. `rm -rf /tmp/build`
2. `d=$(mktemp -d); touch "$d/a"; rm -rf "$d"`
3. `d=$(mktemp -d) && cp x "$d" && rm -rf "$d"`
4. `cd /tmp && rm -rf node_modules dist`
5. `d=$(mktemp -d "${TMPDIR:-/tmp}/job.XXXXXX"); cd "$d" && rm -rf out`
6. `d=$(mktemp -d); trap 'rm -rf "$d"' EXIT; make`
7. `if [ -d /tmp/old ]; then rm -rf /tmp/old; fi`
8. `set -e; d=$(mktemp -d); cd "$d"; rm -rf data`
9. `for i in 1 2 3; do d=$(mktemp -d); cp x "$d"; rm -rf "$d"; done`
10. `find /tmp/cache -name "*.pyc" -delete`

## Closed (2027-01-02)

Merged as #1038 (delete guard, worktree release), #1030 (read-only checks and text from outside) and #1039 (the rest).

Careful side taken, for the owner to change if wanted:

- The background CI rule, meant to act at once, still acts on a failed run that `/ci check` only reported.
- `/retro` reads this repository's memory only; other clones when the owner names them.
- The isolation migration ships no defaults at all.

Known and not mended:

- The delete guard allows, as it did before: under `set -e`, a function whose `mktemp` fails, called with `|| true`; `;&` and `;;&` fall-through in `case`; and a `cd` at the end of a loop body that a second pass would meet.
- Some callers of `slack-send.sh` still pass their text as an argument.
- `release --mine` releases a claim held by another worktree of the same clone, and refuses one made in a worktree since removed.

### Release notes

- The delete guard now refuses a delete whose folder is a temp folder on only one way through (`if`, `case`, a loop, `&&`), a delete after a function that changes folder, and a delete after `mktemp` under a folder that is not there. Everyday clean-up in temp folders still passes.
- Releasing a worktree keeps a folder that has lost its `.git` file, and `release .` works.
- `/ci check` and `/ci nightly` only report now and name the command to type. An alert they meet stays open for a full run.
- `slack-send.sh` can take the message from a file or standard input (`--message-file`).
- A job report or note can no longer add to your term list.
- A dry run of the task mirror writes nothing.
- `/drive` gives the approved design to the implementer.
- `/retro` reads this repository's memory only, deletes nothing unattended, and runs `/distill apply` only when you ask.
- The session-isolation migration fills in nothing by itself. If you made its review list with an earlier version and have not applied it, run the dry run again and fill in the `slot:` lines.
- `md-to-pdf` keeps a copy of a PDF before it overwrites it.
- `/task claim release` refuses a claim somebody else holds.
- `/routine enable` and `disable` keep your comments and leave a backup. A file whose layout cannot be changed in place is rewritten instead, with a warning and the old file kept.

No command, flag or setting was removed.

## Skills invoked

- `/task claim` and `/pr address` (steps followed with their scripts: claim, independent review, gated merge, close move).
