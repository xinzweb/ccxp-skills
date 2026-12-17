---
name: repo
description: Use when the user explicitly asks to list, scan for, find or point ccxp at another repo (the backlog and queue it looks at), or to show or clear that pointer
argument-hint: "switch [<name>|--reset|--clear|-] | scan [path] | list | active"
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
- Anything else: print this list and stop.

## Workflow: `switch`

The pointer is one absolute path in `<profile dir>/state/ccxp-active-repo` (mode 600, per Claude Code profile; `_repos/active.sh`). It re-points ccxp's backlog and queue lookups; it is not a directory change, a checkout or a fetch.

1. Run `bash <skills-root>/repo/scripts/repo.sh switch <name>` (quote a name with spaces). Matching is case-insensitive over name, `owner/name` and aliases; the first tier with a hit wins (exact, unique prefix, unique substring, subsequence) and is never widened.
2. Exit 0: show the one-line output as is (`working repo: <slug> (<path>)`). Do not run `cd`, `/cd` or `git checkout`, and do not tell the user to. Say that the working directory is unchanged and that lookups and writes now act on that repo: the HUD queue cell, `/task list` and `/task next` (they read its `origin/<default>`), `/task stage`, `/task top` and `/task bottom` (a worktree of it), and the dispatcher's repo-state lookups.
3. `/autopilot`, `/task` and the HUD act on the same repo, the one this session's record names (`active-resolve`; the profile pointer file of another session never moves them): `/autopilot on` binds it (`autopilot-state.sh target`). `/task list|next` read its `origin/<default>`; `/task stage|top|bottom` (and `new`, `claim`, `release`, `sweep`, `migrate`) work in their own worktree of it (`active.sh work-root <id> <slug> [--repo <path|name>]`) when the cwd is outside any git repo or `--repo` names it, never in its working tree. From a clone of another repo a write without `--repo` is refused (exit 7, nothing created; T20261217-350760), so a job in its own clone cannot write into whatever was switched to; `--repo <path|name>` names the repo to act on, and `DRIVE_NO_ACTIVE=1` or `CCXP_NO_ACTIVE=1` switch the session's repo off (the cwd repo applies).
4. Exit 7 (soft switch refused): another `CLAUDE_CONFIG_DIR` or GitHub account, or a check says `unknown`. Nothing was written.
   - Show the message as is. It ends with `cd <path> && ccx --anchor <anchor>`, which the owner runs in a new tmux window (a **hard switch**; no `/repo open` yet).
   - Never retry, never `cd`, never launch it for them.
5. Exit 8 (autopilot binding): this session's autopilot is on or paused for a repo, so every form of `switch` is refused with `autopilot binding exists (autopilot on|paused for <repo>); run /autopilot off first`. Nothing is written. Another session's binding and a session that crashed (a new record) never block.
6. Exit 3 (ambiguous): the output lists candidates as `path`, `name`, `slug`, `branch tasks`. Ask with `AskUserQuestion` (at most 4 candidates plus Other), then re-run `switch` with the chosen absolute path.
7. Exit 4 (no match even after the automatic scan): say so and suggest `/repo scan <path>` for a folder outside the remembered roots. Exit 5 (path not in the registry): suggest `/repo scan`. Exit 6: the registry file is malformed; show the message, do not rewrite the file. Never guess a repo.
8. If the output says "Already in <path>", the target is the cwd repo: the pointer was cleared (it is the default); stop.
9. `switch` with no target, `-`, `--reset` or `--clear`, resets the pointer. A pointer whose folder is gone is ignored with a note; every reader then falls back to the cwd repo.

## Soft switch gate

- `switch` into any repo but the cwd repo runs two read-only checks (no network), each printing `same|other|unknown`:
  - `agent-pairing/scripts/repo-profile.sh <path>` compares `CLAUDE_CONFIG_DIR`.
  - `agent-pairing/scripts/repo-account.sh <path>` compares `GH_CONFIG_DIR` (one gh config dir per account; rule in `_repos/gh-config.sh`).
- Only same + same switches. Anything else exits 7 with `soft switch refused: … (profile: <x>, gh account: <y>)[; the new session is reachable on the bus as <profile>/<anchor>]; open it yourself: cd <path> && ccx --anchor <anchor>`.
- `<anchor>` is the repo folder name lowercased, characters outside `[a-z0-9-]` turned into `-`, at most 32 (the `ccx --anchor` name rule, `setup-ccx`). Different gh directories may still be one login; that is refused too (safe side). An `.envrc` the parser cannot read (`source_env`, `eval` and the like) is `unknown`; `GH_TOKEN` is not looked at. No member-repo or `dev/HUB.md` check.
- The cwd repo, `-`, `--clear`, `--reset` and a bare `switch` cross nothing and always work. Tests override the checks with `CCXP_REPO_PROFILE_SH` and `CCXP_REPO_ACCOUNT_SH`.

## Workflow: `active`

Run `bash <skills-root>/repo/scripts/repo.sh active` and show the output (`Active repo: <path>` or `none`).

## Workflow: `scan`

1. Run `bash <skills-root>/repo/scripts/repo.sh scan [args]` (quote a path that contains spaces) and show the output as is.
2. Exit 2 means nothing to scan (not inside a git repo and no path): ask for a path, do not guess one.
3. Exit 6 means the registry file is malformed: show the message; do not delete or rewrite the file yourself.
4. If the user then wants a repo that is missing from the table, say what makes a folder count (a git repo with a `dev/TODO/` directory) and offer `scan --all` to see every git repo.

## Workflow: `list`

1. Run `bash <skills-root>/repo/scripts/repo.sh list [--json] [--fresh]` and show the output as is.
2. Counts come from a cache up to 10 minutes old; offer `--fresh` when the user doubts a number.
3. If it says the registry is empty or scanned folders changed, suggest `/repo scan`.

## Important Notes

- `switch` only writes the pointer file and the session record's `active_repo` and `active_repo_path` fields (the anchor never changes). It never changes the working directory or the conversation's repo, and never runs `cd`, `/cd`, `git checkout`, `git fetch` or any claim.
- Read-only lookups of the pointed-at repo use `git -C <path>`, `git show origin/<default>:<path>` and plain file reads of `<path>/dev/TODO`.
- Consumers: `_repos/active.sh` (`active-resolve`, `active-queue-dir`, `active-snapshot`, `active-work-root`) is the one resolver; `todo-list.sh`, `todo-next.sh` (every flag), `task-query.sh`, `queue-op.sh` (previews read the snapshot, real runs use a worktree), `hud-data.sh` (identity and queue cells, tagged `active_repo`) and the ccxp-agent dispatcher ("Repo context per job", "Repo freshness"). `active-get` (the pointer file) stays only for the `/repo active` display.
- Read-only toward every repo: the scripts only read, and you must not run `cd`, `git checkout`, `git fetch` or any claim in another repo.
- Mutating work in a repo other than the cwd repo happens only in a worktree or fresh clone of it (the repo this session acts on: `active.sh work-root`, refused from another repo's clone unless `--repo` names the repo; any other repo: `/drive` Phase 1.5), never in its working tree. `/drive` does the same: `preflight.sh` answers `go repo=<path>` and the work runs in a fresh clone of it (`--no-active` keeps the cwd repo).
- `switch` only moves within this session's `CLAUDE_CONFIG_DIR` and GitHub account (the gate above); it never switches accounts or profiles itself.
- With a valid pointer the HUD's repo identity cells (name and slug, branch, worktree, dirty mark, behind/ahead, task) and its queue cell show the pointed clone, marked `⇄` (`(switched)` when wide); the autopilot cell and trend read that repo's data directory, ledger and CI stay with the session's clone, and a repo that cannot be resolved means the cwd clone. The cells read the active clone's `origin/<default>` and keep the existing rate-limited detached `git fetch origin <default>` (they write only inside `.git`, as for the cwd repo); it never touches the working tree.
