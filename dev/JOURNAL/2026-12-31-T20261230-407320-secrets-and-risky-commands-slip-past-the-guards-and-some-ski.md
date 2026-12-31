---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Secrets and risky commands slip past the guards, and some skills print secrets"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-407320: Secrets and risky commands slip past the guards, and some skills print secrets

## Problem

- The push check and the two guard hooks miss ordinary forms, and several skills read or print .env values, tokens or raw CI logs.
- `hooks/secret-guard.py:123` (medium): A here-string with a bare or quoted word (<<< "hello", <<<hello) is taken for the start of a heredoc. Every later line of the same command is treated as heredoc data, so the secret guard no longer checks it for .env reads, environment dumps, secret echoes or secret flags (only token-shaped literals are still caught). env-guard.py line 67 has the same pattern for its /proc environ redirect scan.
  - Proof: Called split_heredocs and env-guard's blanking with here-strings: later lines are taken as heredoc body (scanned only if the first part looks like running a script).
- `hooks/rm-guard.py:845` (medium): The delete guard assumes every cd into a temp folder succeeds. In `cd /tmp/gone; rm -rf data` (or with a newline, or after `if ...; then cd /tmp/x; fi`, or `false && cd /tmp/x;`) the delete is allowed, but when the cd fails or does not run it removes files in the current folder, which can be the user's repository.
  - Proof: Ran rm-guard.py with a non-temp cwd: all the failing or skipped cd forms allow, the control 'rm -rf ./data' is denied.
- `gcpr/scripts/gcpr-prep.sh:86` (medium): The prep script compares against the local main branch before origin/main. With a commit made on local main and not pushed, the secrets check of /pr land says clean although the branch push publishes that commit, key included. The name check uses the same range. On main itself the same state is reported as 'nothing to commit'.
  - Proof: Reproduced SECRETS=clean with a key commit on unpushed local main, kept by fresh-base --rebase; needs a non-self-isolated run (--no-isolate), since land.md's carry-over path would rescan it.
- `gcpr/scripts/sensitivity_check.py:104` (medium): The customer-name check never matches a Chinese (or other CJK) name written inside CJK text, because whole-word boundaries count the neighbouring characters as word characters. The check reports clean.
  - Proof: Deny term inside CJK text gives SENSITIVITY=clean; the same term set off by spaces gives a HIT.
- `secrets-check/scripts/secrets-check.sh:30` (medium): The fallback scan silently skips untracked files whose names have non-ASCII characters (for example Chinese names): git prints them quoted, the file test fails, and a token inside is reported as clean.
  - Proof: Untracked '配置.env' with harmless text: git ls-files prints it quoted and the script's -f test skips it (same loop as lines 28-30).
- `secrets-check/scripts/secrets-check.sh:21` (medium): The fallback does not flag a quoted secret assignment, the most common way a secret is written in source code, and reports the diff clean.
  - Proof: Read only (secret-guard blocked my fixture command; not retried): line 21 regex needs [A-Za-z0-9+_-] right after '=', so quotes or spaces never match; the other two rules do not cover it.
- `secrets-check/scripts/secrets-check.sh:29` (medium): With the stock macOS sed, one untracked binary file (an image, say) aborts the fallback check with 'illegal byte sequence' and exit 1. The skill reads exit 1 as 'findings', and a real token elsewhere in the diff is never reported.
  - Proof: Ran the fallback with /usr/bin/sed on a repo with one untracked binary file (no secrets): 'sed: RE error: illegal byte sequence', rc 1, under set -e before the grep loop.
- `repo-conventions/scripts/lint_identifiers.py:340` (medium): The identifier lint prints a matched credential token in full (also on the --fix path, line 334). Running `/repo conventions check` puts the live token in the session transcript, and in CI it goes to the job log, which is public for a public repo.
  - Proof: Ran lint_identifiers.py --all on a runtime-built fake ghp_ token: printed whole. The token is already in a tracked file (so in the repo and on disk), which limits the added exposure.
- `rca/SKILL.md:120` (medium): A direct /rca posts the exact error text from the CI log to a Slack channel by default, with no secret or customer-name scrub (the /ci alert path does scrub). It also collides with the standing rule that a job calls no Slack tool unless its brief says so, so a CI-failure job gets two opposite instructions.
  - Proof: Read rca/SKILL.md:120 and report template (exact error message, post without asking); grep for redact/scrub/mask in rca/SKILL.md and webapi.sh found none; cf-prompt runs /rca without --no-post while standing-rules item 9 forbids Slack unless briefed.
- `retro/SKILL.md:24` (medium): The retro tells the agent to read the whole profile .env file before running. That file is documented to hold Slack webhook URLs and the Slack bot token, so the secrets land in the session transcript and cron logs. The plugin's own secret guard denies `cat` of that file as a leak, but it does not cover the Read tool.
  - Proof: Read retro/SKILL.md:24 and README Prerequisites (tokens/webhooks in ~/.claude/.env); secret-guard denies 'cat ~/.claude/.env' and returns nothing for a Read of it. Exposure is to transcript/logs.
- `slack/scripts/slack-send.sh:64` (medium): The .env files, the working repository's included, are run as shell code. A normal dotenv line with an unquoted space aborts the send, the error prints the text after the space (part of a secret value if it is one), and the ritual fallback writes that line into the journal file. A repo's .env can also run any command.
  - Proof: Harmless .env 'APP_NAME=My App': slack-send rc 127 'App: command not found'; fallback --journal wrote the trailing word into the journal; an echo line in .env ran.
- `env/verbs/setup.md:35` (medium): /env setup writes the resolved secrets to <repo>/.env without checking or arranging that .env is git-ignored. In a repo that does not ignore it, the next 'git add -A' (or a commit-and-PR skill) takes the secrets.
  - Proof: Ran 1password-env-setup.sh with fake op/direnv in a scratch repo: .env and hash files show as untracked; no gitignore handling in the verb or scripts.
- `skill-conventions/scripts/skill_eval.py:55` (medium): Skill evals run unattended with Bash, Write and Edit pre-allowed, but only token variables are removed from the environment. The stored gh login, SSH keys and git credential helper stay usable, so a misbehaving eval can change real GitHub repos, although the text says the credentials are scrubbed.
  - Proof: Read skill_eval.py: env drops only 4 token names and SLACK_*, HOME and the rest pass, Bash/Write/Edit allowed with dontAsk; SKILL.md:121 says scrubbed. (Stub run blocked by secret-guard; not retried.)

## Part 1: the two guard hooks (PR #977)

A user will notice:

- The delete guard refuses a delete after a `cd` that may fail or not run, when the folder before it
  is not temp. Write `cd <dir> && rm ...`, `cd <dir> || exit 1`, `set -e`, or the absolute path.
- The secret and environment guards check the lines after a here-string, a quoted `<<word` or a shift.

Not recognised, so refused (the refusal says what to write): a `die` helper after `cd <dir> ||`
(write `|| exit 1`), `if [ ! -d x ]; then mkdir x; fi` before `cd x` (write `mkdir -p x`), and
`git clone ... <dir>` then `cd <dir>` on a new line (join them with `&&`).
Still missed, as before: a `case` arm written `(pattern)` can hand its `cd` to the next arm, and a
variable assigned only on some path.

## Part 2: the scans before a push

- Already mended on main by T20261230-204727, now shown by tests: the range is the fetched base, so a
  commit on unpushed local main is scanned (`tests/gcpr_prep.bats`); untracked files with non-ASCII
  names and untracked binary files are read (`tests/secrets_check.bats`).
- Mended here: a name inside Chinese, Japanese, Korean or Thai text is found; a quoted value given to
  a secret-named key is flagged (`quoted-secret`). On this repo's files (282,307 lines) the new rule
  finds 9 lines, all example or made-up values in docs, tests and one scan pattern; on the lines added
  by the last 200 commits, none.
- Known misses of `quoted-secret`, taken on purpose to stay quiet: a value with no digit or no letter,
  one holding a space or a quote, and a key spelled another way (`nextApiTokenProd`).

A user will notice: `/check secrets` may now flag a made-up password in an example, and the name check
reports hits in CJK text that it called clean before.

## Part 3: skills that print or pass on secrets

A user will notice:

- `/rca` posts to Slack only when told to (`--post`, the brief, or the user's words). `/ci check`
  passes `--post`, so it posts as before; a direct `/rca` and the standup's `/rca` no longer do.
  The standup still replies in an alert's thread; a failed run with no alert gets only its line in
  the standup message.
- Before a post, `/rca` runs a token check and the name check over the message. Both match patterns
  and lists only.
- The Slack senders read `.env` files as `KEY=value` lines. A value that leaned on the shell (another
  variable than `$HOME`, `$(...)`) is now taken as written.
- `/retro` asks for its settings by name and is told never to open an `.env` file.
- `/env setup` adds `.env` and its state files to `.gitignore` before writing them, and stops when
  `.env` is tracked.
- The identifier lint names a credential by its first four characters and length.
- Skill evals run without the stored `gh` and git logins (git over SSH too).

Left on purpose:

- Skill evals are no sandbox: `HOME` is real (claude's own login is there), so a command can unset
  the variables, call plain `ssh` or read key files.
- `_session/_lib.sh`, `attribution.sh` and `task_claim.sh` still source the owner's profile `.env`
  (never the repo's).
- `refresh-env` called by itself (direnv, hooks) does not touch `.gitignore`; setup does.

## Wanted

- The guards hold for here-strings, a failing cd, unpushed local main, non-ASCII names and quoted assignments; no skill prints a secret value.

## Test that is red today

- BATS: secrets-check reports a quoted token assignment in an untracked file with a non-ASCII name; rm-guard refuses 'cd /tmp/absent; rm -rf data'.

## Closed (2026-12-31)

- Shipped in [PR #977](https://github.com/xinzweb/ccxp-skills/pull/977),
  [#978](https://github.com/xinzweb/ccxp-skills/pull/978) and
  [#979](https://github.com/xinzweb/ccxp-skills/pull/979). Every bullet is mended or was already
  mended on main; what a user will notice and what is left stands in the three parts above, for the
  next version number. No version bump here.
- Not verified: `/env setup` ran with stand-ins for `op` and `direnv`; no eval was run with the new
  environment against a real `gh` or `ssh`; nothing was posted to Slack.
- Quality regression (shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe compares
  with the last record, which is another task's files. The files here were already large, and the
  two shellcheck warnings (`labrun.sh`, `profile-dir.sh`) were there before. The `max_fn_lines` of
  252 is a miscount (braces inside `secrets-check-quoted` keep its count open into the next file);
  six new shellcheck notes are this task's.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; each fault had a red test before its mend
- Verification (`/check done`): by hand, the affected bats files and CI on each pull request
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no as a skill; an independent review on
  each pull request, its findings mended
