---
status: In Progress
estimation: 1
source: owner request, job 1912, 2026-12-10
description: HUD repo identity cells follow the /repo switch pointer
claimed_by: cc1-50ac6891:944ff2e799ca9cf6
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261210-234811: HUD repo identity cells follow the /repo switch pointer

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner: "in the hud, can I see the /repo switch identified clone instead of the working dir clone?"
- Today `/repo switch` writes the pointer (`_repos/active.sh`); only the HUD queue cell follows it (`hud/scripts/hud-data.sh`, `active_repo` tag); repo name, slug, branch, dirty state and task cells show the cwd clone.
- Wanted: with a valid pointer the identity cells show the pointed clone, with a small visible marker; no pointer or stale pointer keeps cwd behaviour.
- Constraints: read-only toward the pointed clone (`git -C`, `origin/<default>`, existing rate-limited detached fetch, no checkout); render time within budget via the existing caches.
- Update `hud/README.md`, `hud/HELP.md`, `repo/SKILL.md` and the BATS and TS tests; then cut a release (series per d229).
