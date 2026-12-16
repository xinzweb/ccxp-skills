# Router recipe: verbs + deprecated aliases (alias steps are history: the task aliases were removed in 8.0.0)

Several skills share one noun (the task family became `/task <verb>`): fold them into one router instead of keeping N list entries. Worked example: `task/`. Referenced from `skill-conventions` §8.

1. **Router**: `<noun>/SKILL.md` holds only the verb table; each verb's body lives in `<noun>/verbs/<verb>.md`, loaded on demand (§3 positional verbs; no verb prints the table, never default to one).
2. **Alias**: keep each old skill directory as a thin forwarder (a thin file; the task aliases that used this shape were removed in 8.0.0).
   - Description: `Use when the user types /<old>: deprecated alias for /<noun> <verb>, use /<noun> <verb> instead`.
   - Step 1 runs a shared notice helper (`<old> <verb>`) and shows its output first, even unattended; step 2 reads `verbs/<verb>.md`.
   - The old skill's scripts stay in place (paths are hard-coded across tests until the removal release).
3. **Notice**: one shared helper is the single source of the sentence (`/<old> is deprecated, use /<noun> <verb> instead; it will be removed in the next major release.`), asserted in a bats test. A typed `/<old>` bypasses `PreToolUse` hooks, so the alias text, not a hook, is the mechanism.
4. **Call sites first**: migrate every reference to the new form before advertising the release.
   - `repo-conventions/scripts/lint_task_aliases.py` then blocks new uses.
   - Its exemptions are data in `task_aliases_exempt.json`: each has a `why`; temporary ones carry `remove_by`, deleted by the task that migrates the file.
5. **Release**: adding the router and aliases is MINOR; deleting the aliases is MAJOR (guidelines SemVer rubric). File the removal as a parked task up front so the promise is tracked.
6. **Docs**: one README table row for the router, and a short "Renamed" table until the removal release.
