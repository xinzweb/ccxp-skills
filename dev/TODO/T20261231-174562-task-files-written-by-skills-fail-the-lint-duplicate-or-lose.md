---
status: Open
estimation: 1
source: self-check 2026-12-31
type: bug
description: "Task files written by skills fail the lint, duplicate, or lose links"
---

# T20261231-174562: Task files written by skills fail the lint, duplicate, or lose links

## Problem

- Skills describe task files and schedule stamps by hand instead of through the `/task new` rules and scripts.
- `retro/SKILL.md:340` (medium; still open since 2026-12-30, line as of f95e4da8): Retro action items are to be written as legacy bullet metadata (and with the retired Blocks field) instead of YAML frontmatter. Such files fail the task lint, so the PR goes red; the schedule stamp two steps later silently does nothing; and velocity skips them because it reads frontmatter estimation only.
  - Checked: Phase 4 step 2 still asks for metadata bullets including Blocks. A bullet-style file fails lint_tasks.py (no frontmatter) and stamp-scheduled.sh leaves it unchanged with exit 0; compute-velocity.sh reads frontmatter estimation only.
- `rca/SKILL.md:147` (medium; still open since 2026-12-30, line as of f95e4da8): The task file is written by hand with only 'the RCA findings': no frontmatter, status, estimation or title rule. Such a file fails the task lint on the queue PR. The caller doc claims this step follows the /task new procedure, which it does not mention.
  - Checked: rca/SKILL.md step 6.2 still says only 'with the RCA findings'; lint_tasks.py rejected such a file for missing frontmatter; ci/verbs/alert.md says step 6 is the /task new procedure.
- `rca/SKILL.md:139` (medium; still open since 2026-12-30, line as of f95e4da8): A CI-failure job ends with two tasks for one failure: /rca files a task and tops it, then the job prompt says to file a task with /task new and top that.
  - Checked: Read ci-failures.sh prompt and ci-failure.md: step 1 runs /rca (which files and tops a task), step 2 still says file a task with /task new and top it.
- `rca/SKILL.md:70` (medium; still open since 2026-12-30, line as of f95e4da8): Every new run of a failure that stays Unconfirmed files and tops another instrumentation task, because nothing looks for the earlier one.
  - Checked: Read rca/SKILL.md 3.5, 6, 7 and ran action-plan.sh: unconfirmed always prints TASK kind=instrument and PROMOTE, refuses --kb-task-open, and nothing searches for the earlier task.
- `ipm/SKILL.md:91` (medium; still open since 2026-12-30, line as of f95e4da8): IPM is told that /task stage adds each nomination and its rationale to this week's stub under Candidates. /task stage only edits queue.md (a new task goes to the bottom), so tasks staged for the iteration never reach the IPM candidate pool through the stub and their reasons are not recorded.
  - Checked: ipm/SKILL.md says /task stage appends candidates and rationale to the stub; stage.md and queue-op.sh edit only queue.md and write no journal stub.
- `_taskid/epic-links.sh:126` (medium; still open since 2026-12-30, line as of f95e4da8): Adding the first member to an epic that has no member line yet fails with no message and writes nothing (/task new runs this when a task names an epic).
  - Checked: epic-links.sh add on an epic with only a '## Members' heading exited 1 with no message and left the file unchanged
- `_taskid/epic-links.sh:126` (medium; still open since 2026-12-30, line as of f95e4da8): Adding the first task to an epic that has no member lines fails with exit 1 and no message. new.md says a non-zero exit means the epic file does not exist, so the user is told the epic is missing and the task is not linked.
  - Checked: Ran 'epic-links.sh add' on an epic with an empty Members section: exit 1, no message, file unchanged; new.md still reads non-zero as 'no epic file'.
- `task/verbs/migrate.md:46` (medium; still open since 2026-12-30, line as of f95e4da8): Migrating a task that depends on a task staying behind loses the dependency: only tasks depending on it are checked. In the target repo the next '/task sweep' removes the depends_on entry without asking and strikes it as 'Resolved', although the blocker is still open, so the task can be auto-picked.
  - Checked: Dry run accepted migrating a task whose depends_on stays behind; in the target, sweep apply --phase 2 then dropped the entry without asking.
- `distill/scripts/persona-review.sh:238` (medium; still open since 2026-12-30, line as of f95e4da8): Without --repo the script reads tasks and origin/main from the plugin's own directory. /distill and /retro run it without --repo, so tasks already open in the working repo are proposed again (duplicates filed), and in an installed copy, which is not a git repo, retire-enforced can never retire a file target.
  - Checked: repo still defaults to the plugin folder and neither skill passes --repo by default: from a working repo, 'tasks' printed 'file' for an already open task, and retire-enforced on a non-git plugin copy left an on-main file 'pending'; --repo fixed both.
- `_ipm/stamp-scheduled.sh:84` (medium; new): When the newest committed IPM is last week's (normal, since /ipm is optional), both modes are one week early: 'current' stamps the Monday of the week already closed, and 'next' stamps this week's. A new follow-up task then shows up at once as an undrained leftover in the iteration drain check. The 14-day bound trusts a file that is 7 to 14 days old.
  - Checked: Ran with a committed IPM file one week old: current stamped last week's Monday, next stamped this week's, and the drain check then listed the 'current' task and exited 1.
- `lifecycle.md:152` (low; still open since 2026-12-30, line as of f95e4da8): 'Creating a Task' says to write metadata as markdown bullets; the same file and the template require YAML frontmatter, and the lint rejects a bullet-style file. Step 3 also points to 'the table above', and there is no estimation table.
- `task/verbs/track.md:63` (low; still open since 2026-12-30, line as of f95e4da8): Tracking a URL whose task is parked files a duplicate: the duplicate check searches dev/TODO and dev/JOURNAL but not dev/PARKING.
- `task/verbs/new.md:79` (low; still open since 2026-12-30, line as of f95e4da8): Every task file filed by '/task new' gets a stray skill-loader note ('<skills-root> = this skill's Base directory ...') between its title and '## Problem', because the line sits inside the body template.
- `repo/verbs/conventions.md:66` (low; still open since 2026-12-30, line as of f95e4da8): The canonical rules that '/repo conventions' prints list too few allowed task frontmatter keys and call every other key a violation. Following them would remove or refuse valid keys, including needs, tier, when, person, type and the claim keys the tooling writes (claimed_role, claimed_session, claimed_takeover_from).

## Wanted

- Every skill files a task through one path that writes frontmatter, looks for an open twin first, and keeps epic links, dependencies and the week right.

## Test that is red today

- BATS: the first member of an epic with no member line is added; a migrated task keeps its dependency; `stamp-scheduled.sh current` gives this week when the newest IPM is last week's.
