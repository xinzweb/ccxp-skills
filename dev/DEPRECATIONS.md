# Deprecations

Every live deprecation of this repo, and the task that removes it. Rules: [`upgrades.md`](../upgrades.md). The table is read by the registry lint and by the release gate: keep one row per line, the columns in this order, and delete a row in the same PR that removes the thing.

| id | what | kind | use instead | since | remove in | removal task | gate |
|---|---|---|---|---|---|---|---|
| repo-conventions-alias | the skill `repo-conventions` (an alias of `/repo conventions`) and its notice helper `repo-conventions/scripts/deprecated.sh` | name | `/repo conventions` | 9.2.0 | next MAJOR | T20261217-263461 | the verb's scripts and templates stay in `repo-conventions/` until the removal task moves them or keeps the directory as a plain library, with every path reference updated |
