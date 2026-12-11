---
status: In Progress
estimation: 1
source: owner request via job #1904, 2026-12-10
related: T20261209-117117
description: /repo switch prints a one-line confirmation, accepts - and --reset, and auto-scans before reporting no match
claimed_by: cc1-50ac6891:a476ea63ed4097aa
claimed_role: interactive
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
