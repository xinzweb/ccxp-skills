# Deprecations

Every live deprecation of this repo, and the task that removes it. Rules: [`upgrades.md`](../upgrades.md). The table is read by the registry lint and by the release gate: keep one row per line, the columns in this order, and delete a row in the same PR that removes the thing.

| id | what | kind | use instead | since | remove in | removal task | gate |
|---|---|---|---|---|---|---|---|
| address-pr-alias | the skill `address-pr` (an alias of `/pr address`) and its notice call to `_alias/notice.sh` | name | `/pr address` | next | next MAJOR | T20261220-170310 | the skill's scripts stay in `address-pr/` until the removal task moves them or keeps the directory as a plain library, with every path reference updated |
| gcpr-alias | the skill `gcpr` (an alias of `/pr land`) and its notice call to `_alias/notice.sh` | name | `/pr land` | next | next MAJOR | T20261220-170310 | the skill's scripts stay in `gcpr/` until the removal task moves them or keeps the directory as a plain library, with every path reference updated |
| land-alias | the skill `land` (an alias of `/pr land`) and its notice call to `_alias/notice.sh` | name | `/pr land` | next | next MAJOR | T20261220-170310 | the skill's scripts stay in `land/` until the removal task moves them or keeps the directory as a plain library, with every path reference updated |
| cleanup-branch-alias | the skill `cleanup-branch` (an alias of `/pr cleanup`) and its notice call to `_alias/notice.sh` | name | `/pr cleanup` | next | next MAJOR | T20261220-170310 | the skill's scripts stay in `cleanup-branch/` until the removal task moves them or keeps the directory as a plain library, with every path reference updated |
