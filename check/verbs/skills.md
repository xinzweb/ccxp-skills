# Skill Self-check

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

The full review of the whole plugin: every skill of ours, the dispatcher persona and its guide files, hooks and shared scripts. Vendored skills are checked for two things only: do they load, do they clash with ours. What is proven becomes tasks without asking. **It mends nothing**: no code or text change, no merge of code, no release, no delete (the clone goes with `agent-pairing/scripts/trash.sh`).

`/retro` Phase 4c (one skill a week) stays; this is the whole pass, once a quarter (the `skills-quarterly` routine) or by hand.

## Argument

`skills [--repo <clone-url|path>] [--dry-run] [--only <unit,…>]`

- `--repo`: the skills repository. Default: `repository` in `<skills-root>/.claude-plugin/plugin.json`.
- `--dry-run`: run the whole way and print the tasks and counts; write no report and file nothing in the repo.
- `--only`: review just these units (skill names, `persona`, `hooks`, a `_lib` or old-skill folder name): a trial or a re-check. Its report goes to `skill-review-<date>-partial/`, and the next full run is never compared with it.

## Cost

A full run reads the whole plugin, so it starts only in `GREEN` usage (step 0).

- Measured on 2026-12-30 on 3 large skills (`drive`, `slack`, `routine`): one reviewer 219k `sonnet` tokens, one checker 224k, about 8 minutes; 21 findings, 10 proven `severe` or `medium`, 10 `low`, 1 dropped.
- The first full run (2026-12-30) took 19 reviewers and 7 checkers (171 `severe` or `medium` findings): at the trial's rate about 6 million `sonnet` tokens and an hour with 4 agents at a time, plus the session that files (an estimate).
- The script part costs no tokens and about 10 seconds. `--only` reviews a few units for a few hundred thousand tokens.

## Workflow

### 0. Wait while usage is short

`bash <skills-root>/agent-pairing/scripts/usage-mode.sh`. Anything but `GREEN`: say `self-check waits: usage mode <mode>` and stop; start no agent. Under `/routine` the schedule's `usage: green` already holds the run back; if the mode turned since the claim, record the step `failed` with that note, so the claim is released and the run comes back.

### 1. Fresh clone

- Clone the repository into a new folder under `/tmp` (never the user's own clone; a `--repo` path is cloned from its `origin`). Read its `CLAUDE.md` (or `.claude/CLAUDE.md`) and `dev/guidelines.md`.
- Without `--dry-run`, check that the `gh` account may push there; if it may not, stop `needs-human` before any agent starts.
- Put every working file of the run in a scratch folder outside the clone (`<run>` below).

### 2. Script part (no tokens)

```bash
python3 <skills-root>/check/scripts/skills_check.py scan --repo <clone> --out <run>/scan.json   # --only a,b
```

- `findings`: scores under the baseline, broken paths and links, unknown commands, flags and verbs, deprecated names, switches and defaults no script has, sizes over their caps, scripts without tests, open feedback, lessons that came back.
- `batches`: what each reviewer reads (`by_unit`); `left_out`: shipped files, code included, that no reviewer is given (the pages of vendored and alias skills are not listed). `tasks`: the open and parked tasks. `previous`: mended, still open, new since the last record, the score trend, and `recheck` (reviewed findings of last time).
- Read the counts and the lists from the file with `jq`; do not load it whole.

### 3. Reviewers

First note `git -C <clone> status --porcelain --branch` and the status of the folder you were started in. One sub-agent per batch, `sonnet`, read only, at most 4 at a time. Every brief of this run, reviewer and checker, starts with these rules, the blanks filled:

```text
Read only: change, commit, post and delete nothing in <clone> or in any repository. To try something, make your own
folder under <run> and begin every command that writes with `cd <that folder> || exit 1`: a `cd` that failed once
put test repositories into the caller's repository. Never call GitHub, Slack or mail, and never use a real profile.
If a safety check blocks a command, stop that approach and say so; do not reword it or move it into a file.
Never delete with the shell: use <skills-root>/agent-pairing/scripts/trash.sh. Install and download nothing.
Run a test or script of <clone> only in your own copy of it (one has switched the clone's branch), and only as
`bash <skills-root>/check/scripts/throwaway-profile.sh <your folder> <command>`: plugin scripts take the profile
from the inherited CLAUDE_CONFIG_DIR, so setting HOME or CCXP_PROFILE_DIR alone does not keep them out of the real one.
```

The reviewer brief:

```text
Write your result to <run>/findings-<batch>.json.
Review these files of <clone>: <the batch's by_unit: each unit and its files>. Judge what a script cannot, in this order: correctness and
safety faults; rules that contradict each other between files; steps nobody can follow; steps that cost much and
bring little; text that should be a script. A `vendored` unit: only does it load, and does its trigger clash with
a skill of ours. Read a skill's scripts where its text relies on them. No style remarks.
Each finding: {"id":"<batch>-<n>","file":<path in the repo>,"line":<number>,"what":<what goes wrong for
the user>,"proof":<command run and its output, or the passage quoted>,"severity":"severe|medium|low","finder":"<batch>"}.
severe: data lost, a secret shown, something done that needs the owner's word, a core step that cannot work.
medium: a wrong result or a step that fails in a real case. low: the rest. Report only what you can prove.
For a file outside your list add "unit": the unit of yours that led you to it.
Name no person, machine path, account or private repo in `what`: it may be published.
Known already, do not report again: <the `previous.recheck` findings on these files, or none>
Write a JSON list (empty when you found nothing).
```

- When `previous.record` is false and a report directory exists, give one more reviewer that report's README: for each item of its fix-first and cross-cutting lists, mended or still open with proof. Its `<batch>` is `prev`; still open ones are findings like any other (`file` and `line`: where the fault, or the rule it lacks, is today), mended ones go to `<run>/mended-prev.md` and into the report.
- An agent with no result file 20 minutes after its start (watch for the file with `Monitor`, timeout 20 minutes) is stopped and started once more; after a second miss the report names its batch as not reviewed (or not checked).

### 4. Proof by somebody else

Every `severe` and `medium` finding, the script's included, and every `recheck` finding goes to a checker who did not find it: `sonnet` sub-agents, about 25 findings each. A checker has no lessons file and no profile log: for a `lesson-came-back` or a private `open-feedback` finding, put its words (`lessons.came_back`, `feedback_notes` of the scan) into the brief.

```text
Write your result to <run>/verdicts-<n>.json. For each finding below, try to show it is wrong: open the file at
the line, run the command in a scratch directory, look for the rule that covers the case. Write a JSON list, one
{"id":..,"by":"v<n>","verdict":"proven|refuted|unclear","note":<one line: what you ran or read>} per finding; when
it is real but matters less than claimed, add "severity":"medium|low".
proven only when you reproduced it or the quoted text says what the finding says; doubt is unclear.
The findings: <each one's JSON>
```

After the reviewers and again after the checkers, both statuses of step 3 must be as noted; say so in the report if not.

The `recheck` findings are already known to the gate by their ids: give each a verdict, nothing more. `proven` = still open, `refuted` = mended, `unclear` = kept on the record without a task.

### 5. Group and gate

- The gate decides what is kept, so run it (below) once without `--groups`: group all of `proven` in `gate.json`, and a `low_not_grouped` one only when it shares a cause with them.
- Group them by **cause**, not one task per remark, into `<run>/groups.json`, the most important first: `{"title", "cause", "findings": [ids], "wanted", "test", "existing_task"}`. `wanted` is the behaviour after the fix; `test` describes the test to write, red today.
- Search `tasks` in the scan for each cause. An open or parked task that covers it: set `existing_task`; it gets a line, not a twin.

```bash
python3 <skills-root>/check/scripts/skills_check.py gate --scan <run>/scan.json \
  --findings <run>/findings-b1.json --verdicts <run>/verdicts-1.json --groups <run>/groups.json \
  --out <run>/gate.json --record <run>/findings.json     # repeat --findings and --verdicts per file
```

Exit 1: fix what `problems` names and run it again. The gate drops and counts what nobody else proved, makes no task of a group with nothing proven in it (`low` ones stay listed), orders the tasks (severe first, then as in the file), allows at most 12 new ones and puts the rest in `rest`.

### 6. File the tasks and the report

With `--dry-run`: print `tasks`, `existing`, `rest` and the counts, and skip to step 7.

- One `dev/TODO/T<id>-<slug>.md` per entry of `tasks` (`/task new`'s file rules, no questions asked): `## Problem` with the proof (file and line), **Wanted**, **Test that is red today**; `source: self-check <date>`.
- One line under `## Problem` of each `existing` task.
- `dev/quality/skill-review-<date>/README.md`: counts (found, proven, dropped), mended, still open, new, the score trend, the tasks, one list of `rest` and the low findings, and the scan's `left_out`. Copy `<run>/findings.json` beside it. With `--only`, every `<date>` of this step ends in `-partial`.
- **The repository may be public.** A lesson's text, a usage note, a path or a name from this machine never goes into a task or the report: say what is wrong in general words. Before the push, `git add` the new files first (the lint reads only what git knows), then run `repo-conventions/scripts/lint_identifiers.py --all <clone>`, then `/check secrets` with `<clone>` as the current folder (it checks the one it runs in).
- Queue and land it, in the clone (no new task: skip `stage.sh` and `top.sh`; none severe: skip `top.sh`):

```bash
CCXP_NO_ACTIVE=1 bash <skills-root>/task/scripts/stage.sh T<id> T<id>     # all new ids
CCXP_NO_ACTIVE=1 bash <skills-root>/task/scripts/top.sh T<id> T<id>       # the severe ones, worst first
bash <skills-root>/_gh/land.sh --branch docs/skills-check-<date> --message "docs(tasks): self-check <date>" \
  --title "docs(tasks): self-check <date>" --body "Self-check report and the tasks it filed." \
  -- dev/TODO dev/quality/skill-review-<date>      # add a parked task file you gave a line
```

Then `/pr address <number>`: task files and the report only, so it may merge. Nothing else goes into that branch.

### 7. Tell the owner

At most 10 plain lines: what was found, proven and dropped; the tasks, severe ones first; what was mended since last time (the gate's `mended` and the scan's `previous.mended`); the score trend; where the report is. Trash the clone.
