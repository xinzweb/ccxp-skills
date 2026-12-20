---
status: Done
estimation: 1
source: owner request, job 1388, 2026-12-20
type: feature
description: Rename ccxp skills into two tiers (tier 1 verb, tier 2 domain + action)
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261220-277266: Rename ccxp skills into two tiers (tier 1 verb, tier 2 domain + action)

## Problem

- **Type**: feature
- Owner: "pointer rename, then ccxp rename"; "tier 1: verb, just an action. tier 2: domain + action".
- Recipe: `skill-conventions/router-recipe.md`. One PR per child: T20261220-850180, T20261220-238879, T20261220-315010, T20261220-291255, T20261220-162828, T20261220-665895, T20261220-660896, T20261220-279121.
- Vendored upstream skills are not renamed. Pointer's `setup-ccx` is now `/accounts claude` in `repo/SKILL.md`, `_repos/repos.sh`, `dev/docs/cross-account-bus-spec.md`.
- Deleting the aliases is the next MAJOR: tracked as T20261220-170310 (parked).
- Part of T20261220-277266. Versioning: adds routers and aliases (MINOR); no version bump, tag or release.

## Closed (2026-12-20)

- Done in ten PRs (eight child tasks): tasks filed (#766), foundation (#767), `/pr` (#770), `/ci` (#777), `/mail` (#781), `/slack` (#782), `/check` (#783), `/support` (#784), singles (#785), and this docs PR.
- Old to new: address-pr, gcpr, land, cleanup-branch to `/pr address|land|land|cleanup`; labrun-rca, nightly-rca, nightly-check to `/ci alert|nightly|check`; email-triage, inbox-clean to `/mail triage|clean`; slack, slack-check-reply to `/slack send|replies`; design-score, quality-probe, secrets-check, proof-read, verification-before-completion to `/check design|probe|secrets|docs|done`; customer-support to `/support <verb>`; verify-site, memory-to-skill, translate-patent, 1password-env-setup, help-net, biz-review to `/site verify`, `/memory distill`, `/translate patent`, `/env setup`, `/net help`, `/biz review`; diagnosing-bugs to `/diagnose`.
- Every old name stays as a thin forwarder alias with a one-line notice from `_alias/notice.sh`; `slack` is the one old name that became a router itself (a bare `/slack <text>` now prints the verb table). Scripts stay in the old directories.
- This PR: pointer fixes, `/accounts claude` replaces `setup-ccx` in `repo/SKILL.md`, `_repos/repos.sh` and `dev/docs/cross-account-bus-spec.md`, the persona exemption is gone from the alias lint (the persona text was migrated within its size cap), the naming tiers are in `skill-conventions`, the routers tell verb files that `$ARGUMENTS` means the arguments after the verb.
- Not an alias: `/slack <text>` stopped posting (the old name is the new router), so it has no registry row and counts as a breaking change for the next release classification (SemVer rubric: behaviour removed); every call site in this repo was migrated to `/slack send`.
- No version bump, tag or release. Deleting the aliases is the next MAJOR: T20261220-170310 (parked).

## Skills invoked

- TDD: yes where code changed (lint, notice helper, path guard test)
- Verification: yes, local lints and ratchets, independent reviews of every PR, CI before every merge
