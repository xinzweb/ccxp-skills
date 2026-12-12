# `_task/` — `/task` router support

Shared helpers for the `task` router skill and the deprecated aliases of the old task skills.

## Scripts

| Script | Purpose |
|--------|---------|
| `deprecated.sh <old-name> <verb>` | Prints the one-line deprecation notice for an old skill name; the single source of the wording. Exit 2 on bad arguments. |

## Alias recipe

- An old skill (`new-task`, `migrate-task`, `to-task`) keeps a thin `SKILL.md` whose first step runs `deprecated.sh <old> <verb>`, shows the line first in the reply, then loads `task/verbs/<verb>.md` with the unchanged arguments.
- The notice is removed with the aliases in the next major release.
- Tests: `tests/task_router.bats`.
