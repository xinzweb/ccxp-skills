# Deprecations

Every live deprecation of this repo, and the task that removes it. Rules: [`upgrades.md`](../upgrades.md). The table is read by the registry lint and by the release gate: keep one row per line, the columns in this order, and delete a row in the same PR that removes the thing.

| id | what | kind | use instead | since | remove in | removal task | gate |
|---|---|---|---|---|---|---|---|
| blocked-by | `status: Blocked by T<id>` and its compat reader | status-value | `depends_on:` | 7.5.0 | 8.0.0 | T20261211-125733 | window counted from E3 rollout step (e), 7.5.0, not from the first warning in 6.7.0; migration T20261124-177980 run in every consumer repo; `remove in` follows the owner's answer to Q3 of T20261215-206625 |
| needs-key | the `needs:` key and its readers | key | `depends_on:` entries (`ext:`, `person:`) | 7.6.0 | 8.0.0 | T20261211-503774 | `todo-deps.sh migrate` run in every consumer repo, no `needs:` line left; `remove in` follows the owner answer to Q3 of T20261215-206625 |
