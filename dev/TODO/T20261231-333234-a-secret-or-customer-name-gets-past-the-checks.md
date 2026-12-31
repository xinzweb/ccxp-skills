---
status: In Progress
estimation: 1
source: self-check 2026-12-31
type: bug
description: "A secret or customer name gets past the checks"
claimed_by: cc1-9f320372:1fc46c9455001643
claimed_role: interactive
claimed_session: 6dc8b215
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
