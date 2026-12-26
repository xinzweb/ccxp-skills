---
status: Done
estimation: 1
type: chore
source: owner, 2026-12-26, after PR #874 passed its checks and then turned main red
description: A CI pipeline that runs all the tests during a PR
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261226-408699: A CI pipeline runs all the tests on every pull request

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: chore. Owner: "based on this feedback, I believe ccxp needs a CI pipeline to run all the tests during PR."
- `tests.yml` runs on every PR; one final check `all-tests` is green only when every needed job is.
- New job `repeat-changed-tests` runs new and changed bats files many times under load, before the merge.
- A test fails when a test file is run by no workflow; the merge gate no longer reads "no `all-tests` check" as passed.
- Design approved in-conversation 2026-12-26 ("can you do it?").

## Problem

- **The path filter is an allow list** (`.github/workflows/tests.yml:5-57`): a PR that changes only `_taskid/`, `_support/`, `_queue/`, `tools/`, `.claude-plugin/` and others runs no tests.
  - Of the last 200 merged PRs, 15 changed code or config and ran no tests (dispatcher's count, 2026-12-26).
- **One pass proves little for a new test**: PR #874 passed all 13 checks, then `tests/idle_watch.bats` "a moved state folder ends the watcher" failed on main (run 51969263988).
  - A second race of the same file failed on main after #881 (run 51991849274).
- **Test files nobody runs**: `repo-conventions/scripts/test_lint_links.py` and `test_lint_refs.py` are named in no workflow and no bats file (`tests/lint_refs.bats:3` only mentions one in a comment).
- **"No checks" reads as passed**: `address-pr/scripts/pre-merge-check.sh:69-70` prints "No CI checks (docs-only PR)", and `:59-68` does not treat a `cancel` check as failed.

## Context

- `main` has no branch protection; only the merge script waits for checks. Repo settings are not part of this task.
- Claim and journal PRs must stay fast (T20261207-272360).
- `.github/workflows/local-fence.yml` has its own path filter, so its job is outside any single final check.

## Solution

- `tests.yml` triggers on every PR and every push to main, with no `paths:`.
- Job `changes` runs `.github/scripts/needs-tests.sh`: the slow jobs are skipped only when every changed file is in the ignore list.
  - `lint-tasks`, `sync-tasks` and `notes-tests` always run: they read task notes. `notes-tests` is the bats files marked `# reads-task-notes`.
  - Ignore list: `dev/TODO/`, `dev/JOURNAL/`, `dev/PARKING/`, `dev/EPICS/`, `dev/ROADMAP.md`, `LICENSE`.
  - Unknown path, empty list or a failed look: run everything.
- Job `all-tests` (`if: always()`) runs `.github/scripts/all-tests.sh` over `toJSON(needs)`.
- `local-fence` becomes a job of `tests.yml`, so it has no path filter and `all-tests` covers it.
- Job `repeat-changed-tests` runs `.github/scripts/repeat-tests.py`: changed bats files (then the bats files naming a changed script) at `--jobs 8` with CPU load, for about 5 minutes shared by time; the first failure is red.
- `tests/ci_workflow.bats` checks that every test file is run by a job of `tests.yml` and that `all-tests` needs every other job.
- `pre-merge-check.sh`: where the repo has a workflow with an `all-tests` job, require that check to pass on the head; a `cancel` check fails.

Rejected:

- A longer allow list: the next new folder is forgotten again.
- `paths-ignore` on the workflow: a required check that never starts blocks the PR forever; a job-level skip still reports.
- A retry on failure: the owner forbids it; a single failure is a finding.

## Root cause

- The filter came with the public release (`5afe8358`, 2026-09-28) and grew one folder at a time: deliberate for speed, but the list was never checked against the tree.
- The "no checks" pass dates from the same commit: deliberate, for docs-only PRs, when a path filter could leave a PR with none.

## Repo file references

| File | Role |
|------|------|
| `.github/workflows/tests.yml` | the test pipeline |
| `.github/workflows/repo-checks.yml` | scans on every PR |
| `.github/scripts/bats-shard.sh`, `run-bats.sh` | shard split and bats runner |
| `address-pr/scripts/pre-merge-check.sh` | merge gate |

## Test plan

- bats for each new script (`tests/ci_workflow.bats`, `tests/pre_merge_check.bats`).
- Trial PR changing only `_queue/`: all jobs run. Closed, not merged.
- Trial PR with a deliberately racy new test: `all-tests` red. Closed, not merged.
- Trial branch without the ignored folders: the full suite stays green, so no test reads them.
- PR wall time under about 10 minutes, measured before and after.

## Done criteria

- [x] No `paths:` in `tests.yml`; skip only by the ignore list (`tests/ci_workflow.bats`).
- [x] `all-tests` is red for a failed, cancelled, skipped-without-rule or missing job (`tests/ci_workflow.bats`).
- [x] A racy new test turns the PR red (trial PR, linked under Closed).
- [x] A test file run by no workflow fails a test (`tests/ci_workflow.bats`).
- [x] The merge gate refuses a PR with no `all-tests` result (`tests/pre_merge_check.bats`).
- [x] Five determinism rules in `dev/guidelines.md`; a follow-up task holds the fixed-sleep count.

## Closed (2026-12-26)

- Shipped in PR #891 (it replaces #884, rebased onto main with no force push).
- Trials, all closed without merging, branches removed:
  - #885, `_queue/` only: every job ran and passed (run 51998277929). The old filter ran nothing for it.
  - #886, a race between timers 2 ms apart: all four shards passed, the repeat job failed on pass 2, `all-tests` red (run 51999753379).
  - #886, first try with a 30 ms margin: 50 passes without a failure (run 51998285451). A green repeat is not proof.
  - #887, tree without the ignored folders: shards and `notes-tests` passed; the only failures were in checks that always run (an exemption self-test in `lint-tasks`, the deprecation registry and the skill score in `repo-checks`).
  - #888, task notes only: slow jobs skipped, `all-tests` green in 1.5 min (run 51999759586).
- Time per PR run: before 6.7 to 8.5 min, after 7.4 to 9.8 min; the slowest bats shard still sets it.
- Not changed: repository settings. `main` has no required check, so only the merge script holds a red PR.
- The repeat job cannot give 20 passes to every file of a PR that changes many test files; it reports which got fewer.
- Follow-up: T20261226-801731 (fixed sleeps in the tests).
- Quality regression (shellcheck_info,max_fn_lines,file_loc): four new CI scripts and the gate's `all-tests` lookup add lines; the info note is SC2016 on the gate's existing GraphQL query, single-quoted on purpose.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests were written with the scripts, not first
- Verification (`/check done`): yes, by the trial PRs and the PR checks
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, the four review findings were right and were fixed
