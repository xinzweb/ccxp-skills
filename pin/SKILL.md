---
name: pin
description: Use when the user explicitly asks to pin, unpin or re-rank a task in a hub repo's dev/HUB.md, which opens a PR in the hub repo
argument-hint: "<repo>:T<id> [--before <repo>:T<id>] [--note <text>] | unpin <repo>:T<id>"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Change the ranking a hub repo keeps in `dev/HUB.md` (`## Pins`, see `task/hub.md`): pinned tasks come first in `/task list --hub`, everything else ranks by task id. Anybody may do it; the change is a PR in the hub repo (owner decision d237).

## Run

```bash
bash <skills-root>/pin/scripts/pin.sh pin   <ref> [--before <ref>] [--note <text>]   # also moves an existing pin
bash <skills-root>/pin/scripts/pin.sh top   <ref>                                    # rank 1
bash <skills-root>/pin/scripts/pin.sh unpin <ref>
```

- `<ref>` is `<repo>:T<id>` (member name or `owner/repo`), or a bare `T<id>` for the repo you are standing in.
- Add `--dry-run` first to print the resulting `## Pins` section (it still clones the hub to read it, pushes nothing); a real run prints the PR URL.
- Hub repo, first hit wins: `--hub-repo <owner/repo>`, env `CCXP_HUB_REPO`, `git config ccxp.hubRepo`, the current repo when its `origin/main` carries `dev/HUB.md`. Otherwise it stops with exit 2 and says so; never guess a hub.
- Other flags: `--clone-url <url>` (default `git@github.com:<hub>.git`), `--base <branch>` (default the hub's default branch).

## Behavior

- Clones the hub fresh into a temp dir (removed on exit), edits only `dev/HUB.md`, pushes a `pin/<verb>-...` branch and opens the PR with `_gh/land.sh`. The current repo and every member are never written (`dev/guidelines.md`, Multi-repo).
- Exit: 0 PR opened | 2 usage, no hub, no `HUB.md` | 3 nothing to change (already pinned there, or not pinned) | 4 repo is not under `## Members` | 5 `--before` target not pinned.
- A pinned task that the local repo registry shows as not open prints a warning (the member clone may just be stale); it is not an error.
- Drive the PR with `/pr address <number>` from the hub's own workflow; this skill only opens it. Check a hub file with `bash <skills-root>/task/scripts/hub-lint.sh --hub <path> [--tasks]` (warn-only).
- `/pin list` is `bash <skills-root>/task/scripts/todo-hub.sh --limit 20` (pins are the first rows).
