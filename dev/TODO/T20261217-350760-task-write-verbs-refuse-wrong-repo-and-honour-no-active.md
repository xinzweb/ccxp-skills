---
status: Design
estimation: 1
type: bug
source: this conversation, 2026-12-17 (owner: "57 how to prevent such small mistake?"; job 1309)
related: T20261216-360417, T20261214-100864, T20261214-213302, T20261214-565295
claimed_by: cc1-9f320372:aefe1a77bfd147d9
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261217-350760: Task write verbs never write into the session's active repo from another repo's clone, and honour DRIVE_NO_ACTIVE / CCXP_NO_ACTIVE

## Problem

- **Type**: bug
- **Owner's words (2026-12-17)**: "57 how to prevent such small mistake?"
- **Incident**: on 2026-12-17 two jobs working in an ephemeral clone of one repo ran `/task stage` without `--repo`; each time the stage step created its worktree and local branch in the session's ACTIVE repo (`75033us/cui.family`, set by `/repo switch`) instead of the job's own clone.
  - Pointer job and a ccxp-skills job; lesson recorded both times: "/task stage run without --repo staged into the session's active repo".
  - `DRIVE_NO_ACTIVE=1` did not stop it: only `drive/scripts/preflight.sh:47` reads it; `active-resolve` and `active-work-root` ignore it.
- **Root cause**: `_repos/active.sh active-work-root` (`:227`) writes wherever `active-resolve` points. `active-differs-from-cwd` only treats the same origin as "here", so a clone of repo B with repo A active is "another repo": it acquires a worktree in A. Nothing compares the write target with the repo the caller is standing in.
- **Wanted**: write verbs are safe by default; a job in a clone cannot touch another repo by omission.
- **Related**: T20261216-360417 (explicit `--repo` precedence, release removes the empty branch): see the split under Design.

## Design

- **Split with T20261216-360417** (open, same files):
  - This task ships the slice the guard needs to be usable: the refusal itself, `DRIVE_NO_ACTIVE` / `CCXP_NO_ACTIVE` in the resolver, and `active.sh work-root ... --repo <path|name>` as the explicit opt-in.
  - T20261216-360417 keeps only `ws_release` removing the empty branch it created; it now `depends_on` this task and carries a scope note (its "No `--repo`: behaviour unchanged" line, which this task reverses on purpose, is superseded by that note).
  - The verb-doc work lands here, not there: all eight verb files change anyway, and `/task new` step 5 forwards its `--repo` to the `/task stage` call, so a new task filed from another repo's clone lands in the repo it was filed in.
- **Guard in `active-work-root`** (the one place every write verb goes through: `stage|top|bottom` via `_queue/queue-op.sh`, and `new|claim|release|sweep|migrate` via their `WORK=` line):
  - Condition: the cwd is inside a git repo, the resolved active repo is another repo (`active-differs-from-cwd`), and no `--repo` was given.
  - Choice, refuse (exit 7): one message naming both repos (cwd repo, active repo) and the ways out; nothing is created anywhere.
  - Why refuse and not "use the cwd repo": a session that ran `/repo switch` from repo B on purpose, to file work in A, would have its task written into B silently, a second wrong-repo write; a refusal is loud, costs one flag, and cannot write anywhere.
  - Outside any git repo the pointer still applies, as today.
- **Reads stay on the pointer** (`list|next|query`, `active-queue-dir`): the asymmetry is deliberate; the refusal names the exact `--repo` call that lets the write through.
- **Explicit opt-in**: `active.sh work-root <id> <slug> --repo <path|registry name>` (`repo-resolve`): the named repo decides, the guard and the pointer are not read; the same repo as the cwd (or a worktree or clone of it) prints `.`, else a worktree of it via `_worktree/self-isolate.sh`.
  - `queue-op.sh stage|top|bottom --repo X` in a real run: when X is another live repo than the cwd's, has an `origin` and is not itself a linked worktree, it works in a worktree of X (`work-root --repo X`) instead of writing X's working tree; the cwd repo, a repo without origin (a scratch fixture) and a path that already is a linked worktree (for example the `$WORK` of `/task new`, holding a file that is not on `origin/main` yet) are used as given, as today (`tests/queue_op.bats` fixtures keep working).
  - Exit code: the refusal is exit 7 from `active-work-root`; `queue-op.sh` passes it through (new row in its exit table; 1 stays "cannot open a worktree"). 7 also means "refused" for `/repo switch`; the meaning is the same, a refusal that wrote nothing.
- **Opt-out of the pointer**: `DRIVE_NO_ACTIVE=1` or `CCXP_NO_ACTIVE=1` (same meaning; the second is the neutral name) in `active-resolve`, so every reader, `active-queue-dir` and `active-work-root` use the cwd repo and never read the record. `/drive`'s preflight keeps its own reading.
- **Launcher and prompt**: `agent-pairing/job-prompt.md` gets one line for a job that files or stages tasks in its own clone: export `CCXP_NO_ACTIVE=1` and pass `--repo`. A launcher-level default is left out: the guard makes it unnecessary, and a job that needs the pointer would lose it silently.
- **Docs and existing assertions to update**:
  - The eight verb files that name `work-root` (`new`, `claim`, `release`, `sweep`, `migrate`, `stage`, `top`, `bottom`), `repo/SKILL.md` (lines 28 and 68-70), `drive/SKILL.md` (the `work-root` hint in the `go repo=<path>` bullet), `_repos/README.md` (the rule, once) and `agent-pairing/job-prompt.md`.
  - `tests/repo_active.bats` "queue-op dry run reads the pointed-at repo; a real run uses its own worktree of that repo" runs from a cwd that is another repo: it passes `--repo` now, and a new case holds the refusal.
- **Alternatives rejected**:
  - Silently use the cwd repo: see above; hides the `/repo switch` intent.
  - Rely on every job prompt to set the env var: failed twice in one day; the default has to be right (the prompt line is a second layer only).

## Test plan

- [ ] Bats (hermetic temp profile dir, two real repos with a bare origin each, session record bound to A, cwd = clone of B): `active.sh work-root` without `--repo` exits 7, names both repos, and `git -C A worktree list` and `git -C A branch` show nothing new.
- [ ] Bats: `stage.sh T<id>` real run in that setup refuses (rc 7) and creates nothing in A or B.
- [ ] Bats: `work-root --repo B` prints `.`; `--repo A` creates the worktree in A only; a registry name works; cwd outside any git repo still follows the pointer; `stage.sh --repo A` works in a worktree of A.
- [ ] Bats: `DRIVE_NO_ACTIVE=1` and `CCXP_NO_ACTIVE=1` make `active-resolve`, `active-queue-dir` and `active-work-root` use the cwd repo.
- [ ] Docs greps (`tests/repos.bats`): each of the eight verb files shows `--repo` on its `work-root` / `stage.sh` line, and `new.md` step 5 forwards `--repo` to `/task stage`.
- [ ] Existing `tests/repo_active.bats` (one case adjusted as above), `tests/repos.bats`, `tests/queue_op.bats`, `tests/todo_repo_flag.bats`, `tests/drive_active.bats` green.

## Done criteria

- [ ] The incident (active A, cwd clone of B, `stage` with no `--repo`) creates nothing in A; satisfied by the new bats case.
- [ ] `DRIVE_NO_ACTIVE=1` / `CCXP_NO_ACTIVE=1` honoured in the shared resolver; satisfied by bats.
- [ ] Docs name the rule once (`_repos/README.md`) and the verb files, `repo/SKILL.md` and `agent-pairing/job-prompt.md` link or carry the one line; satisfied by the lint and `tests/repos.bats` greps.
- [ ] Every write verb's doc shows the `--repo` opt-in and `/task new` forwards it to `/task stage`; satisfied by the `tests/repos.bats` greps above (this also carries the matching T20261216-360417 criterion).
