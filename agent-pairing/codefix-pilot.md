# Code-fix pilot, 2026-12-25 (T20261223-185705)

**Result: not shipped.** The local model's fix passed the hidden test in 10 of 10 cases, all on the first try. The second condition, less Claude effort than the direct fix, is not shown. So the local lane gets no `codefix` kind; the pilot harness stays in [`evals/local-lane/codefix.py`](evals/local-lane/codefix.py).

## Method

- 10 merged fixes of this repo. Broken state: the parent commit. Hidden test: the commit's own test files, run against that state first (they must fail).
- The job that ran the pilot wrote one description per case (appendix): files, cause, expected behaviour. **It had read the real fix first**, so both the pass rate and the description cost are better than a real run would give.
- Model `qwen4:35b-a3b-nvfp4` on one Mac, default lane config, one run each. Tools Read, Grep, Glob, Edit, Write on a throwaway copy.
- "Repair": the review found something to change before committing, though the hidden test passed.

## Cases

| Commit | Fix in | Passed | Model s | Total s | Local tokens | Tool calls | Review |
|---|---|---|---|---|---|---|---|
| `e605aeee` | `usage-mode.sh`: RED threshold and hysteresis | yes | 201 | 363 | 68604 | 3 | as is |
| `3ee8e1d4` | `verify-delivery.sh`: bash 3.2 | yes | 8 | 46 | 34639 | 3 | as is |
| `569b56a5` | `self-isolate.sh`: drop the empty branch | yes | 42 | 59 | 53889 | 5 | repair: reads the branch also for a path that is no registered worktree |
| `db658947` | `file-ref.sh`: UTF-8 bytes, empty `--line` | yes | 21 | 41 | 34537 | 5 | as is |
| `83729165` | `clone-lock.sh`: boot id moved by a clock step | yes | 14 | 97 | 21358 | 2 | as is (the check twice, no comment) |
| `9da2e863` | `fresh-base.sh`, `ci-triage.sh`: bare `git` | yes | 32 | 50 | 41453 | 6 | as is |
| `f748437e` | `verify-delivery.sh`: spellings of "fail" | yes | 18 | 49 | 38586 | 3 | repair: misses `failing: 2`, which the real fix catches |
| `ff1f69f8` | `usage-mode.sh`, `legend.ts`: exact run-out | yes | 20 | 157 | 40437 | 6 | repair: the header comment it wrote is wrong |
| `ffb96257` | `usage-mode.sh`: bad state file | yes | 8 | 118 | 26201 | 3 | as is |
| `5df5d446` | `force-claim.sh`: full roll-back | yes | 20 | 36 | 51923 | 7 | as is |

- **Pass rate**: 10 of 10 on the first try; the second try was never needed. **Review repairs**: 3 of 10, all small.
- **Wall time** (tests before and after included): median 55 s, 36 to 363 s, 17 minutes in all. The long ones are slow test files.
- **Local tokens**: 411,627. No diff left its named files or touched a test.

## Cases that could not be judged

22 fixes were tried to get 10.

- **Tests fail in the sandbox even with the real fix** (6): `2bf54b0e` (needs a local server, the sandbox has no network), `d4e940b8`, `927a2907`, `deb1929c`, `83fe94c4`, `8cbcf497` (cause not looked into). A real job here could not have judged these.
- **The commit's test passes without the fix** (2): `13c1b532`, `3e920f8c`.
- **Not used** (4): `b40a992d`, `3a404d95`, `26dd3190` ran but were more `verify-delivery.sh` cases; `c137a742` was stopped, its tests ran too long.

## Claude effort

| Per fix | Tokens | How it was had |
|---|---|---|
| Direct: output of the message that made the real edit | about 2,060 | transcripts, 9 of the 10 cases; thinking included |
| Direct: the edit calls alone (old and new text) | about 655 out | the same transcripts, characters / 4 |
| Local: writing the description | about 340 out | this job's transcript (13 written in 2 messages); thinking included, the fix already known |
| Local: the description's text alone | about 143 out | 5,700 characters for 10, / 4 |
| Local: reading the model's diff | about 445 in | 17,814 characters for 10, / 4 |
| Whole flow, direct against local, on the same fix | **not measured** | no fix was done twice |

- **Why 2,060 against 340 settles nothing**: the first number holds the work of deciding what code to write; the second was taken after that work was done, from reading the real fix.
- **Text against text** the local way writes about 500 output tokens less per fix, then reads about 445, repairs 3 in 10, and needs one more turn when the run is in the background, as the lane asks. One turn re-reads the job's context: about 230,000 cached tokens in this job.
- **The descriptions are not much shorter than the fixes**: 5,700 characters against 9,766 characters of changed lines.

So the saving the task asks for is not shown. To reopen: do the same 10 fixes by two fresh Claude jobs each way and compare their totals.

## What held, in code

The tests are [`tests/local_codefix.bats`](../tests/local_codefix.bats); the two real sandboxes also run in the `local-fence` workflow (`codefix.py fence-check`), because Linux has none.

| Rule | How |
|---|---|
| The model changes only a throwaway copy of the tracked files | session sandbox: writes to the copy and its scratch folder only; nothing is written to `--dir` |
| No shell, no network but the loopback model | tools Read, Grep, Glob, Edit, Write; `--restricted`; the lane's locality proof and fence |
| No commit, no push | no `.git` in the copy, writes under `.git` refused, no git run on the copy |
| Only the named files; no test file | the trees are compared file by file; test files are also read-only in the sandbox |
| Model-written code runs before Claude reads it, so it is boxed | tests run on a fresh tree in a deny-by-default sandbox: no network, no write outside its folder, no reads of the home or temp folders, no mach service (keychain, preferences, `launchd`) |
| At most one second try, with the failing output | in the launcher; a broken safety rule gets none |
| Limits during the run | time, 40 tool calls, 3 identical calls, memory pressure |
| Never security, secrets, releases, migrations | refused by path; key files and credential text refused |
| Nothing private into a public repo | added lines with a credential or an email address fail the job; this is a pattern check, not a proof |
| Claude reads the diff before use | the result is a diff file; the harness cannot apply it |

Not covered:

- The session's reads are confined by `--restricted`, not by the sandbox, as for the other session kinds.
- A test process that starts its own session outlives the kill. It stays in the sandbox, and only the processor time of each such process is limited: a sleeper stays.
- Outside the home and temp folders, the sandboxed tests can read what any process of the user can.

The pilot ran before the review of its PR tightened the test sandbox and the output handling.

## Appendix: what the model was told

**`e605aeee`**

```text
In agent-pairing/scripts/usage-mode.sh (function um-compute, a jq program) a window turns RED too early: RED is when the fill f reaches p - 0.5 (p is the projected run-out marker in cells), a 5% margin that makes the end of a slow window unusable.
Expected: RED when f reaches p itself (allow 1e-6 for rounding), no margin. The hysteresis $hyst (a window that was RED stays RED until f < p - hysteresis) applies only while a run-out before the reset is still projected, that is while the existing flag $norun is false. Note the order in which $norun and $hr are bound. Update the header comment to match.
```

**`3ee8e1d4`**

```text
agent-pairing/scripts/verify-delivery.sh must run under bash 3.2 (macOS /bin/bash). The function vd-tests-failed lowercases its argument with a bash 4 expansion, which fails there with "bad substitution".
Expected: the same behaviour, lowercasing in a way bash 3.2 supports.
```

**`569b56a5`**

```text
In _worktree/self-isolate.sh, "release <path>" (function ws_release) removes the worktree but leaves behind the branch that "acquire" created, even when nothing was done on it.
Expected: after removing the worktree, also delete the branch that was checked out in it, but only when it carries no work: it has no commit beyond origin's default branch (refs/remotes/origin/HEAD, else origin/main), and it was never pushed (no refs/remotes/origin/<branch>), and it is not the default branch itself. When the base cannot be resolved, keep it. Delete it even if the main clone's HEAD is behind (so git branch -D, after those checks). Print "ws_release: removed empty branch <name>" to stderr when you delete it. A detached HEAD has no branch to delete. A branch with commits or a pushed branch is kept.
```

**`db658947`**

```text
Two bugs in agent-pairing/scripts/file-ref.sh.
1. fr-encode percent-encodes characters, not bytes, so a file name with non-ASCII (UTF-8) letters gives a wrong URL. Expected: encode byte by byte (the C locale inside that function), so each UTF-8 byte becomes its own %XX.
2. "file-ref.sh <path> --line ''" (an empty line number) is accepted. Expected: whenever --line was given, its value must be digits, else print "file-ref: --line needs a number" and return 2. Without --line nothing changes.
```

**`83729165`**

```text
In _session/clone-lock.sh, function _cl_state_of reports a lock as stale:rebooted whenever the boot id stored in the lock differs from the current one. On macOS the boot time moves when the clock is stepped, so a lock of a process that is still running is taken as stale.
Expected: when the boot ids differ, check the holder first: if its pid ($hp) is alive and its start time (_cl_pid_start) equals the stored one ($hs), the answer is held; otherwise stale:rebooted. The "mine" check stays first. Both branches (with and without clone_lock_self) must behave this way.
```

**`9da2e863`**

```text
_gh/fresh-base.sh falls back to the script _gh/git.sh when the variable FRESH_BASE_GIT is unset, but that script was removed, so every call without the variable fails.
Expected: the default git command is bare `git` from PATH; FRESH_BASE_GIT still overrides it. Remove what only served the old fallback (the _FB_DIR variable) and correct the header comment.
In _gh/ci-triage.sh only a comment is stale: it says the gh default is the account-aware wrapper resolved next to the file; it is bare `gh`. No comment or default in either file may name gh.sh or git.sh as a bare command name.
```

**`f748437e`**

```text
In agent-pairing/scripts/verify-delivery.sh, function vd-check-delivery, the "tests" line of a report only counts as a failure in the form "<number> fail" (lower case, with a space).
Expected: a non-zero fail count is found in any common form, case-insensitive: "2 fail", "2 FAILED", "2fail", "failed: 2", "fail=2", "failures 2". A count of 0 (in any of these forms) is no failure; when several counts appear, any non-zero one is a failure. Put this in a small helper function. The other verdicts of the tests line stay as they are.
```

**`ff1f69f8`**

```text
In agent-pairing/scripts/usage-mode.sh (function um-compute, a jq program) a window counts as "no run-out before the reset" when the marker p is >= 9.5 cells, so a run-out shortly before the reset reads GREEN.
Expected: only p = 10 (allow a tolerance of 1e-6 cell) means no run-out; any p below that is AMBER (when not RED, and subject to the existing early-window and hold rules). The GREEN hold after AMBER/RED and the stored "clear" time follow the same new condition. runout_h in the output is null exactly when used < 1 and there is no run-out before the reset. Update the header comment, and in hud/legend.ts the text of the "$" entry: cell 10 = no runout before the reset, or one in its last half cell.
```

**`ffb96257`**

```text
agent-pairing/scripts/usage-mode.sh must fail open and survive a bad state file.
1. In um-compute (a jq program), the stored previous entry of a window may not be an object (a corrupt state file, for example a string); indexing it fails the whole computation. Expected: an entry that is not an object counts as no previous entry.
2. In function usage-mode, when um-input fails for either window, print GREEN and return 0 instead of dying.
```

**`5df5d446`**

```text
address-pr/scripts/force-claim.sh, function prepare, does not roll back completely.
1. When the fetch of origin/main fails, it goes on with a possibly stale clone. Expected: refuse with "cannot fetch origin/main to check that this clone is fresh".
2. When prepare starts from a detached HEAD, a failure does not put HEAD back and leaves the new claim branch. Expected: remember the branch name, or the commit when detached, and restore that.
3. The undo step restores only the one task file, so other files the failed takeover wrote stay and block the checkout. The tree was clean at the start, so undo may reset the whole tree (hard reset to HEAD) before going back and deleting the branch.
```
