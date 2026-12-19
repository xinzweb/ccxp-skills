---
status: Done
estimation: 1
source: follow-up to T20261219-132548 (job 60 finding), owner decision d100000191
related: T20261219-132548
type: feature
description: bus-origin guard also denies Write/Edit/NotebookEdit into the bus folder; owner /bus reply accepts only ids addressed to this profile
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261219-208510: Bus guard covers the file-edit tools

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Follow-up to [T20261219-132548](../JOURNAL/2026-12-19-T20261219-132548-bus-owner-origin-notes.md) (owner decision d100000191: only notes the owner typed count as owner words; the model must never mark a note `origin=owner`).
- `hooks/bus-origin-guard.sh` is wired for the Bash matcher only, so the Write, Edit and NotebookEdit tools can still write or alter a note with `origin=owner` in the bus folder.
- `/bus reply <id>` on the owner path accepts any note id, not only one addressed to this profile (job 60 note).

## Design

- Guard: same script, also wired for `Write|Edit|MultiEdit|NotebookEdit`.
  - Deny when the target path (`file_path` or `notebook_path`) resolves inside the bus root (`CCXP_BUS_ROOT`, default `~/.ccxp/bus`), through `~`, `..` and symlinks; read-only tools are never matched.
  - One-line deny reason; fast, no network; fail closed only for paths inside the bus folder, otherwise allow.
- Reply: the owner `/bus reply <id>` resolves the id only among notes addressed to this profile (`.to` is this profile name); anything else sends nothing and tells the owner.
- Tests in `tests/bus_origin.bats`; docs in `_bus/README.md` and `bus/SKILL.md`.

## Done

- Write/Edit/NotebookEdit into inbox, archive, mailbox denied (symlink and `..` too); other paths allowed; Bash unchanged; hooks.json wiring counted.

## Closed (2026-12-19)

- Shipped in PR #734: `hooks/bus-origin-guard.sh` is also wired for `Write|Edit|MultiEdit|NotebookEdit` and denies a path that resolves (`~`, `..`, symlinks, case-folded) inside the bus folder; other paths and read-only tools are allowed. Evidence: `tests/bus_origin.bats` (18 ok), all CI checks green.
- Owner `/bus reply <id>` now accepts only a note addressed to this profile or session (`_bus/bus.sh`, `bus_cmd_owner_send`).
- Docs: `_bus/README.md` and `bus/SKILL.md` limits updated.
- Review caught a macOS case-insensitivity bypass; fixed in the same PR.
- Known limit, not fixed: a hard link made outside the folder with Bash (inside the stated "not a determined local attacker" limit).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - tests written alongside the change
- Verification (`ccxp-skills:verification-before-completion`): yes - fresh test and CI evidence per criterion
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no - did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes - 1 finding fixed
