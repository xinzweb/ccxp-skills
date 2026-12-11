---
status: In Progress
estimation: 1
source: owner request 2026-12-10, follow-up of T20261210-136526
related: T20261210-136526
description: Repoint live Synx-Data-Labs/ccxp-skills references to xinzweb/ccxp-skills, guard with a lint, release 6.15.1
claimed_by: cc1-50ac6891:ebe6ac4cbc924367
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261210-211421: Repoint live ccxp-skills URLs to xinzweb and release 6.15.1

## Problem

- **Type**: bug
- Owner: "the RELEASE still shown hardcoded https://github.com/Synx-Data-Labs/ccxp-skills. The version is 6.15.0, but the URL didn't change."
- Live refs to the archived org repo: `hud/scripts/hud-version.sh:47` (`HVR_REMOTE_DEFAULT`), `hud/model.ts:21` (`PLUGIN_URL_DEFAULT`), `.claude-plugin/plugin.json` (`homepage`, `repository`), `README.md:21` (marketplace add), `hud/README.md`, `migrate-task/SKILL.md`, tests that expect the URL.
- Historical records (`dev/JOURNAL`, closed tasks, old PR links) stay unchanged.
- Add a lint or test so the old slug cannot return in live files; then cut patch release 6.15.1.
