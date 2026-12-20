---
status: Open
estimation: 1
source: owner request, job 1388, 2026-12-20
type: feature
description: Rename ccxp skills into two tiers (tier 1 verb, tier 2 domain + action)
---

# T20261220-277266: Rename ccxp skills into two tiers (tier 1 verb, tier 2 domain + action)

## Problem

- **Type**: feature
- Owner: "pointer rename, then ccxp rename"; "tier 1: verb, just an action. tier 2: domain + action".
- Recipe: `skill-conventions/router-recipe.md`. One PR per child: T20261220-850180, T20261220-238879, T20261220-315010, T20261220-291255, T20261220-162828, T20261220-665895, T20261220-660896, T20261220-279121.
- Vendored upstream skills are not renamed. Pointer's `setup-ccx` is now `/accounts claude` in `repo/SKILL.md`, `_repos/repos.sh`, `dev/docs/cross-account-bus-spec.md`.
- Deleting the aliases is the next MAJOR: tracked as T20261220-170310 (parked).
- Part of T20261220-277266. Versioning: adds routers and aliases (MINOR); no version bump, tag or release.
