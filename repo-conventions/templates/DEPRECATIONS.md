# Deprecations

Every live deprecation of this repo, and the task that removes it. Rules: the "Upgrade, migration and deprecation" doc (`upgrades.md` in ccxp-skills). Keep one row per line, the columns in this order; delete a row in the same PR that removes the thing.

| id | what | kind | use instead | since | remove in | removal task | gate |
|---|---|---|---|---|---|---|---|
| example | what is deprecated | name | its replacement | 1.2.0 | 2.0.0 | T20260101-000000 | extra condition before removal, or empty |

- `kind`: `name`, `status-value`, `key` or `behaviour`.
- `since`: the first release that carried the notice (`git tag --contains <commit>`).
- `remove in`: a MAJOR version, or `next MAJOR` until one is planned.
- `removal task`: a task id in `dev/TODO/` or `dev/PARKING/`; its body names the row id.
- Delete the example row when you add the first real one.
