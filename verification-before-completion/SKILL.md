---
name: verification-before-completion
description: Use when about to declare work done, open a PR, merge, or close a task, or about to say "done", "ready", "green" or "fixed" without fresh evidence in hand
argument-hint: pre-pr | pr-loop | post-merge
---

# Verification Before Completion

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Claiming done is a claim about evidence, not about effort. Run the check,
read the output, then state the result. No "should work", no "looks right",
no success claim from a command you have not run in this turn.

Native replacement for `superpowers:verification-before-completion`, so
`/drive` and `/address-pr` carry no runtime dependency on `superpowers` for
this gate. It adds the three ccxp-specific checklists below.

## Argument

One mode, named by the caller (default `pre-pr`):

- `pre-pr`: `/drive` Phase 3.6, before opening the PR
- `pr-loop`: `/address-pr` §2.a, every iteration, before the merge gate
- `post-merge`: `/drive` Phase 7.0, from the merged-on-`main` view

## Workflow

### Iron rules (all modes)

1. Identify the command that proves the claim (test, lint, `grep`, `gh pr checks`).
2. Run it fresh, in full, in this turn. A rerun of a different, narrower command does not count.
3. Read the whole output and exit code. Count failures; do not skim for green.
4. Only then state the claim, with the evidence (the command and its result).
5. Words that mean you have not verified: "should", "probably", "seems", "I believe". Replace each with a run or drop the claim.
6. A subagent's "done" is a claim too: read the diff yourself.
7. Cannot run it (no runtime, hangs, needs a secret)? Say so plainly in the report. Never imply it passed.

### Mode `pre-pr`

- **Done criteria**: open the task file; for each `## Done criteria` and test-plan item run the named check and tick only what you ran. A criterion with no named check is vague: fix the design line first.
- **Tests**: run every test the task names, plus the related suite files (`tests/<area>*.bats`). Let a run finish before reporting it. When the full run is known to hang, run the related files and say that.
- **Regression shape**: a bug fix has a test that failed before the change; confirm you saw it red (or say you did not).
- **Surface sweep**: grep the repo for the old name, flag or path you changed (`grep -rn`); every hit is updated or consciously left.
- **Gates**: lint, skill score, `claude plugin validate .`, and the Phase 3.7 doc check, each with its output read.
- **Diff review**: `git diff origin/main...HEAD --stat`, then read it. Anything unexpected (extra file, debug line, secret) goes before the PR.
- **Docs-class change**: lighter: markdown lint, link and anchor check, frontmatter validity. Still run them.

### Mode `pr-loop`

Fresh on every iteration, since each push invalidates the last look.

- **CI really ran**: `gh pr checks <n>`. A skipped, cancelled or neutral required job is not a pass; a path-filtered job that never started is not a pass. Name any required check missing from the list.
- **Test-plan boxes**: every `- [ ]` in the PR body is run and ticked, or reported as unverifiable. A box ticked by reading the diff is not verified.
- **Body vs diff drift**: re-read the PR title and body against `gh pr diff`. Claims about files, counts or behavior the diff does not show are fixed in the body (or the code).
- **Commit claims**: a commit message that says "fixes X" has a check that X is fixed.
- **Post-merge needs**: a change to a workflow, manifest or build script that cannot be dispatched from the branch (new workflow, not on `main` yet) is listed as a post-merge item with the exact command, never claimed verified.
- **Fresh head**: the review and the checks cover the current head sha, not an earlier one.

### Mode `post-merge`

Run from `main` after the merge; the "7.0 close sweep".

- **Landed**: `git checkout main && git pull`, then confirm the change is on `main` (`grep` for the new file or line), not just that the PR says merged.
- **Done criteria on main**: rerun the cheapest check per criterion against `main`.
- **Loose ends**: a hub journal-move PR still needed (cross-repo); the source GitHub issue open; the claim not cleared (`verify-close.sh`); unchecked "Done when" items.
- **Post-merge dispatches**: run each item the PR deferred (new workflow dispatch, release step), or file it as a task with the command.
- **Follow-ups**: every "later" you wrote has a task id in `## Closed`.
- **Surprises**: a rule worth saving (memory, `gotchas.md`) from this task, or a decision to record.

## Important Notes

- Stop conditions: a check that fails is a finding, not an obstacle to word around. Report it, fix it, rerun the whole check.
- Not a measurement tool: scoring lives in `design-score` and `quality-probe`; this skill gates the claim, it does not score.
- Done means the evidence is in the report. If it is not there, it was not run.
