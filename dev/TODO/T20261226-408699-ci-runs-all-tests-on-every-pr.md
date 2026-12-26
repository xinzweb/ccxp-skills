---
status: In Progress
estimation: 1
type: chore
source: owner, 2026-12-26, after PR #874 passed its checks and then turned main red
description: A CI pipeline that runs all the tests during a PR
claimed_by: cc1-9f320372:f20a84ebf9eb06b6
claimed_role: interactive
claimed_session: 6dc8b215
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
- Job `changes` runs `.github/scripts/needs-tests.sh`: heavy jobs are skipped only when every changed file is in the ignore list.
  - Ignore list: `dev/TODO/`, `dev/JOURNAL/`, `dev/PARKING/`, `dev/EPICS/`, `dev/ROADMAP.md`, `LICENSE`.
  - Unknown path, empty list or a failed look: run everything.
- Job `all-tests` (`if: always()`) runs `.github/scripts/all-tests.sh` over `toJSON(needs)`.
- `local-fence` becomes a job of `tests.yml`, so it has no path filter and `all-tests` covers it.
- Job `repeat-changed-tests` runs `.github/scripts/repeat-tests.py`: changed bats files (then the bats files naming a changed script) at `--jobs 8` with CPU load, up to 50 passes in about 5 minutes; the first failure is red.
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

- [ ] No `paths:` in `tests.yml`; skip only by the ignore list (`tests/ci_workflow.bats`).
- [ ] `all-tests` is red for a failed, cancelled, skipped-without-rule or missing job (`tests/ci_workflow.bats`).
- [ ] A racy new test turns the PR red (trial PR, linked under Closed).
- [ ] A test file run by no workflow fails a test (`tests/ci_workflow.bats`).
- [ ] The merge gate refuses a PR with no `all-tests` result (`tests/pre_merge_check.bats`).
- [ ] Five determinism rules in `dev/guidelines.md`; a follow-up task holds the fixed-sleep count.

