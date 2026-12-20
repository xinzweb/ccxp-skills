---
name: repo
description: Use when the user explicitly asks to list, scan for, find or point ccxp at another repo (the backlog and queue it looks at), to show or clear that pointer, or to check, sync, show or set up a repo against the CLAUDE.md/guidelines.md/dev conventions
argument-hint: "switch [<name>|--reset|--clear|-] | scan [path] | list | active | conventions [check|sync|show|setup {team|solo}] | sync [<name>|--all]"
---

Know which repos exist next to this one. Registry and cache live in the user's config dir; the work is done by bundled scripts.

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

All deterministic parts are in `<skills-root>/repo/scripts/repo.sh` (over the `_repos/` lib, tested by `tests/repos.bats`). Keep cwd on the working repo; never `cd` into another repo. `switch` points lookups elsewhere without moving cwd.

## Argument

- `switch <name>`: a **soft switch**: resolve a repo by name, `owner/name` or alias and set the **working repo** pointer. Only a repo with this session's profile and GitHub account is accepted (gate below). A name that is not registered triggers one scan (remembered roots plus the parent folder of the current repo) and one retry before "no match".
- `switch -`, `switch --reset`, `switch --clear` or `switch` (no target): reset the pointer, lookups use the current repo again.
- `active`: show the pointer.
- `scan [path]`: find repos and write the registry. No path: the siblings of the current repo plus every remembered root. Flags: `--depth N`, `--all` (display only), `--roots a:b` (one call).
- `list`: registered repos with branch, dirty state, open-task count and top queue line; the current repo is marked `*`, and the last line names the active pointer when one is set. Bare `/repo` does this.
- `conventions [check|sync|show|setup]`: check or set up this repo against the CLAUDE.md, guidelines.md and `dev/` conventions (was the skill `repo-conventions`, now a deprecated alias); no sub-mode means `show`.
- `sync [<name>|--all]`: fast-forward the owner's clones (default `--all`); see "Workflow: `sync`".
- Anything else: print this list and stop.

## Workflow: `switch`

The pointer is one absolute path in `<profile dir>/state/ccxp-active-repo` (mode 600, per Claude Code profile; `_repos/active.sh`). It re-points ccxp's backlog and queue lookups; it is not a directory change, a checkout or a fetch.

1. Run `bash <skills-root>/repo/scripts/repo.sh switch <name>` (quote a name with spaces). Matching is case-insensitive over name, `owner/name` and aliases; the first tier with a hit wins (exact, unique prefix, unique substring, subsequence), never widened.
2. Exit 0: show the one-line output as is (`working repo: <slug> (<path>)`). Do not run `cd`, `/cd` or `git checkout`, or tell the user to. Say the working directory is unchanged and that lookups and reads act on that repo (HUD queue cell, `/task list|next`, dispatcher); `/task stage|top|bottom` write in a worktree of it, with `--repo` from another repo's clone.
3. `/autopilot`, `/task` and the HUD act on the same repo, the one this session's record names (`active-resolve`; another session's pointer file never moves them): `/autopilot on` binds it. `/task list|next` read its `origin/<default>`; `/task stage|top|bottom` (and `new`, `claim`, `release`, `sweep`, `migrate`) work in their own worktree of it (`active.sh work-root <id> <slug> [--repo <path|name>]`), never in its working tree; from another repo's clone a write without `--repo` is refused (exit 7), and `CCXP_NO_ACTIVE=1` / `DRIVE_NO_ACTIVE=1` switch the session's repo off (rule: `_repos/README.md`).
4. Exit 7 (soft switch refused): another `CLAUDE_CONFIG_DIR` or GitHub account, or a check says `unknown`. Nothing was written.
   - Show the message as is. It ends with `cd <path> && ccx --anchor <anchor>`, which the owner runs in a new tmux window (a **hard switch**; no `/repo open` yet).
   - Never retry, never `cd`, never launch it for them.
5. Exit 8 (autopilot binding): this session's autopilot is on or paused for a repo, so every form of `switch` is refused with `autopilot binding exists (autopilot on|paused for <repo>); run /autopilot off first`. Nothing is written. Another session's binding or a crashed session never blocks.
6. Exit 3 (ambiguous): the output lists candidates as `path`, `name`, `slug`, `branch tasks`. Ask with `AskUserQuestion` (at most 4 candidates plus Other), then re-run `switch` with the chosen path.
7. Exit 4 (no match after the automatic scan): say so; suggest `/repo scan <path>` for a folder outside the remembered roots. Exit 5 (path not in the registry): suggest `/repo scan`. Exit 6: the registry file is malformed; show the message, never rewrite it. Never guess a repo.
8. If the output says "Already in <path>", the target is the cwd repo: the pointer was cleared (it is the default); stop.
9. `switch` with no target, `-`, `--reset` or `--clear`, resets the pointer. A pointer whose folder is gone is ignored with a note; every reader then falls back to the cwd repo.

## Soft switch gate

- `switch` into any repo but the cwd repo runs two read-only checks (no network), each printing `same|other|unknown`:
  - `agent-pairing/scripts/repo-profile.sh <path>` compares `CLAUDE_CONFIG_DIR`.
  - `agent-pairing/scripts/repo-account.sh <path>` compares `GH_CONFIG_DIR` (one gh config dir per account; rule in `_repos/gh-config.sh`).
- Only same + same switches. Anything else exits 7 with `soft switch refused: … (profile: <x>, gh account: <y>)[; the new session is reachable on the bus as <profile>/<anchor>]; open it yourself: cd <path> && ccx --anchor <anchor>`.
- `<anchor>` is the repo folder name lowercased, characters outside `[a-z0-9-]` turned into `-`, at most 32 (the `ccx --anchor` name rule, `setup-ccx`). Different gh directories may still be one login; that is refused too (safe side). An `.envrc` the parser cannot read (`source_env`, `eval`) is `unknown`; `GH_TOKEN` is not looked at. No member-repo or `dev/HUB.md` check.
- The cwd repo, `-`, `--clear`, `--reset` and a bare `switch` cross nothing and always work. Tests override the checks with `CCXP_REPO_PROFILE_SH` and `CCXP_REPO_ACCOUNT_SH`.

## Workflow: `active`

Run `bash <skills-root>/repo/scripts/repo.sh active` and show the output (`Active repo: <path>` or `none`).

## Workflow: `scan`

1. Run `bash <skills-root>/repo/scripts/repo.sh scan [args]` (quote a path that contains spaces) and show the output as is.
2. Exit 2 means nothing to scan (not inside a git repo and no path): ask for a path, do not guess one.
3. Exit 6 means the registry file is malformed: show the message; do not delete or rewrite the file yourself.
4. If a repo is missing from the table, say what makes a folder count (a git repo with a `dev/TODO/` directory) and offer `scan --all`.

## Workflow: `list`

1. Run `bash <skills-root>/repo/scripts/repo.sh list [--json] [--fresh]` and show the output as is.
2. Counts come from a cache up to 10 minutes old; offer `--fresh` when the user doubts a number.
3. If it says the registry is empty or scanned folders changed, suggest `/repo scan`.

## Workflow: `sync`

Run `bash <skills-root>/repo/scripts/repo.sh sync [<name>|--all]` and show the output as is: one line per repo, `synced <old>..<new> (N commits)`, `current`, `skipped: <reason>` or `failed: <reason>`.

- Scope: the registered repos of this session's profile and GitHub account (the soft switch gate); others are not touched and are only counted in a last line. A named repo of another profile or account exits 7 with nothing touched; no match exits 4.
- A clone is fast-forwarded (`git fetch origin`, `git merge --ff-only origin/<default>`) only when it is on its default branch with no modified or staged tracked file. Wrong branch, dirty tracked files or diverged history are `skipped` with the reason.
- Never stash, reset, rebase, clean, check out another branch, force, prune, or delete a branch, tag or worktree; untracked files stay. Not `sync-and-prune-branches.sh` (that one prunes); use `/cleanup-branch` for pruning.
- Exit 1 when any repo `failed`. Do not retry a skip: tell the owner the reason.
- Opt-in SessionStart hook: with `CCXP_AUTO_SYNC=1` in the environment the same script fast-forwards this session's own repo at start, bounded to 15 s, and prints a `Repo sync:` line only on skip or failure. Default off; `CCXP_AUTO_SYNC=0` or unset is off. It lives in `hooks/session-brief-hook.sh autosync` (`hooks/hooks.json`).

## Workflow: `conventions`

Read `<skills-root>/repo/verbs/conventions.md` and follow it, passing the arguments on. Its scripts and templates stay in the `repo-conventions` directory next to this one; it acts on the cwd repo, never on the `switch` pointer.

## Important Notes

- `switch` only writes the pointer file and the session record's `active_repo` and `active_repo_path` fields (the anchor never changes); it never changes the working directory or runs `cd`, `/cd`, `git checkout`, `git fetch` or any claim, in any repo.
- Lookups of the pointed-at repo are read-only: `git -C <path>`, `git show origin/<default>:<path>`, plain reads of `<path>/dev/TODO`.
- Consumers: `_repos/active.sh` (`active-resolve`, `active-queue-dir`, `active-snapshot`, `active-work-root`) is the one resolver; `todo-list.sh`, `todo-next.sh`, `task-query.sh`, `queue-op.sh` (previews read the snapshot, real runs use a worktree), `hud-data.sh` (tagged `active_repo`) and the ccxp-agent dispatcher ("Repo context per job", "Repo freshness"). `active-get` (the pointer file) is only for the `/repo active` display.
- Mutating work in another repo happens only in a worktree or fresh clone of it (the session's repo: `active.sh work-root`; any other: `/drive` Phase 1.5), never its working tree. `/drive`: `preflight.sh` answers `go repo=<path>` and the work runs in a fresh clone (`--no-active` keeps the cwd repo).
- `switch` stays within this session's `CLAUDE_CONFIG_DIR` and GitHub account (the gate above); it never switches either.
- With a valid pointer the HUD's repo identity cells (name and slug, branch, worktree, dirty mark, behind/ahead, task) and queue cell show the pointed clone, marked `⇄` (`(switched)` when wide); the autopilot cell and trend read that repo's data directory; ledger and CI stay with the session's clone; an unresolvable repo means the cwd clone. The cells read the clone's `origin/<default>` and keep the rate-limited detached `git fetch origin <default>` (writes only inside `.git`).
