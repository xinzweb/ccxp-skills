---
status: Done
estimation: 3
source: owner conversation 2026-12-22
type: feature
related: T20261220-264787, T20261220-263280
description: the safe fast-forward of the session's own clone also runs during the session, not only at its start
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261222-179589: Keep the session's clone up to date during the session

## Problem

- **Type**: feature
- Owner, 2026-12-22: "well, last time, I said to improve the ccxp after each commit, we also refresh the repo clone used for the session. in this case, the '<a private repo>' session is 52 commits behind, why?"
- Owner, 2026-12-20: "i kept running the \"sync ...\" prompt, anyway to automate it as part of the ccxp workflow?" and "706 on by default, file it".
- Only the `SessionStart` hook (`hooks/session-brief-hook.sh`, `sb-autosync`) and a typed `/repo sync` call `repo/scripts/repo-sync.sh`.
  - A session that lives for a day is never synced again, although the clone stays clean and on its default branch.
  - The HUD already shows the behind count; nothing acts on it.

## Design

- **Triggers** (verified with `claude` 2.1.355 and a probe hook on every candidate event):
  - `UserPromptSubmit` fires in the main session for a typed prompt and again when a background sub-agent or a background shell command reports back.
  - `SubagentStop` fires too, but adds nothing the report-back does not, so it is not used.
  - A merge made inside a long turn has no prompt after it: `/pr address` calls the sync at the end of its merge step.
- **One script**, `repo/scripts/session-sync.sh` (`hook`, `start`, `merged`), decides when; `repo-sync.sh` still does the only write.
- **Targets**: the start folder of the session (`CLAUDE_PROJECT_DIR`, or the registered folder for `merged`) and its active repo.
  - The start folder, not the current one: a `cd` into a job's clone changes nothing.
  - A linked worktree is never touched.
- **Limits**: hook entry is `async`, so no prompt waits; per clone, one lock and one check every 3 minutes (state in `<profile>/state/repo-sync/`); `git ls-remote` first, and nothing else happens when the default branch has not moved.
  - `merged` skips the 3-minute limit (a merge is known to have landed) and keeps everything else.
- **Messages**: a lasting skip (dirty, other branch, diverged, untracked clash) is said once per session and reason; a busy `index.lock` or a failed fetch is quiet.
- **Safety** added to `repo-sync.sh`: status without optional locks, no autostash, never overwrite an ignored or untracked file, skip while `index.lock` exists or a merge, rebase, cherry-pick, revert or bisect is unfinished.
  - Branch, tree and these are checked again after the fetch, right before the merge.

### Alternatives rejected

- A timer or a watcher process: more moving parts, and it fires when nothing was merged.
- `SubagentStop` as well: duplicates the report-back and also fires for Claude Code's internal agents.
- A sync from `merge.sh` itself: its tests would reach the real session registry.

## Test plan

- [x] `tests/session_sync.bats` (32 tests): moved origin, not moved, rate limit, off switch, dirty, other branch, diverged, lock present, two at once, untracked and ignored clash, worktree, `cd` into a job clone, active repo, other account, merge step.
  - Added after review: a branch switch or detach during the fetch, a git operation in progress, the macOS watchdog, the merge step in a job and behind a running hook.
- [x] Whole bats suite, `markdownlint-cli2`, the repo-checks linters and `claude plugin validate .`.
  - Three tests outside this change failed on the dev host only: one needs `GH_CONFIG_DIR` unset, two passed when run alone.
- [x] Real proof (`claude` 2.1.355, throwaway bare origin and clone, default 3-minute limit).
  - The plugin was loaded from the branch with `hooks.json` cut down to the register, session-start and sync hooks, so nothing else wrote into a profile.
  - A commit pushed 45 s into the session left the clone as it was; it fast-forwarded when the background job reported back, 3.5 minutes after the start.
  - With the clone made dirty, the skip line reached the model on the report-back turn; the edit stayed and nothing was stashed.

## Done criteria

- A session's clean clone follows origin during the session; `CCXP_AUTO_SYNC=0` turns it off.
- Fast-forward only; never stash, reset, rebase, checkout, clean or prune.
- MINOR change: merged, no release, tag or version bump.

## Release note (next release)

- The session's own clone and active repo now follow origin during the session, not only at its start: after a background job reports back, at a prompt, and after `/pr address` merges. `CCXP_AUTO_SYNC=0` turns it off.
- `/repo sync` now skips a clone that has an `index.lock`, and never overwrites an ignored file.

## Closed (2026-12-22)

- Shipped in PR #843 (merged at 8cbcf497); all 13 checks passed on the reviewed head.
- Done criteria: the clone follows origin during a session (real proof above, repeated with the same result after the first review's fixes: a push at 45 s, fast-forward when the job reported back); `CCXP_AUTO_SYNC=0` and the fast-forward-only rules are covered by `tests/session_sync.bats` (32 tests); no release, tag or version bump.
- Four independent reviews. The first found that a branch switch during the fetch could be fast-forwarded; the clone is now checked again right before the merge. The last was a clean bill.
- Not verified: an interactive terminal session (the real proof used `claude -p`), and it takes effect only after the next release is installed.
- Known limit: a detached `claude --bg` job that neither messages the session nor merges through `/pr address` reaches the clone at the first prompt after the 3-minute window.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): one new script of about 200 lines plus the safety checks in `repo-sync.sh`; the added notes are "sourced file not followed" (SC1091).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, the tests were written first and seen to fail (not invoked through the Skill tool)
- Verification (`/check done`): done by hand: bats suite, CI, linters and the real proof; the skill was not invoked
- Diagnosing bugs (`/diagnose`): no
- Receiving code review (`superpowers:receiving-code-review`): not invoked; every finding was fixed or answered on the PR
