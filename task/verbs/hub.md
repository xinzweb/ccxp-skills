# `/task hub` — cross-repo view of a hub's member repos

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Argument

`[--hub <path>] [--worktree] [--json] [--limit N]` — read-only.

## Workflow

Run `bash <skills-root>/task/scripts/todo-hub.sh [--hub <path>] [--worktree] [--json] [--limit N]` and print it verbatim: a read-only cross-repo view, pins first, then ascending id. Format and rules: [`../../task/hub.md`](../../task/hub.md).
