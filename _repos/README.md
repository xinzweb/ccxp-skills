# `_repos/` — repo registry lib

Multi-repo awareness for the ccxp suite: find the repos on this machine, list them, and resolve a name to a path. Backs the `/repo` skill.

Commands are shown relative to the plugin root; skills call them as `<skills-root>/_repos/repos.sh`.

## Surface

- `bash _repos/repos.sh scan [path] [--depth N] [--all] [--roots a:b]`
  - Finds repos and writes the registry and cache; prints a table and "N added, M removed, K unchanged".
  - A repo is a folder with a `.git` (dir or file) and a `dev/TODO/` directory.
  - No path: the siblings of the current repo's main worktree (depth 1) plus every remembered root.
  - Depth: default cap 2 (children plus the `owner/repo` level, only through plain non-git folders); `--depth 1` is children only; `--depth N` is a hard cap.
  - `--all` lists any git repo and is display-only (nothing is written).
  - `--roots a:b` or `CCXP_REPO_ROOTS=a:b` override the roots for one call and are not remembered.
- `bash _repos/repos.sh list [--json] [--fresh]`
  - Reads the registry; adds live fields (branch, dirty, open-task count, top queue line); marks the current repo `*`.
  - Linked worktrees get their own indented rows; stale paths are omitted with a hint (only `scan` prunes).
  - Live fields come from the cache while it is under 10 minutes old and unchanged; `--fresh` recomputes.
- `bash repo/scripts/repo.sh sync [<name>|--all]` (`repo/scripts/repo-sync.sh`; `/repo sync`)
  - Fast-forwards (`git fetch origin`, `git merge --ff-only origin/<default>`) the registered clones of this profile and GitHub account (the soft switch gate, `CCXP_REPO_PROFILE_SH` / `CCXP_REPO_ACCOUNT_SH` in tests); others are only counted.
  - Only a clone on its default branch with no modified or staged tracked file; one line per repo: `synced <old>..<new> (N commits)`, `current`, `skipped: <reason>`, `failed: <reason>`. Never stash, reset, rebase, clean, switch branch, force, prune or delete; untracked files stay.
  - Exit: 0 | 1 a repo failed | 2 usage | 4 no match | 7 named repo of another profile or account.
  - Automatic, on by default: `repo/scripts/session-sync.sh` applies the same rules to the session's own clone and active repo, at session start, at each prompt (a background job's report included, `async`, one check per 3 minutes) and after `/pr address` merges. `CCXP_AUTO_SYNC=0` turns it off; any other value leaves it on. Details: [`repo/verbs/sync.md`](../repo/verbs/sync.md).
- `bash _repos/repos.sh paths`
  - Registered repo roots plus a live depth-1 sibling scan of the current repo; unique, no writes. Used by `_taskid/in-this-repo.sh`.

- `bash _repos/repos.sh resolve [query] [--any]`
  - Prints the absolute path of one repo; sourceable as `repo-resolve [--repo X] [--any]` from `_repos/resolve.sh`.
  - Order: `--repo` > `$CCXP_REPO` > git toplevel of `$PWD` > error. A value starting with `/`, `./`, `../` or `~` is a path; anything else is a name.
  - Names match `name`, `owner/name` and `aliases` case-insensitively (ASCII case folding only); the first tier with a hit wins and is never widened (exact, prefix, substring, subsequence).
  - Paths must be a registered repo (or one of its worktrees or subfolders); `--any` accepts any git work tree. The `$PWD` fallback needs `dev/TODO/` unless `--any`.
  - Exit: 0 one repo | 2 usage or not in a git repo | 3 ambiguous (candidate lines on stdout) | 4 no match | 5 refused | 6 malformed registry.
  - Never mutates and never `cd`s.
- `bash _repos/repos.sh switch [<query>|--reset|--clear|-]`
  - Resolves like above and writes the **active repo** pointer; prints one line `working repo: <slug> (<path>)`. A name with no match first runs one scan (remembered roots plus the parent folder of the cwd repo) and retries once. Never changes directory, never checks out or fetches.
  - No query, `--clear`, `--reset` or `-`: removes the pointer. Naming the cwd repo also removes it (that is the default).
  - Soft switch gate (T20261214-664125): a switch into another repo runs `agent-pairing/scripts/repo-profile.sh` and `repo-account.sh`; only same profile + same GitHub account switches. Anything else exits 7, writes nothing and prints `cd <path> && ccx --anchor <anchor>`. `CCXP_REPO_PROFILE_SH` and `CCXP_REPO_ACCOUNT_SH` override the two checks (tests).
  - Autopilot binding (T20261214-213302): while this session's record carries an `autopilot_bind` the switch, in every form, exits 8 with `autopilot binding exists (autopilot on|paused for <repo>); run /autopilot off first` and writes nothing. It reads only this session's record.
- `bash _repos/repos.sh active`: prints the pointer, or `none`.
- `_repos/gh-config.sh` (sourceable): which `GH_CONFIG_DIR` a shell started in a folder would have (`gh-config-envrc-lookup`, `gh-config-dir-from-envrc`, `gh-config-dir`: direnv, else the `.envrc` and `source_up` chain). The one home of that rule: the HUD (`hud-lib.sh`) and `repo-account.sh` both source it.
- `_repos/active.sh` (`get | set <path> | clear | file | resolve | work-root <id> <slug> [--repo <path|name>] | snapshot <repo>`, sourceable): the one reader/writer of the pointer and the one resolver of the repo a session acts on.
  - File: `${CCXP_ACTIVE_REPO_FILE:-<profile dir>/state/ccxp-active-repo}`, one absolute path, mode 600, written with temp + mv.
  - `set` and `clear` also write `active_repo` (the repo folder name, empty on clear) into this session's registry record via `_session/session.sh active-repo`; that is the only field changed (anchor, label, slot, folder and bus address stay as they are). Best effort: no registry or no resolvable session changes nothing. The HUD chip reads it.
  - `active-get` exits 0 (valid), 1 (none), 3 (stale: folder gone or no longer a repo with `dev/TODO/`; ignored with a note).
  - `active-queue-dir` is what read-only backlog scripts call: the `active-resolve` repo when it is not the cwd's (never the pointer file), else `.`. `active-snapshot <repo>` extracts that repo's `dev/TODO` and `dev/PARKING` from `origin/<default>` (`git archive`, cached per repo and commit under `${CCXP_SNAPSHOT_DIR:-$TMPDIR/ccxp-active-snap-<uid>}`, note file `.ccxp-snapshot-of`; no origin ref = rc 1 and the caller reads the working tree and says so). `active-work-root <id> <slug>` is where a mutating verb works: `.` for the cwd repo, else its own worktree of the session's repo (`_worktree/self-isolate.sh acquire`, branch `t<id>-<slug>`).
  - `active.sh resolve` / `active-resolve` (T20261214-213302): the repo this SESSION acts on, record first and never the pointer file: the record's `active_repo_path` (a repo with `dev/TODO`), else its `active_repo` folder name matched exactly against the registry, else the cwd repo (a reason on stderr when a stored name cannot be used). `/autopilot on` binds it; `/task` and `/drive` follow it in their own parts of T20261213-371253.
  - `set` also stores `active_repo_path` (the absolute clone path) next to the name; `clear` drops both.
  - Followers (T20261214-100864; all through `active-resolve`): `todo-list.sh`, `todo-next.sh` (every flag; they read the `origin/<default>` snapshot), `task-query.sh`, `queue-op.sh` (previews read the snapshot; a real run uses `active-work-root`, a worktree of the session's repo), `hud-data.sh` (identity, queue, autopilot cells), `todo-hub.sh` (finds the hub repo; its members come from `dev/HUB.md` and the registry, read at `origin/<default>`: its `HUB.md` with `git show`, members with `git archive`).
  - Explicit `--repo <name|path>` (repo-resolve; beats the pointer): `todo-list.sh`, `todo-next.sh`, `task-query.sh`; `queue-op.sh --repo` and `/task migrate`'s target also accept a registry name.
  - Writers follow it only through a worktree or ephemeral clone, never the repo's working tree (`/task stage|top|bottom`: `active-work-root`; `/autopilot` since T20261214-213302; `/drive` since T20261214-565295: `preflight.sh` answers `go repo=<path>` and the work runs in a fresh clone of it).
  - **Which repo a write acts on** (T20261217-350760; the one home of this rule, the verb docs link here):
    - `--repo <path|name>` wins and nothing else is read: the cwd checkout (or a worktree of it) is used as is; any other clone, even of the same origin, gets its own worktree (it needs an origin: a repo without one fails with `no origin remote`, except through `queue-op.sh`, which writes it directly); a path that already is a linked worktree is used as given.
    - Else the session's repo (`active-resolve`). When the cwd is inside a git repo and that repo is ANOTHER one, `active-work-root` refuses: exit 7, nothing created, one message naming both repos and the two ways out (`--repo`, `CCXP_NO_ACTIVE=1`). Why refuse and not use the cwd repo: a session that switched on purpose would otherwise write silently into the wrong repo. Outside any git repo the session's repo applies.
    - `DRIVE_NO_ACTIVE=1` or `CCXP_NO_ACTIVE=1` (only the value `1`) switch the session's repo off for `active-resolve`, `active-queue-dir` and `active-work-root`: the cwd repo, whatever `/repo switch` left. `/drive`'s preflight reads `DRIVE_NO_ACTIVE` itself as well.
    - Reads (`list`, `next`, `query`, the HUD) keep following the session's repo; only writes refuse.

- `bash _repos/worktrees.sh list|sweep [--repo DIR] [--apply] [--min-age HOURS]`: worktree lifecycle, see "Worktrees" below.

## Worktrees

One name and place per kind, so a sweep can tell a finished worktree from a live one.

| Kind | Location and name | Created by | Swept |
|---|---|---|---|
| `job` | `<repo>/.claude/worktrees/t<id>-<slug>` (`<id>` bare id, `<slug>` filesystem-safe; PR checkouts use `<pr-number>-pr`) | `_worktree/self-isolate.sh acquire`, a dispatcher's `isolation: "worktree"` job, and the persona's other-repo rule (use the same path inside that repo's clone, not a free-form scratch dir) | yes |
| `legacy` | `<parent>/<repo>-wt-<name>`, the old sibling folders | by hand, before this convention; create no new ones | yes |
| `other` | anywhere else (the owner's own checkouts) | by hand | never |

- `/tmp` clones (`/tmp/T<id>-<slug>-target`, `/tmp/autopilot-clone-*`) are not worktrees: `/drive` and `/autopilot off` remove them.
- `.claude/worktrees/` is added to the clone's local `info/exclude` by `acquire`, so it never shows in `git status`.
- `list` prints `STATE<TAB>KIND<TAB>BRANCH<TAB>PATH<TAB>REASON` per linked worktree (`stale` or `keep`).
- `sweep` is a dry run unless `--apply`. A worktree is stale only when all hold:
  - kind `job` or `legacy`, not locked, on a branch (not detached);
  - no uncommitted changes, untracked files included;
  - every commit is already on `origin/<default>` (ancestor, or its patch is there, which covers rebase merges); `[gone]` upstream is reported but never enough alone;
  - no live process has its cwd inside it (`lsof`; no `lsof` means keep everything);
  - its newest `HEAD`/index activity is at least `--min-age` hours old (default 24), so a just-acquired worktree is never swept.
- Removal never deletes outright: the directory goes to the Trash through `agent-pairing/scripts/trash.sh` (`CCXP_TRASH_SH` overrides the path), and only after that succeeded `git worktree prune` drops the registration. A failed trash keeps the worktree (exit 1). The branch is left to `/pr cleanup`.
- Callers: `/pr cleanup worktrees [--apply]`, and `ccxp/scripts/sync-and-prune-branches.sh --worktrees` (dry-run report only).

## Files

- Registry `ccxp-repos.json` under `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`: `{roots, exclude, repos:[{path, name, slug, aliases}]}`.
  - Hand-edit `aliases` and `exclude` (basename globs); a re-scan keeps them.
  - A malformed file aborts the command with exit 6 and is never overwritten.
- Cache `state/ccxp-repos.json` in the same config dir: live fields, written by `scan` and `list`.
- Both files hold user-specific paths and are never shipped.

## Guarantees

- Scanned repos are only read (`git -C`, `--no-optional-locks`, `core.fsmonitor=false`, `GIT_NO_LAZY_FETCH=1`): no index refresh, no fsmonitor daemon, no lazy fetch; no claims, no network.
- Linked worktrees collapse under their main repo; submodules and symlinks are skipped; scans never descend into a repo.
- All stored and compared paths are physical (`pwd -P`).
- Needs `jq`; works on bash 3.2 (macOS) and Linux.
