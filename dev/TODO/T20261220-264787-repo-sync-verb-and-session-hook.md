---
status: In Progress
estimation: 1
source: owner conversation 2026-12-20 ("i kept running the sync ... prompt, anyway to automate it as part of the ccxp workflow?" then "file it")
type: feature
description: /repo sync fast-forwards the owner's registered clones; opt-in SessionStart hook does it for the session repo
claimed_by: cc1-9f320372:aa73969d2af07183
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261220-264787: `/repo sync` verb and opt-in SessionStart auto-sync

## Problem

- **Type**: feature
- The owner keeps typing a "sync ..." prompt to bring clones up to date; it should be part of the ccxp workflow.
- The dispatcher persona (`agent-pairing/assets/ccxp-agent.md`, "Repo freshness") says never pull the owner's clone, so nothing fast-forwards it today.
- Existing logic: `ccxp/scripts/sync-and-prune-branches.sh` (checks out main, pulls, prunes branches); too aggressive to reuse as is.

## Scope

- **`/repo sync [<name>|--all]`**: new verb, default `--all`.
  - Targets: the registered repos of this session's profile and GitHub account (registry plus the soft-switch gate of `/repo`; other-account or `unknown` repos are not touched and not listed as failures).
  - Per repo: `git fetch origin`, then `git merge --ff-only origin/<default>`, only when the clone is on its default branch with no modified or staged tracked files. Otherwise skip with the reason.
  - One output line per repo: `synced <old>..<new> (N commits)`, `current`, `skipped: <reason>`, `failed: <reason>`.
  - Never stash, reset, rebase, clean, check out another branch, force, or delete a branch, tag or worktree. Untracked files are left alone. No branch pruning.
  - Reuse logic from `ccxp/scripts/sync-and-prune-branches.sh` where it fits (default-branch detection, fetch), without its prune or checkout steps.
- **Opt-in SessionStart hook**: runs the same script quietly for this session's own repo.
  - Prints a line only on skip or failure; bounded time (about 12 s, like the freshness hook); never blocks session start.
  - Off switch `CCXP_AUTO_SYNC=0`.
  - **Recommendation: default OFF** (opt-in via `CCXP_AUTO_SYNC=1`), matching the owner's cautious stance: the hook moves a working tree under a live session, so the owner turns it on knowingly. `/repo sync` stays the explicit manual path.
- **Persona**: in "Repo freshness" say the hook (or `/repo sync`) does the fast-forward and the dispatcher never runs pull itself. The persona is at its size cap: shorten elsewhere in the same section and check the size test.
- **Docs**: README, HELP, command table, `repo/SKILL.md` argument list (and `repo/verbs/` if the verb gets a file); `agent-pairing/repo-freshness.md` "Never" bullet.
- **Tests (BATS)**: dirty clone skipped, non-default branch skipped, diverged history skipped, up-to-date, success, off switch, other-account repo not touched.

## Done

- MINOR change under the owner's rule: no version bump, no tag, no release.
- Merged through `/address-pr` with green CI; tests above pass; persona size test passes.
