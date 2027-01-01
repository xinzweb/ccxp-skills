# Upgrade, migration and deprecation

One process for everything a release changes that an owner must notice: a name that goes away, a data shape that changes, an artifact that has to be installed. Sections 1 to 9 are generic and reusable by another repo; section 10 is the ccxp-skills instance. Design and rationale: T20261215-206625.

## Terms

| Term | Meaning |
|---|---|
| Deprecation | Something kept working for now but scheduled for removal: a skill or verb name, a status value, a frontmatter key, a behaviour |
| Window | The releases between the first notice and the removal |
| Migration | A one-time step the owner runs after updating, to bring data or installed artifacts to the new shape |
| Registry | The one table that lists every live deprecation and the task that removes it |

## 1. Lifecycle of a deprecation

- **Announce** (release N, a minor): the replacement ships first; the old thing still works and says so; a registry row and a removal task exist before the PR merges.
- **Window**: at least one release is cut after N and before the removal release, so one full minor release carries both the old thing and its replacement. Count releases, not days: releases are cut on demand.
- **Remove**: only in a MAJOR (the SemVer rubric in `dev/guidelines.md` decides what is breaking: a removal that breaks what a caller relies on is a MAJOR), through the removal task named in the registry row; the release notes list it under "Removed".
- **Re-date**: a row may move only to the next MAJOR after the one it names, never skip one, and the same release ships notices that match.

## 2. The registry

- File: `dev/DEPRECATIONS.md`, one markdown table; the template is `repo-conventions/templates/DEPRECATIONS.md`.
- Columns, in this order:
  - `id`: a plain slug, unique, never reused.
  - `what`, `kind` (`name`, `status-value`, `key`, `behaviour`), `use instead`.
  - `since`: the first release where the notice, the replacement and its migration path are all present (the window start), verified with `git tag --contains <commit>`; `next` while the announcing PR is unreleased, filled in by the bump PR.
  - `remove in`: a MAJOR version, or `next MAJOR`.
  - `removal task`: a task id found in `dev/TODO/` or `dev/PARKING/`.
  - `gate`: an extra condition that must hold before removal (for example "migration run in every consumer repo"), empty if none; also says so where the window start is defined differently.
- A task file cannot carry the trigger: its frontmatter is a closed allowlist, and prose triggers ("next major", "one minor release") are not machine-checkable. The registry row is the trigger; the removal task names its row id in its body.
- A row is deleted in the PR that performs the removal, which also closes the removal task.
- A row is due when the release being cut is a MAJOR and the row says `next MAJOR`, or names a version at or below the one being cut; it is "too early" when no release lies between `since` and the cut (checked at release time, and by the CI lint only for a row already due at the plugin version, since after a release no later tag exists yet). Nothing forces a MAJOR: the owner decides when to cut one, and the weekly review lists what waits for it.

## 3. Notices

| Kind | Notice |
|---|---|
| `name` (skill, verb) | The alias prints one line: the replacement and "removed in the next major release". A skill alias uses the shared helper; a verb alias inside a router is printed by the router, in the same words |
| `status-value`, `key` | The reader warns with the same sentence; the task lint reports a warning until the removal release |
| `behaviour` | The release notes list it under "Deprecated"; no runtime notice |

- The exact removal version lives only in the registry row, so no helper reads the registry at run time (it works from an installed plugin and from another repo alike).
- Old names are written bare (no leading slash) in the registry, so the alias lint, which matches slash-names, does not flag it.
- A deprecated name stays out of new use: the alias lint fails any new use outside its exemption list; the alias-specific exemptions go when the row is removed, the permanent ones stay.

## 4. Migrations

- **When one is required**: a release changes on-disk data, a settings shape, or leaves an installed artifact behind that the old version produced.
- **Naming**: `migrate/migrations/<release>-<slug>.sh`, named for the release that first ships it; the release gate checks the number is above the last tag and at most the version being cut, and the bump PR renames a unit if the release number moved.
- **Contract** (`migrate/SKILL.md`): `detect` reads the data itself, never the version; `dry-run`, `questions`/`answer`, `apply` (idempotent, backup first), `verify`, `rollback` (sets aside, never deletes).
- **Lifetime**: a unit stays as long as the compat reader it serves; both go in the same MAJOR.
- **Nudge**: SessionStart prints one read-only line when anything is due; nothing applies without the owner's confirmation.

## 5. Install and other upgrade steps

- A step that is not a data change (a compiled helper to install, a link to create) is a migration unit too: `detect` = the artifact is missing or stale, `apply` = the documented installer, `rollback` = set aside what it linked.
- A missing install can be a supported state, so the unit is declinable: its question asks "install or skip", `answer skip` makes `detect` report not due, and `apply` on a machine that cannot build leaves the question open for a later skip.
- One mechanism means one nudge, one status list, one place in the release notes, and one confirmation by the owner before a machine-state change.

## 6. Owner checklist after an update

- Update the plugin (`/plugin`).
- Reload or restart the session.
- Run `/migrate` until `/migrate status` shows every unit `ok`, data and install steps alike.
- Read the release notes: Deprecated, Removed, Migrations due, Owner steps after updating.
- Before the update, the version cell tells the owner a newer release exists; after it, the SessionStart nudge says what is due.

## 7. Release gate

- Run before the bump PR and again before tagging (a repo can script it; the ccxp-skills instance is `release-checklist.sh <version>`, section 10, which prints the findings and the notes skeleton and exits 1 while any is open):
  - every row due at the version being cut is removed in this release or re-dated with the reason written in the row;
  - no row still says `since: next` at the version being cut, and every deprecation the batch adds has a row (the one check read by hand);
  - every unit added since the last tag is in the notes and its number fits (section 4).
- The notes are the GitHub Release for the tag, with four blocks: Deprecated, Removed, Migrations due, Owner steps after updating (install units among them).

## 8. Enforcement

| Check | Where | Catches |
|---|---|---|
| Registry lint | CI | row without a removal task in `dev/TODO/` or `dev/PARKING/`; alias skill missing from the registry (and a row naming a skill that no longer exists); `since` neither `next` nor at or below the plugin version; malformed `remove in`; a row already due by the plugin version that is too early |
| Release checklist (`release-checklist.sh`) | release step | rows due at the version being cut; `next` left in `since`; units added since the last tag with a wrong number |
| Weekly review | `/retro`, `/ipm` | a row whose release is already cut but the name still exists; rows waiting for the next MAJOR |
| Alias lint | CI | new uses of a deprecated name |

## 9. Adopting this in another repo

- Copy `repo-conventions/templates/DEPRECATIONS.md` to `dev/DEPRECATIONS.md`.
- Link this doc from the repo's `dev/guidelines.md` and add the two release steps from section 7.
- Skip sections 4 and 5 if the repo has no data migrations; keep sections 1 to 3 and 7.

## 10. The ccxp-skills instance

- Registry: `dev/DEPRECATIONS.md`; registry lint: `repo-conventions/scripts/lint_deprecations.py` (CI job `deprecations-registry`, tests `test_lint_deprecations.py`); alias lint: `repo-conventions/scripts/lint_task_aliases.py` with data file `task_aliases_exempt.json`.
- Migrations and install steps: the `/migrate` skill, units in `migrate/migrations/`, nudge `migrate.sh nudge` (registered in `hooks/hooks.json`).
- Release steps: `dev/guidelines.md`, "On-Demand Publish Process"; the notes are a GitHub Release for tag `ccxp-skills--v<version>`.
- Release checklist: `migrate/scripts/release-checklist.sh <version>` (tests `tests/release_checklist.bats`), read-only (it runs each added unit's `title` command, as `/migrate` does). It reads `dev/DEPRECATIONS.md`, `git tag` and `git diff <last tag> -- migrate/migrations` and prints Due, Too early, Leftover `next`, Units added (each number checked) and the notes skeleton; exit 1 while any of those, or a malformed registry, is open. A unit whose name holds `install` is also listed under the owner steps. `--report [--root <dir>]` is its weekly mode: no version, exit 0, it prints `Overdue` (a `remove in` release already cut, the row still there) and `Waiting for a MAJOR` against the latest tag, for `/retro` Phase 4h and `/ipm` step 2; it only reports.
- Awareness: the HUD version cell (`hud/README.md`, "Version cell") shows a newer release and `N unreleased`.
- Not the same thing: `/migrate` runs data and install steps after an update; `/task send` moves a task file to another repo.
- The weekly review line is `release-checklist.sh --report`, called by `/retro` Phase 4h and `/ipm` step 2. The declinable install unit is `7.17.0-ccxp-gh-install` (version stamp `_gh/go/VERSION`).
- Open owner decisions (T20261215-206625): window length, removal timing. Until answered, the rules above are the recommendation.
- Pinned task lint (T20261216-857937): the claim step writes tooling keys (`claimed_role`, `claimed_session`, `claimed_takeover_from`) into the task frontmatter. A consumer that pins an older `lint_tasks.py` (a vendored copy, or `actions/lint-tasks@<tag>`) rejects a key it does not know, which turns the claim PR red.
  - Since the probe (`_session/lint_probe.sh`): the claim reads that repo's lint and skips a key it rejects, with one stderr line naming the lint. A repo with no lint, or a current one, behaves as before.
  - Owner step: bump the pinned lint to the release that lists the key (`repo-conventions/scripts/lint_tasks.py`, `ALLOWED`) to get the key back; nothing breaks while it stays pinned. No deprecation row: nothing is removed.
