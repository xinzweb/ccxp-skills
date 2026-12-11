---
status: Done
estimation: 1
source: owner request via job #1904, 2026-12-10
related: T20261209-117117
description: /repo switch prints a one-line confirmation, accepts - and --reset, and auto-scans before reporting no match
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261210-149036: /repo switch without /cd: one-line confirmation, reset aliases, auto-scan

## Problem

- **Type**: feature
- Owner: "let's remove this /cd requirements out of the \"/repo switch\" command."
- T20261209-117117 (PR #841) already replaced the `/cd` line with a per-profile active-repo pointer (`_repos/active.sh`, `repos-switch`); the dispatcher's "Repo context per job" step 1 already reads it.
- Remaining gaps:
  - `switch` prints a multi-sentence message; wanted one line `working repo: <slug> (<path>)`.
  - `switch -` and `switch --reset` should reset like `--clear`.
  - A name that matches nothing (exit 4) should first auto-scan the remembered roots plus the parent dir of the current repo, retry once, then report no match (`synxdb-team` was missing from the registry).
  - `dev/guidelines.md` and `repo-conventions/templates/guidelines.md` still say `switch` "prints the `/cd` line".
- Design choice (dispatcher's, the owner can overrule): the pointer stays per profile, not per session. T20261209-117117 rejected a session key because the HUD and the dispatcher share no stable one; jobs carry their own repo context block, so the cwd never needs to change.
- Keep: the skill never runs `cd` or `git checkout` in another repo; writers (`/drive`, `/autopilot`, real `/stage`) still ignore the pointer.

## Solution

- `_repos/repos.sh` `repos-switch`: prints `working repo: <slug> (<path>)` (basename when no origin slug); `-`, `--reset`, `--clear` and no target reset.
- Exit 4 runs `repos-scan` once (remembered roots plus the parent folder of the cwd repo) and retries once; the first try's stderr is dropped when it will be retried.
- Alternatives rejected: a per-session pointer (T20261209-117117 found no stable session key shared by HUD and dispatcher; jobs carry their own repo block); a design PR (the task file was the design, approved in conversation by the dispatcher on the owner's request).
- Docs: `repo/SKILL.md`, `_repos/README.md`, `README.md`, `dev/guidelines.md`, `repo-conventions/templates/guidelines.md`. The dispatcher persona already reads the pointer, so it is unchanged.

## Test plan

- [x] `bats tests/repo_resolve.bats tests/repo_active.bats tests/repos.bats tests/agent_pairing.bats` (145 tests pass).

## Done criteria

- [x] One-line confirmation: `tests/repo_resolve.bats` "switch sets the active pointer and prints one confirmation line".
- [x] `-` and `--reset` reset: `tests/repo_resolve.bats` "switch - and --reset clear the pointer like --clear".
- [x] Auto-scan before no match: `tests/repo_resolve.bats` "switch to an unregistered repo scans the parent...".
- [x] No stale `/cd` prose in guidelines: `tests/repo_active.bats` doc-strings test.

## Closed (2026-12-10)

- Shipped in the implementation PR of this task (xinzweb/ccxp-skills).
- Quality regression (max_fn_lines,file_loc): the probe measures whole touched files against a first-run baseline (`_repos/repos.sh` is about 650 lines and `repos-scan` is one long function); this change adds about 15 lines to `repos-switch` and splits nothing.
- Not changed: `hud/HELP.md` still says the repo cell follows `/cd` (it describes the HUD's cwd repo, which is accurate); the pointer stays per profile.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no (tests and code written together)
- Verification (`superpowers:verification-before-completion`): yes, related bats suites run before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no, two test failures were direct (test cwd, stderr noise)
- Receiving code review (`superpowers:receiving-code-review`): see /address-pr on the PR
