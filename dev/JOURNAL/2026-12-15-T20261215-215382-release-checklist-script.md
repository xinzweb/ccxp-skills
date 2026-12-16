---
status: Done
scheduled: 2026-12-14
estimation: 2
depends_on: [T20261215-208108]
source: design T20261215-206625 (PR 533), sub-task of the generic upgrade, migration and deprecation process
related: T20261215-206625
type: feature
description: one script prints what the release gate in upgrades.md section 7 needs
claimed_by:
claimed_role:
claimed_session:
---

# T20261215-215382: release-checklist.sh: due deprecations, units since the last tag, release notes block

## TLDR

- **Type**: feature (code: one script plus bats)
- **Problem**: the release gate (D7) is read by hand from the registry and `git diff <tag> -- migrate/migrations`.
- **Solution**: `release-checklist.sh <version>` prints due rows, rows too early, `since: next` leftovers, new units with number check, and the notes block skeleton.

## Problem

- Release steps in `dev/guidelines.md` 5 and 6 name checks no script performs; T20261215-206625 D7.

## Solution

- Script under `migrate/scripts/` or a new `release/` helper dir (decide by where `tests/` and `skill-coverage` expect scripts; a skill with a SKILL.md owns it).
- Input: the version being cut; reads `dev/DEPRECATIONS.md`, `git tag`, `git diff <last-tag> -- migrate/migrations`; prints sections Due, Too early, Leftover `next`, Units added, and a Release notes skeleton (Deprecated, Removed, Migrations due, Owner steps after updating). Exit 1 on Leftover `next` or a due row not removed.
- Alternatives rejected: folding it into the registry lint (the lint runs in CI on every PR, this only runs at release time); generating the whole GitHub Release (the maintainer still writes prose).

## Test plan

- [x] bats: fixture repo with tags, a due row, a too-early row, a leftover `next`, a unit with a wrong number; each is reported; clean repo exits 0.

## Done criteria

- [x] `release-checklist.sh` exists and is covered by its bats file (`tests/release_checklist.bats`): `migrate/scripts/release-checklist.sh`, 25 tests pass.
- [x] `dev/guidelines.md` step 6 names the script instead of a manual read; `lint-docs.sh` passes on it (0 errors, file 7852 of 8192 bytes).
- [x] `upgrades.md` sections 7, 8 and 10 name it (`upgrades.md:71`, `:82`, `:97`).

## Related

- T20261215-206625: the design (merged in PR 533) and `upgrades.md`.

## Closed (2026-12-15)

- Shipped in PR #545 (claim PR #544): `migrate/scripts/release-checklist.sh <version> [--root <checkout>] [--last-tag <tag>]`, `tests/release_checklist.bats` (25 tests), and the pointers in `dev/guidelines.md` step 6, `upgrades.md` sections 7, 8 and 10 and `migrate/SKILL.md`.
- What it does: read-only; prints Due, Too early, Leftover `next`, Units added (number checked against the last tag and the version) and the release notes skeleton; exit 1 while any is open or the registry is malformed, 2 on a usage or git error.
- Review: three rounds raised and fixed a false clean on a bad `--last-tag`, a silent exit on a non-git root, untracked units, broken `since` and `remove in` cells, helper files in unit subfolders, a unit's `title` reading stdin and non-ASCII unit names; the last round was a clean bill.
- Quality regression (max_fn_lines,file_loc): a new file, so every touched-file metric starts above the empty baseline; `rc_check` is one long function (about 120 lines) by choice, to keep the read-only report in one pass. Shellcheck is clean.
- Unverified: the script has not run in a real release (no release is being cut here); the notes skeleton is for the maintainer to edit.
- Follow-ups: none filed. The weekly review line and the declinable install unit stay with their own sub-tasks of T20261215-206625.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests were written right after the script in the same session, not red-first
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 pre-pr, plus address-pr checks on PR #545
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, every finding was a real fix, none pushed back
