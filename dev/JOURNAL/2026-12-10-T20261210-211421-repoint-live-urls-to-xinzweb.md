---
status: Done
estimation: 1
source: owner request 2026-12-10, follow-up of T20261210-136526
related: T20261210-136526
description: Repoint live Synx-Data-Labs/ccxp-skills references to xinzweb/ccxp-skills, guard with a lint, release 6.15.1
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261210-211421: Repoint live ccxp-skills URLs to xinzweb and release 6.15.1

## Problem

- **Type**: bug
- Owner: "the RELEASE still shown hardcoded https://github.com/Synx-Data-Labs/ccxp-skills. The version is 6.15.0, but the URL didn't change."
- Live refs to the archived org repo: `hud/scripts/hud-version.sh:47` (`HVR_REMOTE_DEFAULT`), `hud/model.ts:21` (`PLUGIN_URL_DEFAULT`), `.claude-plugin/plugin.json` (`homepage`, `repository`), `README.md:21` (marketplace add), `hud/README.md`, `migrate-task/SKILL.md`, tests that expect the URL.
- Historical records (`dev/JOURNAL`, closed tasks, old PR links) stay unchanged.
- Add a lint or test so the old slug cannot return in live files; then cut patch release 6.15.1.

## Closed (2026-12-10)

- Shipped in [PR #8](https://github.com/xinzweb/ccxp-skills/pull/8): live refs repointed in `hud/scripts/hud-version.sh`, `hud/model.ts`, `.claude-plugin/plugin.json` (homepage, repository), `README.md`, `hud/README.md`, `migrate-task/SKILL.md`, `dev/docs/cross-account-bus-spec.md` and the tests that expect the URL.
- Guard: `tests/no_stale_org_slug.bats` fails when any tracked file outside `dev/JOURNAL`, `dev/TODO`, `dev/PARKING` names the old slug.
- Left unchanged on purpose: historical PR links in `dev/JOURNAL` and open task text, and the `Synx Data Labs` author/owner name and org URL in the manifests (the organization still authors the plugin).
- Release 6.15.1 follows in a separate bump PR plus `claude plugin tag`.
- `hud/pure.test.ts` was edited consistently but not run locally (needs the Claude Code test harness); the bats suite for the touched areas passes.
- Quality probe: skipped, change is a mechanical string replacement plus one guard test.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, mechanical replacement; the guard test was verified failing on a planted slug
- Verification (`superpowers:verification-before-completion`): yes, bats and unittest rerun
- Systematic debugging (`superpowers:systematic-debugging`): no
- Receiving code review (`superpowers:receiving-code-review`): see PR
