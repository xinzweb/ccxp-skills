# Tests: deterministic, and what CI runs

A test is deterministic when the same code always gives the same result. A nondeterministic ("flaky") test depends on who wins a race, on how fast the machine is, or on the time of day.

## Five rules

1. **A test never races the program.** Hold the program still before the test acts: a long interval, a fake clock, a stub.
   - PR #875, `tests/idle_watch.bats` "a moved state folder ends the watcher": `CCXP_IDLE_SECONDS=300`, so the folder cannot be moved in the middle of a pass.
2. **Wait for a condition, with a limit, never for a fixed time.** Use a loop like `_until`, not `sleep 2.5`, and wait for the thing you need, not a sign that usually comes with it.
   - The same file, "a changed usage mode ends the watcher": `_checked` took the lock for a finished pass (main run 51991849274); it now waits for the pass itself.
3. **When the timing is hard to reach, test the rule with a direct call.**
   - "a pass makes no state folder: one moved just before it stays gone" calls `iwt-pass` once on a missing folder.
4. **Time comes from a variable, never from the wall clock.**
   - `tests/hud_data.bats` "usage_mode carries usage-mode.sh's mode" sat on the edge of a second (run 51763619519, test 522); it now sets `HUD_RATE_NOW`.
5. **A red test may be right: look for the race in the program first.**
   - PR #874: a watcher pass made the moved state folder again. The defect was in `idle-watch.sh`, not in the test.

Never add a retry or skip a test to get green.

## What CI runs on a pull request

- `tests.yml` starts on every pull request. The slow jobs are skipped only when every changed file is a task note or plain doc (`.github/scripts/needs-tests.sh`).
- A bats file that scans the whole tree or reads a task note carries `# reads-task-notes`; CI runs it on every pull request.
- `all-tests` is the one result: red when any job it needs failed, was cancelled or is missing. `/pr address` does not merge without it.
- `repeat-changed-tests` runs each new or changed bats file, and the files that name a changed script, again and again under load for about 5 minutes. One failure is red.
  - A green repeat is not proof: a race with a wide margin can pass 200 times. The five rules are the real guard.
  - Run it yourself on a committed branch: `python3 .github/scripts/repeat-tests.py --base origin/main`.
- A test file that no job runs fails `tests/ci_workflow.bats`: add a new Python or Go test to `tests.yml`.
