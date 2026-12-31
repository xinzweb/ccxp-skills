---
status: Done
estimation: 1
source: self-check 2026-12-31
type: bug
description: "A secret or customer name gets past the checks"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261231-333234: A secret or customer name gets past the checks

## Problem

- Each secret or name check reads less than what is published or printed: the net diff instead of every commit and the index, unquoted paths only, first word only, a shell reading that an apostrophe or a hyphen derails.
- `pr/verbs/land.md:42` (severe; new, caused by the mending of 30 and 31 December): On a branch that already has an open PR, with commits made by hand and a clean tree, the commits are pushed to the PR with no secret check and no customer-name check: the step says to push and hand off, and the fail-closed secret check belongs to the grouping step, which is not run. A committed credential is published. The sibling no-PR state does require the secret check.
  - Checked: Read land.md and the assess code: ahead-pr goes straight to the push, while ahead-no-pr names the fail-closed secrets check. Only the advisory step 1.6 ('before pushing') could still be read as applying.
- `secrets-check/scripts/secrets-check.sh:65` (medium; new): The fallback reads only the net difference between the merge base and the working files. A token committed on the branch and removed by a later commit is reported clean, although pushing the branch publishes it in history. The names half of the same check does read every commit of the branch.
  - Checked: Throwaway repo with a made-up token committed then removed: 'clean (fallback grep set)', exit 0, while the branch log still holds it.
- `secrets-check/scripts/secrets-check.sh:65` (medium; new): Staged content is not read when the working file was changed after staging: a staged token is reported clean and the next commit includes it, although the header says staged changes are covered.
  - Checked: Staged a made-up token, overwrote the file unstaged: 'clean', exit 0, while the index diff still holds it.
- `secrets-check/scripts/secrets-check.sh:80` (medium; new): A fallback finding cannot be located. It gives no file name, only a position in an internal list of added lines that is never written out, so the user cannot fix what was found, and the skill tells the agent not to print the line.
  - Checked: Two new files with the made-up token in the second: the only location printed is 'added-line index 9', with no file name, and the list it indexes is never written out.
- `hooks/secret-guard.py:109` (medium; new): Reading an env file is not refused when its path is quoted, which is the usual way to write a path: the file's secrets are printed into the transcript.
  - Checked: Fed the guard the four forms: the bare env-file read is denied, the double-quoted, variable-quoted and single-quoted paths are allowed.
- `hooks/secret-guard.py:162` (medium; new): An apostrophe in a shell comment switches off the env-file and environment-dump checks for the rest of the command, because the statement splitter takes it for an open quote. A multi-line command with a comment such as "see what's configured" followed by a read of .env is allowed.
  - Checked: A comment holding an apostrophe lets the env-file read and the environment dump through; the same comment without one is denied.
- `hooks/heredocs.py:10` (medium; new): A heredoc whose end word holds a hyphen (such as END-OF-NOTE) is read as ending at a shorter word that never appears, so every later line of the command counts as heredoc text and the secret guard no longer checks it; the environment guard's /proc environ redirect check is lost the same way.
  - Checked: With an end word holding hyphens the env-file read, the token echo and the /proc environ redirect are all allowed; with EOF they are denied.
- `repo-conventions/scripts/lint_identifiers.py:76` (medium; new): A fine-grained GitHub personal access token (prefix github_pat_) passes the identifier lint, so 'conventions check' and CI report the structural checks as passed with a live token in a task or journal file.
  - Checked: Made-up values: the classic token shape is reported, the fine-grained one is not, and the --all run passes with exit 0.
- `secrets-check/scripts/secrets-check.sh:27` (low; still open since 2026-12-30, line as of f95e4da8): The fallback drops added lines whose own text starts with '+', so a token on such a line is reported clean. Checked 2026-12-31: untracked files are now flagged; tracked and staged changes are not.
- `gcpr/scripts/gcpr-prep.sh:243` (low; still open since 2026-12-30, line as of f95e4da8): The secrets check has no rule for GitLab personal tokens (glpat-), so one written outside a key=value form passes; the RCA reply scrubber in this plugin does know the prefix.
- `gcpr/scripts/sensitivity_check.py:84` (low; still open since 2026-12-30, line as of f95e4da8): A configured deny-list whose path is wrong or unreadable is treated like no list at all: the check is skipped with exit 0, so names go through.
- `pr/verbs/land.md:59` (low; still open since 2026-12-30, line as of f95e4da8): The customer-name check never sees the PR title or body. It runs at step 1.7, before any commit or PR text is drafted, and no later step re-runs it on the body built in step 6, so a private name written there is published unchecked.
- `hooks/secret-guard.py:304` (low; new): Printing an env file is refused only when the reading command is the first word of a statement. Behind sudo, then, do, a brace group or inside a command substitution that is echoed, it is allowed.
- `hud/scripts/lessons.sh:38` (low; new): With the sed that ships with macOS, the rule that masks 'sk-' API keys never matches (it does not know \b), so a key of that form shorter than 32 characters in a job's LESSON line is stored as it is, in a file whose entries are later promoted into skills or docs. Longer keys are still caught by the long-string rule.
- `customer-support/scripts/deliver_gate.sh:28` (low; still open since 2026-12-30, line as of f95e4da8): When a partner download link fails the delivery check, the full URL, entitlement token included, is printed to the terminal and transcript; the URL is also passed to curl on the command line. The sibling scripts mask such URLs and forbid both.

## Wanted

- Every path that publishes or prints runs the check over all it publishes or prints (every commit, the staged content, PR title and body), and a check that could not read something fails closed and names the file.

## Test that is red today

- BATS in fixtures: a token committed and removed by a later commit is reported; a staged token with a changed working file is reported; `/pr land` on a branch with hand-made commits runs the secret check; a quoted env-file path, and one after an apostrophe in a comment, is refused.

## TLDR

- One gate, `gcpr-prep.sh prepush`, runs before every push of the skills and judges what the push adds.
- The live secret guard reads commands as the shell does: quotes, comments, heredoc end words, wrappers.
- What a check cannot read is a block, not a pass.

## Context

The findings are those of the self-check of 2026-12-31 (`dev/quality/skill-review-2026-12-31/README.md`). Mended in two pull requests: the checks on what is published (PR 996), then the live command guards.

## Root cause

Each check had its own narrow reading: the net diff, the first word of a statement, a regular expression over text whose quotes and comments the shell reads differently. `/pr land` tied the secret check to the grouping step, so a branch with hand-made commits skipped it.

## Solution

- Publishing: `prepush` reads the added lines and message of every commit, the branch name, and the PR title and body. Judging whole files was rejected: a file that already holds a made-up token could then never be pushed again.
- Env files: the secret guard uses the shell lexer of `rm-guard.py` (as `env-guard.py` does). More regular expressions were rejected: each new quoting form would need another one.

## Test plan

- [x] `tests/gcpr_prep.bats`, `tests/gcpr_sensitivity.bats`, `tests/secrets_check.bats`, `tests/land.bats`, `repo-conventions/scripts/test_lint_identifiers.py`
- [x] `tests/secret_guard_hook.bats`, `tests/env_guard_hook.bats`, `tests/lessons.bats`, `tests/customer_support_deliver_gate.bats`
- [x] Everyday commands run through the guard of before and after: only reads of an env file that were missed are newly refused.

## Done criteria

- Hand-made commits are checked before a push: `tests/gcpr_prep.bats` "prepush" cases and "land.md: every state that pushes".
- History, index, `+` lines and file names in findings: `tests/secrets_check.bats`.
- Deny-list path, PR title and body: `tests/gcpr_sensitivity.bats`, `tests/land.bats`.
- Quoted paths, comments, end words, wrappers: `tests/secret_guard_hook.bats`, `tests/env_guard_hook.bats`.
- Fine-grained and GitLab tokens: `test_lint_identifiers.py`, `tests/secret_guard_hook.bats`.
- Short `sk-` keys and the download link: `tests/lessons.bats`, `tests/customer_support_deliver_gate.bats`.

## What a user will notice

- A push by `/pr land`, `/pr address`, `/drive`, `/task stage|claim|release|migrate` or the reclaim sweep is refused when a commit, a commit message, the branch name or the PR text holds a secret or a listed name, also one that a later commit removed. The finding says file and line.
- A deny-list that is named but cannot be read stops the push until the path is mended.
- The secret guard now refuses `cat ".env"` and other quoted or wrapped reads. `sed -i` on an env file, `grep -l`, `grep -o '^[A-Z_]*'` and writing an env file with a heredoc are no longer refused.

## Same pattern found, and known limits

- A changed, tracked `secret.yaml` or `.npmrc` is refused by its name (the secrets step of `/pr land` already did so); there is no per-path allow.
- git older than 2.36 reads a merge against its first parent, so it can report what the other side brought in.
- In the detached worktree of `/pr address` the branch name checked is `HEAD`.
- `labrun-rca/scripts/labrun.sh` also uses `\b` in a `sed` rule, which the sed of macOS does not know: "0 failed" is not removed before a log line is classified. Not a secret leak; not mended here.
- A comparison of two env files through `diff <(cat ...)` is now refused like the plain read.
- A read whose output shows no value stays allowed: redirected to a file, or piped to a count, a quiet `grep` or the key names (`cut -d= -f1`, `sed 's/=.*//'`). A value kept in a variable (`x=$(cat .env)`) is not followed. The key-name forms still print the later lines of a value written over several lines (a PEM key).
- `runs_script` takes any path argument followed by a blank or line end for a script that is run (as before this task), so a heredoc body is then scanned like commands.

## Closed (2026-12-31)

- Shipped in [PR #996](https://github.com/xinzweb/ccxp-skills/pull/996) (what is published) and the pull request that holds this close (the live guards). Every finding is mended.
- Independent review of PR 996: fifteen faults in two rounds, mended but the limits named above. Review of PR 997: six faults in the new reading of `${ }`, continued lines, env-file reads and the URL mask, then three in that mending (`rg` option values, a slow pattern on long blank runs, a redirect on a later line), all mended.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the delta is against another task's record with other files; the shellcheck notes are style notes, and the lines counted include the long existing scripts touched.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; red tests written and seen red before the fix
- Verification (`/check done`): by hand, the test files named above
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no
