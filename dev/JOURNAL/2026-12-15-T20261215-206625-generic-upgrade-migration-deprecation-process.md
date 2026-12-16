---
status: Done
estimation: 1
source: owner request 2026-12-15 ("a generic upgrade, migration, deprecation process for ccxp-skills repo; in the future, we can generalize it for other repos")
related: T20261212-146673, T20261212-346021, T20261211-125733, T20261212-373549, T20261212-134335, T20261212-197892
type: feature
description: design and document one upgrade, migration and deprecation process for ccxp-skills, with the lint and tooling hooks it needs, reusable by other repos
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261215-206625: A generic upgrade, migration and deprecation process for ccxp-skills

## TLDR

- **Type**: feature (design + docs; tooling is filed as sub-tasks)
- **Problem**: deprecation windows, data migrations and install steps follow three ad hoc paths, so nothing says how long an old name lives, who removes it, or how an owner learns what to run after `/plugin`.
- **Solution**: one lifecycle (announce, window, remove) tracked in one registry file `dev/DEPRECATIONS.md`, one mechanism for every post-update step (`/migrate` units, install steps included), a release gate that reads both, and a generic doc `upgrades.md` that other repos can adopt.
- **Owner decisions needed** (recommendations below, nothing implemented): rename of `/task migrate`, window length, removal timing. The seeded registry rows for `Blocked by` and `needs:` carry `8.0.0` as the proposal for Q3.

## Problem

- **Type**: feature (design + docs; the deliverable is a written process, plus the small lint and tooling hooks the design finds necessary, filed as sub-tasks by the designer at `/iterate`)
- No general deprecation or upgrade policy exists; the pieces are scattered, so each change re-invents the rules.
  - `dev/guidelines.md` has no deprecation section. Its SemVer rubric counts renaming or removing a skill as MAJOR, and release step 5 requires a `migrate/migrations/<version>-<slug>.sh` unit for a data step. Nothing says how long a deprecated name lives or who checks it is removed.
  - The only written deprecation records are the README section "Renamed in 7.8" and the parked removal task T20261212-146673 (eight task skill aliases, removed in 8.0.0).
  - The alias mechanism was built ad hoc by T20261212-134335: the old name stays as a small alias skill, each use prints one line from `_task/deprecated.sh` ("/migrate-task is deprecated, use /task migrate instead; it will be removed in the next major release.") and forwards unchanged.
  - A second window exists for `Blocked by` -> `depends_on` (epic E3): one minor release, then removal (T20261211-125733). Same idea, different mechanism, different tracking.
- Data migrations (`/migrate`) are the second half of an upgrade and are covered only by `migrate/SKILL.md` and release step 5.
  - Units shipped: `7.8.0-session-isolation`, `7.13.0-autopilot-data-by-slug`; contract: detect, dry-run, questions/answer, apply, verify, rollback.
  - The owner runs it by hand after `/plugin` update; SessionStart only nudges (read-only).
- Some upgrades need a step that is not a data migration, and no notice carries it: release 7.15.0 made `_gh/gh.sh` and `_gh/git.sh` forwarders to a compiled `ccxp-gh` that is not installed until `bash _gh/go/install.sh` runs.
- Two names are easy to confuse: `/migrate` (data migrations after a plugin update) and `/task migrate` (move a task file to another repo; old alias `/migrate-task`). The design decides whether a rename is worthwhile.
- The HUD's "N commits not released" is measured from the installed version's tag (`hud/README.md`, "Version cell"); it is an upgrade-awareness cue the process should use.

## Scope

- **Deprecation lifecycle**: announce, notice text and where it prints, window length in minor releases, removal in a MAJOR, tracking by a parked removal task with a trigger, README rename table, release-note wording.
- **Migration lifecycle**: when a unit is required, naming, contract, the SessionStart nudge, how release notes and the HUD tell the owner what to run, rollback expectations.
- **Owner upgrade checklist after `/plugin`**: `/migrate`, reload, install steps such as `ccxp-gh`, what changed; whether a release can carry a machine-readable "upgrade action" notice.
- **Enforcement**: what lint (repo-conventions), tests, the release process step list, and `/retro` or `/ipm` (overdue removals) each check; one lint or script check for deprecated names past their window.
- **Repo-agnostic shape**: write it as a reusable section in the repo-conventions layer, with the ccxp-skills specifics as the first instance, so another repo can adopt it later.
- Alternatives rejected for each design choice: see Solution D1 to D9 and the policy questions.
- Out of scope here: implementing the tooling (filed as sub-tasks; the first, A, is driven in the same run), cutting any release, performing the 8.0.0 removals (T20261212-146673 stays parked), and the `Blocked by` removal (T20261211-125733).

## Context

Verified against the tree at `ca8b5490` (labelled; anything not marked verified is assumed).

| Window today | Mechanism | Shipped (tag containing the notice) | Removal task |
|---|---|---|---|
| 8 task skill aliases | alias `SKILL.md` + one-line notice from `_task/deprecated.sh:18`; lint `repo-conventions/scripts/lint_task_aliases.py` with data file `task_aliases_exempt.json` | v7.9.0 (verified: `git tag --contains b4ffe64f`) | T20261212-146673, in `dev/PARKING/`, prose says "8.0.0" |
| `Blocked by` status, compat reader | reader warning plus HUD chain (E3 (e)) | v7.5.0 (E3 counts the window from (e): tag containing `e9bc4f78`; `depends_on` itself is older, v6.7.0, and the migration task T20261124-177980 is still open) | T20261211-125733, `dev/TODO/`, prose says "one minor release" |
| legacy `needs:` key | lint warning, `todo-external` reader, `todo-deps.sh migrate` conversion | v7.6.0 (verified: `git tag --contains a2c708f2`; the HUD part followed in 7.7.0) | T20261211-503774, `dev/TODO/`, gated by `ext:` entry |

- Three windows, three trigger vocabularies ("next major", "one minor release", an `ext:` condition), and none is machine-checkable.
- README says "Renamed in 7.8" (`README.md:152`) but the alias notice first shipped in 7.9.0: the one place a version is written is wrong.
- Release process: `dev/guidelines.md:89-94` has six steps; step 5 lists migrations, nothing lists deprecations due. Release notes already exist as GitHub Releases per tag with an informal "Owner steps after updating" and "Migrations: none due" block (verified: `gh release view ccxp-skills--v7.12.0`), but tags 7.13.0 to 7.16.0 have no Release object (`gh release list` stops at 7.12.0): the notes carrier is a convention, not a step.
- Install step with no carrier: release 7.15.0 turned `_gh/gh.sh` into a forwarder; `README.md:376-383` documents `bash _gh/go/install.sh`, but no nudge or unit tells the owner.
- Data migration is the sound half: `migrate/SKILL.md` contract (detect, dry-run, questions, apply, verify, rollback), SessionStart `mg_nudge` at `migrate/scripts/migrate.sh:44`, detection from the data (so a skipped release still works).
- Awareness cue: the HUD Version cell shows "(X available)" and `N unreleased` (`hud/README.md:254-261`); it sees releases, not what to run after them.

## Solution

One process, three kinds of change, one registry. Decisions D1 to D9, each with the alternative rejected. D1, D2, D4 and D7 assume the recommendation of Q3 (removals only in a MAJOR); the opposite answer changes those four.

**D1. One lifecycle: announce, window, remove.**

- Announce (release N): the replacement ships first; the old thing keeps working and says so; a registry row and a removal task exist before the PR merges.
- Window: at least one full minor release (N+1) carries both old and new.
- Remove: only in a MAJOR, through the removal task named in the registry row; the release notes say "Removed".
- Rejected: calendar-time windows (releases are cut on demand, `dev/guidelines.md:83`, so days measure nothing).

**D2. One registry: `dev/DEPRECATIONS.md`, a markdown table.**

- Columns: `id`, `what`, `kind` (name, status-value, key, behaviour), `use instead`, `since` (first release carrying the notice), `remove in` (a MAJOR version, or `next MAJOR`), `removal task`, `gate` (extra condition, may be empty).
- It is the machine-readable trigger: a task file cannot carry one (`lint_tasks.py` allowlist has no such key; adding one couples every consumer repo to a schema change), and the three prose triggers above prove prose does not get checked.
- Seeded in this task with the three windows (ids `task-aliases`, `blocked-by`, `needs-key`: plain slugs, never reused, so they cannot be confused with this design's D1 to D9); the removal tasks gain one line pointing at their row.
- `since` may be `next` in the announcing PR (the bump is a later PR, `dev/guidelines.md:92`); the bump PR replaces `next` with the version. Otherwise it is a version at or below `plugin.json`.
- `remove in` is a version, or `next MAJOR`: a row is due when the batch being cut is a MAJOR (rows naming a version are due at or below it). Nothing forces a MAJOR; `/ipm` lists due-at-next-MAJOR rows so the owner sees what waits.
- End of life: the removal PR deletes the row and closes its removal task in the same PR; the lint therefore only ever sees rows whose task is still open.
- Rejected: a frontmatter `remove_in:` key (schema fork); a JSON file (the owner reads this table in review; the table parses fine with `awk`).
- Relation to `task_aliases_exempt.json`: none left to reconcile (verified: no `remove_by` entries remain, `grep -c remove_by` is 0); its entries only carry a `why`. At removal only the alias-specific entries go (the alias `SKILL.md` and script globs, `_task/deprecated.sh`, `tests/task_router.bats`, as T20261212-146673 scopes it); the permanent entries (`dev/JOURNAL/**`, the persona file, the rename-note line markers) stay, so the lint stays.
- Registry and alias lint: the registry names old skills bare (`new-task`, never with a slash), so `lint_task_aliases.py --all .` passes with no new exemption; the implementation PR runs it to prove that.
- `since` means the first release where the notice, the replacement and its migration path are all present (the window start), verified with `git tag --contains <commit>`; where the epic or task defines the start differently, the row says so in `gate`.
- The lint also checks D1's minimum window: a row is due only when at least one release was cut after `since` and before the release being cut (a notice in 7.17.0 and a cut of 8.0.0 with no 7.18.0 between is "too early", reported by the lint when `remove in` names a version and by the release checklist for `next MAJOR`).
- Search for the removal task covers `dev/TODO/` and `dev/PARKING/` (the alias removal is parked).

**D3. Notice rules by kind.**

- Skill or verb name: the alias prints one line from a shared helper (today `_task/deprecated.sh`); new ones reuse it, not a copy.
- Status value or key: the reader warns (as the `Blocked by` reader does) and the lint reports it as a warning until the removal release.
- Behaviour change with no name: the release notes carry it under "Deprecated"; no runtime notice.
- A runtime notice names the replacement and says "removed in the next major release" (the alias helper does today; the `Blocked by` warning at `lint_tasks.py:437-443` and `warn_needs` at `lint_tasks.py:426-433` do not, and sub-task A adds that sentence to both; at removal, T20261211-503774 keeps the `needs:` lint warning, so the same release rewords it to "removed" and drops the future tense); the exact version lives only in the registry row, so no helper reads the registry at run time (works from an installed plugin and from a consumer repo alike).
- Re-dating keeps that sentence true: a row may move only to the next MAJOR after the one it names, never skip one, and the same release that re-dates ships notices that match.
- The lint finds alias skills by their description (`Use when the user types /<name>: deprecated alias ...`, the shape of `migrate-task/SKILL.md`) and requires a `name` row whose `what` names `<name>` in backticks or as a bare listed word; the reverse check reads only the backticked tokens of a `name` row's `what` and flags one that matches a skill directory which no longer exists (ordinary words such as `top` are therefore written in backticks only when they are the skill name).

**D4. Migration rules (the existing contract, plus four rules).**

- Required when a release changes on-disk data, settings shape, or an installed artifact the old version left behind.
- Named `<release>-<slug>.sh` for the release that first ships it; the release gate checks the number is above the last tag and at most the version being cut, and the bump PR renames a unit if the release number moved. Detection reads the data, never the version (existing contract, kept).
- Never removed inside the window of the row it serves; the unit and its compat reader leave in the same MAJOR.
- Rollback never deletes (existing contract); every unit's `rollback` is exercised by that unit's own bats file.

**D5. Install steps are migration units, not a second mechanism.**

- A unit whose `detect` is "the artifact is missing or stale", whose `apply` runs the documented installer, whose `rollback` sets aside (renames) what it linked, never deletes, as the contract in `migrate/SKILL.md` says. Retrofit for the 7.15.0 gap: `7.17.0-ccxp-gh-install` (first release that can ship it; renamed at bump if the number moves).
- A missing install is a supported state (`README.md:378-383`: the forwarders run plain `gh`/`git`), so the unit must be declinable: its `questions` asks "install or skip", `answer skip` makes `detect` report not due, and `apply` on a machine without the toolchain fails with a clear message and leaves the question open for a later skip. "Stale" needs a version stamp the binary reports; sub-task C defines it.
- The nudge wording changes from "legacy data found" to "N upgrade steps due" so it fits an install step (sub-task E).
- One nudge, one `/migrate status`, one list in the release notes, one confirmation point (the owner confirms before `apply`, so a machine-state change is always the owner's act).
- Rejected: a separate `upgrade-actions` file with its own nudge (two mechanisms to learn); a README note (it is why 7.15.0 had no carrier).

**D6. Owner upgrade checklist after `/plugin` (printed by `/migrate status` and in every release's notes).**

- 1. Update with `/plugin`. 2. Reload or restart the session. 3. `/migrate` until `migrate.sh status` shows every unit `ok` (data and install steps). 4. Read the notes: Deprecated, Removed, Migrations due, Upgrade actions.
- The HUD needs no new cell: the Version cell already says an update exists and the SessionStart nudge already says a unit is due; adding a third cue would repeat both.

**D7. Release process: two new gate steps in `dev/guidelines.md` (after step 2).**

- Deprecations: every row whose `remove in` is at or below the batch's version is done in this release or re-dated with the reason written in the row; every deprecation the batch adds has a row.
- Notes block: the GitHub Release for the tag (the existing convention, now a step: 7.13.0 to 7.16.0 have none) carries Deprecated, Removed, Migrations due (units added since the last tag) and Owner steps after updating (install units among them). Until `release-checklist.sh` exists (sub-task B) this is read by hand from the registry and `git diff <tag> -- migrate/migrations`.
- Size: `dev/guidelines.md` is 7453 bytes against the 8192 cap, so the link and the two steps get a budget of about 600 bytes; detail lives in `upgrades.md`.
- `since: next` must not survive a release: `release-checklist.sh` (sub-task B) rejects a `next` row at the version being cut, and the bump PR fills it in.
- Rejected: a CI failure when a row is due (CI cannot know a release is being cut; the gate belongs to the release step).

**D8. Enforcement, by who checks what.**

| Check | Where | What it catches |
|---|---|---|
| Registry lint (sub-task A) | CI (`repo-checks.yml`) | row without an existing removal task; alias skill not in the registry (and the reverse); `since` neither `next` nor at or below `plugin.json`; malformed `remove in` |
| `release-checklist.sh` (B) | release step in `dev/guidelines.md` | rows due at the version being cut; units and install steps added since the last tag |
| `/retro` and `/ipm` line (D) | weekly | a row whose `remove in` release is already cut but the name still exists |
| existing `lint_task_aliases.py` | CI | new uses of a deprecated name; its alias-specific exemptions go at removal, the permanent ones stay |

**D9. Repo-agnostic shape.**

- Generic rules live in a new root doc `upgrades.md` (peer of `lifecycle.md`), with a final "ccxp-skills instance" section naming the registry path, the helper and the `/migrate` skill.
- `repo-conventions/SKILL.md` gains a canonical rule "Deprecations registry" and `repo-conventions/templates/DEPRECATIONS.md`; the guidelines template points at `upgrades.md`. Another repo adopts the process by copying the template and reading the doc.
- `dev/guidelines.md` stays under its 8 KB cap (now 7453 bytes): the new section is a link plus the two release steps, the rest is in `upgrades.md`.

## Owner policy questions (recommendation recorded; not implemented)

- **Q1: naming.** Recommend: keep `/migrate`; rename the verb `/task migrate` to `/task move`.
  - Why: `/migrate` matches its unit contract and the SessionStart nudge text; the confusing half is the verb that moves a file between repos.
  - How: `/task move` ships as a new verb and `/task migrate` becomes one more registry row on the same window (8.0.0 removes `/migrate-task` anyway, so only the namespaced pair remains).
  - Rejected: renaming `/migrate` to `/upgrade` (breaks the nudge text and every doc, and the confusion would remain once `/migrate-task` is gone).
  - Touch points if accepted: every file `grep -rn "task migrate"` finds outside `dev/` (among them `task/SKILL.md`, `task/verbs/migrate.md`, `migrate/SKILL.md`, `repo-conventions/SKILL.md`, `repo-conventions/scripts/lint_identifiers.py`, `_repos/README.md`, `task/evals/evals.json`, several bats files), the `migrate-task` alias, `_task/deprecated.sh`, the `REPLACEMENTS` table in `lint_task_aliases.py`, the README rename table.
  - Window fit: `/task move` must ship in a minor before the 8.0.0 cut, with one more minor release between them (D1's minimum), else the removal of `/task migrate` waits for the next MAJOR.
- **Q2: window length.** Recommend at least one minor release carrying notice and replacement (the three current windows started at 7.9.0, 7.5.0 and 7.6.0 against 7.16.0, so all clear it; `blocked-by` still waits on its migration task).
- **Q3: removal timing.** Recommend every removal ships in a MAJOR (guidelines rubric: removing breaks callers).
  - Consequence: T20261211-125733 and T20261211-503774 wait for 8.0.0 with the aliases, one "Removed" section; epic E3 Q5 said "one minor release, then removal", which this reads as the window, not the release type.
  - Alternative: let data-shape readers go in the first minor after the window, gated by the migration having run; costs a `class` column and a second rule. The owner's call; 8.0.0's date is also the owner's.

## Sub-tasks (filed with the implementation PR; first one driven this run)

| Id | Title | Est | Depends on |
|---|---|---|---|
| A | Registry lint: `lint_deprecations.py` plus CI step plus tests; add the removal sentence to the `Blocked by` and `needs:` reader warnings | 2 | none |
| B | `release-checklist.sh <version>`: due rows, units since the last tag, notes block | 2 | A |
| C | Retrofit unit `7.17.0-ccxp-gh-install` (declinable, version stamp) | 2 | E |
| D | `/retro` and `/ipm` overdue-removal line | 1 | B |
| E | `/migrate status` prints the owner checklist; nudge wording "N upgrade steps due"; update `tests/migrate.bats:87,104`, `migrate/SKILL.md` (description, line 60) and `README.md:123` | 1 | none |

Not filed: the `/task move` rename (waits on Q1), any removal (waits on 8.0.0).

## Test plan

- [x] Design PR (#533): `bash design-score/scripts/score.sh` on this file clears 70.
- [x] Implementation PR (docs): `lint-docs.sh` on every touched file, `lint_paragraphs.py`, `lint_links.py`, `lint_task_aliases.py --all .` and `lint_tasks.py` pass; `context-budget` stays green (`dev/guidelines.md` under 8 KB).
- [x] Registry rows are true: each `since` re-derived with `git tag --contains` (recorded in Context above), each removal task exists.
- [x] Sub-task A (T20261215-208108) carries its own test plan (python unit tests for the registry lint, run in CI via `tests.yml`); it is driven separately, not part of this task's close.

## Done criteria

- [x] New root doc `upgrades.md` (generic rules plus the ccxp-skills instance), linked from `dev/guidelines.md`, `README.md` "Reference docs" and `repo-conventions/SKILL.md`; checked by `lint_links.py` and `grep -n upgrades.md dev/guidelines.md README.md repo-conventions/SKILL.md`.
- [x] Release steps in `dev/guidelines.md` "On-Demand Publish Process" name the deprecations gate and the notes block; checked by `lint-docs.sh` and the `context-budget` job (file stays under 8 KB).
- [x] README heading "Renamed in 7.8" corrected to 7.9.0 (the tag that first shipped the aliases); checked by `grep -n "Renamed in" README.md`.
- [x] `dev/DEPRECATIONS.md` carries the task aliases, `Blocked by` and `needs:` rows, each with a removal task and a `remove in`; checked by `lint_deprecations.py` (sub-task A) and, until it lands, by reading each removal task for its row id.
- [x] Sub-tasks A to E filed in `dev/TODO/` with `depends_on` order and queued; checked by `lint_tasks.py` on the five files and `todo-deps.sh chain`.
- [x] `/migrate` versus `/task migrate` decision recorded in section "Owner policy questions", Q1; the owner's answer stays the open item; checked by `score.sh` on this file.

## Related

- T20261212-146673 (parked): the 8.0.0 alias removal, the first deprecation the new process must track.
- T20261212-346021 (closed): task router design, the origin of the alias mechanism.
- T20261211-125733 and epic E3: the `Blocked by` window it must fit.
- T20261212-373549 (closed): the `/migrate` skill and its unit contract.

## Closed (2026-12-15)

- Shipped in **PR #533** (design, five independent review passes) and **PR #534** (`upgrades.md`, `dev/DEPRECATIONS.md`, template, guidelines release steps, README fix, three `## Trigger` sections, five sub-tasks).
- Met: every Done criterion above, checked by `lint-docs.sh`, `lint_tasks.py`, `lint_task_aliases.py --all .`, `skill_score.py --check` (SKILL.md edit kept size-neutral) and the `context-budget` job (`dev/guidelines.md` 7724 of 8192 bytes).
- Open for the owner (recommendations in "Owner policy questions", nothing implemented): Q1 rename of `/task migrate` to `/task move`; Q2 window length (at least one minor release); Q3 removal timing (every removal in a MAJOR, so `blocked-by` and `needs-key` wait for 8.0.0 with the aliases).
- Follow-ups filed: sub-tasks T20261215-208108 (registry lint), T20261215-116210 (`/migrate status` checklist and nudge wording), T20261215-215382 (release checklist), T20261215-201828 (declinable ccxp-gh install unit), T20261215-425450 (`/retro` and `/ipm` line); T20261215-376146 (HUD usage-cell test fails every day from 22:48 to 24:00 UTC: found while merging PR #534, whose `hud-ts` check was red on main itself until 00:00 UTC).
- Quality probe: docs-class, not run.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class
- Verification (`ccxp-skills:verification-before-completion`): yes, lint and ratchet runs before each PR, independent review per head commit
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): yes, for the red `hud-ts` check (bisected on an older commit; cause is a midnight-crossing clock in the test, not this change)
- Receiving code review (`superpowers:receiving-code-review`): yes, five design passes and two implementation passes, every finding fixed, no pushback
