---
status: Open
estimation: 1
type: bug
source: this conversation, 2026-12-17 (owner: "57 how to prevent such small mistake?"; job 1309)
related: T20261216-360417, T20261214-100864, T20261214-213302, T20261214-565295
---

# T20261217-350760: Task write verbs never write into the session's active repo from another repo's clone, and honour DRIVE_NO_ACTIVE / CCXP_NO_ACTIVE

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: bug
- **Owner's words (2026-12-17)**: "57 how to prevent such small mistake?"
- **Incident**: on 2026-12-17 two jobs working in an ephemeral clone of one repo ran `/task stage` without `--repo`; each time the stage step created its worktree and local branch in the session's ACTIVE repo (`75033us/cui.family`, set by `/repo switch`) instead of the job's own clone.
  - Pointer job and a ccxp-skills job; lesson recorded both times: "/task stage run without --repo staged into the session's active repo".
  - `DRIVE_NO_ACTIVE=1` did not stop it: only `drive/scripts/preflight.sh:47` reads it; `active-resolve` and `active-work-root` ignore it.
- **Root cause**: `_repos/active.sh active-work-root` (`:227`) writes wherever `active-resolve` points. `active-differs-from-cwd` only treats the same origin as "here", so a clone of repo B with repo A active is "another repo": it acquires a worktree in A. Nothing compares the write target with the repo the caller is standing in.
- **Wanted**: write verbs are safe by default; a job in a clone cannot touch another repo by omission.
- **Related**: T20261216-360417 covers the explicit `--repo` precedence for the worktree, and `ws_release` removing the empty branch. This task covers the no-flag default and the env opt-out; no duplicated work.

## Design

- **Guard in `active-work-root`** (the one place every write verb goes through: `stage|top|bottom` via `_queue/queue-op.sh`, and `new|claim|release|sweep|migrate` via their `WORK=` line):
  - Condition: the cwd is inside a git repo, the resolved active repo is another repo (`active-differs-from-cwd`), and no explicit repo was named.
  - Choice, refuse: exit non-zero with one message naming both repos (cwd repo, active repo) and the three ways out; nothing is created anywhere.
  - Why refuse and not "use the cwd repo": a session that ran `/repo switch` from repo B on purpose, to file work in A, would have its task written into B silently, a second wrong-repo write; a refusal is loud, costs one extra flag, and cannot write anywhere.
  - Outside any git repo the pointer still applies, as today; read-only `list|next|query` keep following the active repo.
- **Explicit repo opt-in**: `active.sh work-root <id> <slug> --repo <path|registry name>`: the named repo decides, the guard and the active pointer are not read; the same repo as the cwd (or a worktree or clone of it) prints `.`, else a worktree of it via `_worktree/self-isolate.sh`. The write verbs' docs pass `--repo` through.
- **Opt-out of the pointer**: `DRIVE_NO_ACTIVE=1` or `CCXP_NO_ACTIVE=1` in `active-resolve` (so every reader, `active-queue-dir` and `active-work-root` too): the cwd repo, never the record. `/drive`'s preflight keeps its own reading.
- **Docs**: the six verb files that name `work-root`, `repo/SKILL.md`, `_repos/README.md` and `agent-pairing/job-prompt.md` (the line for jobs filing tasks: work from your clone, set `CCXP_NO_ACTIVE=1`).
- **Alternatives rejected**:
  - Silently use the cwd repo: see above; hides the `/repo switch` intent.
  - Rely on every job prompt to set `DRIVE_NO_ACTIVE=1`: failed twice in one day; the default has to be right (the prompt line is added as a second layer only).

## Test plan

- [ ] Bats (hermetic temp profile dir, two real repos with a bare origin each, session record bound to A, cwd = clone of B): `active.sh work-root` without `--repo` exits non-zero, names both repos, and `git -C A worktree list` and `git -C A branch` show nothing new.
- [ ] Bats: `queue-op.sh stage T<id>` real run in that setup refuses and creates nothing in A or B.
- [ ] Bats: `--repo B` prints `.`; `--repo A` creates the worktree in A only; a registry name works; cwd outside any git repo still follows the pointer.
- [ ] Bats: `DRIVE_NO_ACTIVE=1` and `CCXP_NO_ACTIVE=1` make `active-resolve`, `active-queue-dir` and `active-work-root` use the cwd repo.
- [ ] Existing `tests/repo_active.bats`, `tests/repos.bats`, `tests/queue_op.bats`, `tests/drive_active.bats` stay green.

## Done criteria

- [ ] The incident (active A, cwd clone of B, `stage` with no `--repo`) creates nothing in A; satisfied by the new bats case.
- [ ] `DRIVE_NO_ACTIVE=1` / `CCXP_NO_ACTIVE=1` honoured in the shared resolver; satisfied by bats.
- [ ] Docs name the rule once (`_repos/README.md`) and the verb files, `repo/SKILL.md` and `agent-pairing/job-prompt.md` link or carry the one line; satisfied by the lint and `tests/repos.bats` greps.
