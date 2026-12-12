---
status: Done
estimation: 3
source: this conversation, 2026-12-12 (owner request, jobs after T20261212-144625)
related: T20261212-144625
type: feature
description: /migrate skill runs one-time data migrations after a manual plugin update; SessionStart nudges when legacy data is found
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-373549: Build the /migrate skill (one-time data migrations after a plugin update)

## TLDR

- **Type**: feature
- **Problem**: a plugin update that needs a one-time data step (first case: per-session isolation) has no home; the owner runs a script by hand and edits `migration-review.md` by hand.
- **Solution**: a `/migrate` skill plus `migrate/migrations/<version>-<slug>.sh` units with a fixed contract (detect, dry-run, apply, verify, rollback); a read-only SessionStart nudge; first unit wraps `session.sh migrate-isolation`.
- **Status**: Design approved in-conversation 2026-12-12 (owner: "L74 go"; shape agreed, see Problem). One implementation PR, no sub-tasks (about 5 small files, one test file).

## Problem

- **Type**: feature
- Owner request: "I expect a skill to do the migration, and this should be part of the upgrade process for the ccxp from release x to release y, thoughts?"
- Owner's proposed shape: "I am thinking something like a plugin update (manually done by the user), then a skill like /migrate or something like that to do the migration steps after the update? thoughts? Also, the plugin can recommend /migrate if it detects legacy data?" Go-ahead: "L74 go".
- Today the session-isolation move exists only as `session.sh migrate-isolation` (T20261212-144625) and the owner hand-edits `migration-review.md` for rows that cannot be placed; no skill ties one-time data steps to an upgrade.
- Agreed shape (owner approved in conversation; recorded here, d85):
  - The user updates the plugin by hand (`/plugin`), then runs `/migrate`.
  - Each migration is `migrate/migrations/<version>-<slug>.sh` and provides a read-only `detect` probe (due = legacy data present, not a version or applied record, so skipped releases, manual edits and rollbacks work), a dry run, idempotent apply with backup first, verify, rollback. A run log (no secrets) records what ran.
  - Nudge: SessionStart runs the detect probes (read-only, fast, silent on failure) and prints one line such as `legacy data found (session isolation): run /migrate`. It never applies anything.
  - `/migrate` (no args) lists due migrations with their dry-run summary, asks only the judgment items, applies, verifies. `/migrate --rollback <id>`, `/migrate status`.
  - First migration: session isolation, wrapping `session.sh migrate-isolation`; unplaceable rows are asked interactively (`slot: <label>` or `skip`); `migration-review.md` may stay as the backing store.
  - Release side: the release procedure in `dev/guidelines.md` says a change that needs a one-time data step must ship a migration; release notes list due migrations.
  - `/migrate` and `/migrate-task` get clearly distinct descriptions; `/migrate-task` is not renamed (a /task consolidation is designed elsewhere).
- Leftover from the PR #327 review: `agent-pairing/hud-ledger.md:7` still names `ccxp-ledger.md`.
- Constraints: d98, d82 (no hardcoded profile path; use `$CLAUDE_CONFIG_DIR`), d101 (`depends_on` only). Tests use temp dirs and never read or write a real profile.

## Context

- Existing to build on:
  - `_session/migrate-isolation.sh` (`--dry-run|--apply|--rollback`, backup, `migration-review.md` with `- [key] ... | slot: <ans>` lines, `mig_answers` at `_session/migrate-isolation.sh:203`, answer check `mig_answer_ok` at `:216`).
  - Isolation flag `<sessions>/.isolation` (`_session/session.sh:104`); the legacy ledger is `<profile>/ccxp-ledger.json` (`CCXP_LEDGER_FILE` wins).
  - SessionStart hook pattern with a JSON `systemMessage`: `hooks/persona-check.sh` (silent on any failure) registered in `hooks/hooks.json`.
- A native `/plugin` update fires no hook and never touches the profile dir (`hooks/persona-check.sh` header), so the data step must be a separate, owner-run action: that is `/migrate`.
- `/migrate-task` (move a task file between repos) is unrelated; its description gets "task file between repos" up front and `/migrate`'s says "data after a plugin update".

## Solution

- **Layout**
  - `migrate/SKILL.md`: the conversation (list due, show dry run, ask judgment items, apply, verify).
  - `migrate/scripts/migrate.sh`: dispatcher: `detect`, `nudge`, `list`, `dry-run|questions|answer|apply|verify|rollback <id>`, `status`.
  - `migrate/migrations/<version>-<slug>.sh`: one executable per migration, run as `bash <file> <cmd>`; `<id>` is the file name without `.sh`.
  - `hooks/migrate-nudge.sh` plus one `SessionStart` entry in `hooks/hooks.json`.
- **Migration contract** (`bash <file> <cmd>`; every cmd reads only `$CLAUDE_CONFIG_DIR`/`CCXP_*` paths, never a literal profile path, d82)
  - `title`: one line, e.g. `session isolation`.
  - `detect`: read-only and fast; exit 0 = due (legacy data present), 1 = not due, anything else = unknown (treated as not due). Due is derived from the data, never from a version or an applied record, so skipped releases, manual edits and rollbacks work.
  - `dry-run`: prints what apply would do, writes nothing the migration does not own.
  - `questions`: prints `key<TAB>prompt` for each unanswered judgment item (empty = none); `answer <key> <value>` records one. Apply refuses (exit 3) while a question is open.
  - `apply`: idempotent, backup first. `verify`: exit 0 when the data is in the new shape. `rollback`: restores from the backup, deletes nothing.
- **Run log**: `<profile>/ccxp-migrate.log`, mode 600, one line per action `<utc>\t<id>\t<cmd>\t<exit>`; no data from rows, no secrets.
- **Nudge** (`migrate.sh nudge`, called by the hook): runs every `detect` under a 3 s budget; prints one JSON `systemMessage` such as `legacy data found (session isolation): run /migrate`; silent (exit 0) on no migration due, missing jq, or any failure. It never applies anything.
- **`/migrate`**
  - No args: `migrate.sh list` (due ids with title), `dry-run` each, ask only the `questions` (owner answers `slot: <label>` or `skip`; the skill calls `answer`), then `apply` and `verify`, then report. `--rollback <id>` and `status` (due now, plus the last log line per id).
- **First migration** `7.8.0-session-isolation.sh`: `detect` = legacy ledger exists with at least one row and no `.isolation` flag; `dry-run`/`apply`/`rollback` call `session.sh migrate-isolation`; `questions` parse the unplaced lines of `migration-review.md`; `answer` rewrites that line's `slot:` value (validated with the same rule as `mig_answer_ok`), so the owner never edits the file; the file stays the backing store. `verify` = the flag exists and the legacy ledger is gone.
- **Release side**: `dev/guidelines.md` Release & Versioning gains: a change that needs a one-time data step must ship a migration in `migrate/migrations/`; the release notes list the migrations a release makes due. README skill table gets `migrate`.
- **Leftover**: `agent-pairing/hud-ledger.md:7` and `hud/scripts/ledger.sh:53` say `ccxp-ledger.md`; the tail line is the absolute path from `ledger.sh reply` (the HUD file for the session), so the text is reworded to name the command, not a file.
- **Alternatives rejected**
  - Version-stamp "applied" record: breaks on skipped releases, manual edits and rollbacks (owner asked for detect-on-data).
  - Auto-apply at SessionStart: the owner wants an explicit, backed-up step; a hook must stay read-only and fast.
  - One big `migrate.sh` with inline migrations: a new release would edit shared code; separate files keep a release's migration self-contained and testable.
  - Renaming `/migrate-task`: out of scope (a `/task` consolidation is designed elsewhere).

## Test plan

- [x] `tests/migrate.bats` (scratch dirs only, `CLAUDE_CONFIG_DIR`/`CCXP_*` under `$BATS_TEST_TMPDIR`): dispatcher `detect`/`list`/`status`, nudge text and silence, run log mode and content, `apply` refusal while a question is open, `answer` validation, a fake migration unit for the contract, the isolation unit end to end (detect, dry-run, answer, apply, verify, detect again not due, rollback).
- [x] Hook shape test: `hooks.json` registers `migrate-nudge.sh` on SessionStart and it is silent with no legacy data.
- [x] CI: Markdown Lint, skill-quality, context-budget, identifier-scan.
- [ ] Post-merge, owner: after the next release run `/migrate` once on the real profile (not done by this task).

## Done criteria

- [x] `/migrate` skill exists with the argument forms above and a description distinct from `/migrate-task` (`migrate/SKILL.md`, `migrate-task/SKILL.md`; `tests/migrate.bats` frontmatter test).
- [x] Contract implemented and a unit runs through it (`tests/migrate.bats` contract test).
- [x] SessionStart nudge prints the one line when due and is silent otherwise, never applies (`tests/migrate.bats` nudge tests).
- [x] Isolation migration works end to end including interactive answers (`tests/migrate.bats` isolation test).
- [x] Release procedure and README updated (`dev/guidelines.md`, `README.md`).
- [x] `agent-pairing/hud-ledger.md:7` no longer names `ccxp-ledger.md` (grep in `tests/migrate.bats`).

## Repo file references

| File | Change |
|---|---|
| `migrate/SKILL.md`, `migrate/scripts/migrate.sh`, `migrate/migrations/7.8.0-session-isolation.sh` | new |
| `hooks/migrate-nudge.sh`, `hooks/hooks.json` | new hook and registration |
| `tests/migrate.bats` | new |
| `migrate-task/SKILL.md`, `README.md`, `dev/guidelines.md` | descriptions and release rule |
| `agent-pairing/hud-ledger.md`, `hud/scripts/ledger.sh` | `ccxp-ledger.md` wording |

## Closed (2026-12-12)

- Shipped in the `/migrate` PR (see PR link in the git history for this file): `migrate/SKILL.md`, `migrate/scripts/migrate.sh`, `migrate/migrations/7.8.0-session-isolation.sh`, SessionStart nudge in `hooks/hooks.json`, `tests/migrate.bats` (9 cases), README and `dev/guidelines.md` release step, `/migrate-task` description disambiguated, `hud-ledger.md:7` wording fixed (also `hud/scripts/ledger.sh` comment).
- Deviation from the design: the nudge calls `migrate/scripts/migrate.sh nudge` directly from `hooks/hooks.json` (no separate `hooks/migrate-nudge.sh`).
- Not verified here (external): the owner runs `/migrate` once on the real profile after the release that ships 7.8.0; the unit id `7.8.0-session-isolation` assumes the next minor ships isolation.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the probe compares totals over touched files and this PR adds a new skill, a 2-file migration pair and a 140-line test file (plus a one-line comment edit in `hud/scripts/ledger.sh`); the two SC2018/SC2019 infos copy the repo's existing lowercase idiom; no function was made longer than the existing migrate-isolation helpers.
- Quality regression (design_score): design scored 84, a little below the trailing mean; above the 70 gate.
- Follow-ups filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written alongside the scripts in one pass; the red/green steps were the failing bats cases fixed in the same session
- Verification (`ccxp-skills:verification-before-completion`): yes — pre-pr checks (bats, skill_score, lint, identifiers) run locally; /address-pr gate
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR
