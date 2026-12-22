# `/repo sync`

> `<skills-root>` = the `repo` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Run `bash <skills-root>/repo/scripts/repo.sh sync [<name>|--all]` and show the output as is: one line per repo, `synced <old>..<new> (N commits)`, `current`, `skipped: <reason>` or `failed: <reason>`.

- Scope: the registered repos of this session's profile and GitHub account (the soft switch gate); others are not touched and are only counted in a last line. A named repo of another profile or account exits 7 with nothing touched; no match exits 4.
- A clone is fast-forwarded (`git fetch origin`, `git merge --ff-only origin/<default>`) only when it is on its default branch with no modified or staged tracked file. Wrong branch, dirty tracked files, diverged history, an untracked or ignored file the merge would overwrite, an existing `index.lock` or an unfinished merge, rebase, cherry-pick, revert or bisect are `skipped` with the reason. The clone is checked again after the fetch, right before the merge.
- Never stash, reset, rebase, clean, check out another branch, force, prune, or delete a branch, tag or worktree; untracked files stay. Not `sync-and-prune-branches.sh` (that one prunes); use `/pr cleanup` for pruning.
- Exit 1 when any repo `failed`. Do not retry a skip: tell the owner the reason.
- Automatic sync, on by default: the same rules fast-forward this session's own clone and its active repo, at session start and while the session runs (`repo/scripts/session-sync.sh`).
  - When:
    - at session start, bounded to 7 s, at the end of `hooks/session-brief-hook.sh freshness` (never in parallel with its fetch);
    - at each prompt, which includes a background job reporting back (`UserPromptSubmit`, an `async` hook: no prompt waits for it);
    - at the end of `/pr address`'s merge step, when the merged repo is the session's.
  - Limits: one check per clone every 3 minutes (`CCXP_SYNC_INTERVAL`, seconds; the merge step skips this limit), one run at a time, nothing when `git ls-remote` shows the default branch holds nothing new or while `index.lock` exists. The merge step waits about 30 s for a run already going.
  - Targets: the folder the session started in (not the one it `cd`'d into) and the active repo; never a linked worktree, never a repo of another profile or account.
  - Output: silent on success; a `Repo sync:` line only for a skip or failure, and during the session a lasting one (dirty, other branch, diverged, a file that would be overwritten) once per session and reason.
  - Off switch: `CCXP_AUTO_SYNC=0` in the environment; it is the only value that turns it off (unset, `1`, empty or anything else leaves it on).
