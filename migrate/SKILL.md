---
name: migrate
description: "Use when the user explicitly asks to run the one-time data migrations a ccxp-skills plugin update needs (after updating the plugin), or SessionStart said upgrade steps are due: run /migrate. Not for moving a task file between repos (that is /task migrate)"
argument-hint: "[status | --rollback <id>]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Run the one-time data steps a plugin release needs, after the owner updated the plugin by hand (`/plugin`). Each step is a migration unit in `<skills-root>/migrate/migrations/<version>-<slug>.sh`. Not `/task migrate`, which moves a task file between repos.

## Argument

- *(none)*: do the Workflow below.
- `status`: `bash <skills-root>/migrate/scripts/migrate.sh status` and show it (every migration, due or ok, last run, then the four-line owner checklist for after a plugin update).
- `--rollback <id>`: ask the owner to confirm, then `bash <skills-root>/migrate/scripts/migrate.sh rollback <id>` followed by `verify <id>` (expected to fail now) and report. Rolling back never deletes; the unit keeps what it set aside.

## Workflow

### 1. List what is due

`bash <skills-root>/migrate/scripts/migrate.sh detect` prints `<id><TAB><title>` per due migration (empty = nothing to do: say so and stop). Due means the unit's data or install step is pending, read from the data itself, so a skipped release, a manual edit or a rollback all work.

### 2. Dry run each

For each id: `bash <skills-root>/migrate/scripts/migrate.sh dry-run <id>` and show the summary. A dry run writes nothing but the unit's own review file.

### 3. Ask only the judgment items

`bash <skills-root>/migrate/scripts/migrate.sh questions <id>` prints `<key><TAB><prompt>` per open item (empty = none). Ask the owner each one, with your recommendation; for session isolation the answer is a slot label (a repo name) or `skip`. Record it with `migrate.sh answer <id> <key> <value>`. Never edit the unit's review file by hand and never guess an answer.

An answer is kept verbatim across later `dry-run`/`questions` and wins at `apply`.

### 4. Apply, verify

- Confirm once with the owner, then `migrate.sh apply <id>` (idempotent; the unit backs up first). Exit 3 means an item is still unanswered: go back to step 3.
- `migrate.sh verify <id>` must exit 0. On failure stop and report; offer `--rollback <id>`.
- Report per id: applied or not, verify result, where the backup and the run log are (`<profile>/ccxp-migrate.log`).

## Units shipped

- `7.8.0-session-isolation`: the profile ledger becomes one ledger per session.
- `7.13.0-autopilot-data-by-slug`: the autopilot's `dev/.autopilot-*` files in each registered clone are copied once to `<profile>/ccxp-autopilot/<owner>--<repo>/` (newest state and config win, histories merge, a state that is `on` or `paused` is copied as `off` and reported, old files untouched, never a backup needed; `rollback` sets the migrated files aside, including whatever the new autopilot appended since).
- `7.17.0-ccxp-gh-install`: offers to build and install the `ccxp-gh` binary (`_gh/go/install.sh`; needs Go). Due when the binary is missing, does not run, or reports a version other than `_gh/go/VERSION`. Declinable: the one question is `install` (answer `install` or `skip`); `skip` is recorded in `<profile>/ccxp-gh-install.answer`, `detect` goes quiet and `gh.sh`/`git.sh` keep running plain `gh`/`git`. `apply` first copies an existing binary to `<bin>.before-install`; with no Go toolchain it fails and asks again; `rollback` renames the binary to `<bin>.rolled-back-<utc>` (the backup stays for the owner to move back), drops a recorded `install` answer and keeps a recorded skip. The version number is the release the unit ships in: the bump PR renames it if the release number moves.
- `9.0.0-hud-fillcolor-retire`: removes the retired HUD config keys `fillColor` and `fill` from `<profile>/ccxp-hud.json` and from each registered repo's `.claude/ccxp-hud.json` (the HUD already ignores both, so this only tidies old files). Due while any of those files still has a key; no questions. `apply` copies each file first to `<file>.before-fillcolor-retire-<utc>` (listed in `<profile>/ccxp-hud-fillcolor-retire.tsv`), removes only those keys and keeps the rest (jq two-space layout); `rollback` restores the backups and sets the current files aside as `<file>.rolled-back-<utc>`, deleting nothing. The version number is the release the unit ships in: the bump PR renames it if the release number moves.

## Migration unit contract

A unit is an executable `<version>-<slug>.sh` run as `bash <unit> <cmd>`; `<id>` is the file name without `.sh`. Paths come from `$CLAUDE_CONFIG_DIR` / `CCXP_*`, never a literal profile path.

| cmd | Contract |
|---|---|
| `title` | one line |
| `detect` | read-only, fast; exit 0 = due, 1 = not due, other = unknown (not due) |
| `dry-run` | prints what `apply` would do |
| `questions` / `answer <key> <value>` | open judgment items as `key<TAB>prompt`; record one |
| `apply` | idempotent, backup first; exit 3 while a question is open |
| `verify` | exit 0 when the data is in the new shape |
| `rollback` | restore from the backup; delete nothing |

## Important Notes

- The SessionStart nudge (`migrate.sh nudge`, registered in `hooks/hooks.json`) is read-only and prints one line such as `1 upgrade step due (session isolation): run /migrate` (`N upgrade steps due (...)` for several; data and install steps alike). Nothing ever applies without this skill and an owner confirmation.
- The run log holds the unit id, command and exit code only: no row data, no secrets.
- A release that needs a one-time data step must ship a unit here and list it in the release notes (`dev/guidelines.md` Release & Versioning).
- The release gate's checklist is `bash <skills-root>/migrate/scripts/release-checklist.sh <version> --root <the ccxp-skills checkout the release is cut from>` (the installed plugin is no git checkout; read-only; prints due deprecation rows, units added since the last tag and the release-notes skeleton; rules in `upgrades.md` section 7). `release-checklist.sh --report` (cwd repo, no version) lists overdue and waiting rows for `/retro` and `/ipm`.
- Tests: `tests/migrate.bats`, `tests/release_checklist.bats`.
