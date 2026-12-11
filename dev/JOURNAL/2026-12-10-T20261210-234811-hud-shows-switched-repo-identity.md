---
status: Done
estimation: 3
source: owner request, job 1912, 2026-12-10
related: T20261209-117117
description: HUD repo identity cells follow the /repo switch pointer
claimed_by:
claimed_role:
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

## TLDR

- **Type**: feature
- **Problem**: `/repo switch` re-points only the HUD queue cell; the repo, branch, dirty and task cells keep showing the cwd clone (`hud/scripts/hud-data.sh`, old lines 38-60 vs 118-131).
- **Solution**: resolve the pointer once at the top of `hud-data` (`id_root`) and compute the identity fields from it; emit `active_repo`; the repo cell shows a `⇄` marker.

## Context

- Pointer reader: `_repos/active.sh` `active-get` (exit 0 valid, 3 stale, 1 none); already sourced by `hud-data.sh`.
- Verified: `sl-*` helpers and `hud-behind-json` all take a root argument, so no new git code is needed.
- Behind/ahead, gh account and queue already cache per root; the detached fetch stays the existing rate-limited one.

## Solution

- `hud-data.sh`: `id_root` = valid pointer differing from the cwd clone, else the cwd clone. Task label, branch, worktree, slug, head, dirty, gh account, behind, repo name and queue use it. Autopilot, ledger, CI, trend, bus stay with the session clone (their state belongs to the running session).
- Helper JSON gains `active_repo` (name or null); `parseHelper` reads it; `repoVariants` (`hud/model.ts`) prefixes the `⇄` glyph and adds `(switched)` in the two widest forms.
- Alternatives rejected:
  - A `repo: <name> (switched)` text cell: longer, loses the glyph in narrow forms.
  - Moving autopilot and CI to the pointed clone too: those describe the running session, and the AP files are written by it.
- Tests are hermetic: `isolate_claimant_state` now also points `CCXP_ACTIVE_REPO_FILE` at a missing file (a real pointer on the developer's profile broke `hud_queue_source.bats` test 89).

## Test plan

- [x] `tests/repo_active.bats` "HUD identity cells follow the pointer": branch, repo, repo_root, dirty follow; cwd unchanged; HEAD and branches of both clones unmoved; cleared and stale pointers fall back to cwd.
- [x] `hud/pure.test.ts`: `parseHelper` reads `active_repo`; the repo cell shows `⇄ acme/team (switched) @ main`, narrow forms keep `⇄`, null means no marker (bun not available here; run in CI or locally with `bun test`).
- [x] Render budget: `hud-data.sh` on this repo runs in about 1.4 s total, no extra git work beyond the same calls on another root.

## Root cause

- Not a defect: T20261209-117117 deliberately limited the pointer to the queue cell (`hud/scripts/hud-data.sh`, the `qroot` block), and `repo/SKILL.md` said so in its last bullet.
- Introduced in `f628a1e` (2026-12-09, `/repo switch` pointer); a deliberate scope cut, not an oversight.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/scripts/hud-data.sh` | `88-140` | resolve `id_root`, compute identity and queue from it, emit `active_repo` |
| `hud/model.ts` | `815-845` | `repoVariants` marker; `parseHelper` field |
| `types/index.d.ts` | `250-253` | `HelperData.active_repo` |
| `tests/repo_active.bats`, `hud/pure.test.ts`, `tests/test_helper.bash` | n/a | tests and hermetic pointer |

## Done criteria

- [x] Identity cells follow a valid pointer: `tests/repo_active.bats` HUD identity cells follow the pointer test.
- [x] Stale or cleared pointer is the cwd behaviour: `tests/repo_active.bats` HUD identity cells follow the pointer test.
- [x] Read-only toward the pointed clone: `tests/repo_active.bats` HUD identity cells follow the pointer test (HEAD and branch asserts); `hud/scripts/hud-data.sh:90`.
- [x] Marker visible: `hud/pure.test.ts` repo cell test `a /repo switch pointer shows the marker`.
- [x] Docs updated: `hud/README.md:76`, `hud/HELP.md:18`, `repo/SKILL.md:59`.

## Closed (2026-12-10)

- Shipped in PR #12; verified: `tests/repo_active.bats`, `tests/hud_data.bats`, `tests/hud_queue_source.bats`, `tests/hud_lib.bats` pass (142 ok).
- Unverified here: `hud/pure.test.ts` (no `bun` on this machine; CI or the owner runs `bun test`).
- External: the HUD marker looks right only in a live session after the plugin update.
- Quality regression (shellcheck_info): the probe counts info-level findings over whole touched files (hud-data.sh, test_helper.bash); the 10 are pre-existing SC2155-style notes, this change adds none (shellcheck errors and warnings are 0).
- Follow-ups: none.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no - the BATS and pure tests were written alongside the change, not red first
- Verification (`superpowers:verification-before-completion`): yes - ran the affected BATS files and the doc lint before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no - the one failure (a real pointer leaking into `hud_queue_source.bats`) was obvious
- Receiving code review (`superpowers:receiving-code-review`): see PR
