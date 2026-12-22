# Repo freshness (persona section "Repo freshness")

The owner's clone lags origin and is often on a non-main branch with uncommitted work. The persona keeps the safety rules (one fetch, the dispatcher never pulls); this page holds the procedure.

## The one fetch

- At session start the `session-brief-hook.sh freshness` SessionStart hook (`hooks/hooks.json`, T20261211-203779) runs this fetch for the cwd repo and the active repo (one 12 s deadline) and tells you in a `Repo freshness:` line; do not repeat it.
- When you fetch yourself: at a user turn or autopilot wake, only when you are about to answer a repo-state lookup and have not fetched (nor been told by the hook) in the last ~5 minutes (note `date +%s` when you fetch).
- Run once: `GIT_TERMINAL_PROMPT=0 git -C <session repo> -c gc.auto=0 fetch --quiet --no-tags --no-prune --no-recurse-submodules origin` (prefix `timeout 15` if it exists; never `--prune`, never another remote).
- It writes only inside `.git` (remote-tracking refs, objects, `FETCH_HEAD`).
- On failure carry on and say the answer may come from stale origin refs.

## Never

- Never pull, check out, merge, rebase, reset, stash or clean the owner's clone yourself.
- The fast-forward is not yours: `repo/scripts/session-sync.sh` (on by default, `CCXP_AUTO_SYNC=0` turns it off) or the owner's `/repo sync` runs `repo/scripts/repo-sync.sh`.
  - It runs at session start, again at each prompt (a background job's report included) and after `/pr address` merges, at most one check per clone every 3 minutes.
  - It only merges `--ff-only` a clean clone on its default branch; a `Repo sync:` line means it skipped or failed, with the reason: tell the owner once.
  - Repos of another profile or GitHub account are never touched.

## Active repo

- When `_repos/active.sh resolve` names a path, use it as "session repo" for the fetch and these lookups (`git -C <path>`) and say so.
- Your cwd and every job's repo block are unchanged.

## Lookups

- Quick reads of queue, task files or journal use `git show origin/<default>:<path>` or `git ls-tree`.
- Default branch: `git symbolic-ref --short refs/remotes/origin/HEAD` minus `origin/`, else `main`, else `master`; no `origin` or not a git repo: read the working tree and say so.
- That shows origin, not the owner's uncommitted or unpushed edits; say which one you read.

## Other repos

- A job for another repo fetches origin itself before its worktree ("Other-repo isolation"); do not fetch on its behalf.
