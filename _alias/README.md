# `_alias/` — deprecated skill aliases

Shared library for the forwarder skills that the two-tier rename left behind (T20261220-277266). Recipe: [`skill-conventions/router-recipe.md`](../skill-conventions/router-recipe.md).

- `notice.sh <old> <domain> [<verb>]` prints the one-line deprecation notice. It is the only place the sentence is written; every alias skill runs it as step 1 and shows its output first.
- Each old skill directory keeps its `scripts/` where they are (paths are hard-coded across tests until the removal release); only the SKILL.md body moved to `<domain>/verbs/<verb>.md`.
- Removal: T20261220-170310 (next MAJOR). Registry rows: `dev/DEPRECATIONS.md`.
