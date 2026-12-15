---
status: Design
estimation: 1
source: owner request 2026-12-15 ("a generic upgrade, migration, deprecation process for ccxp-skills repo; in the future, we can generalize it for other repos")
related: T20261212-146673, T20261212-346021, T20261211-125733, T20261212-373549, T20261212-134335, T20261212-197892
type: feature
description: design and document one upgrade, migration and deprecation process for ccxp-skills, with the lint and tooling hooks it needs, reusable by other repos
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-206625: A generic upgrade, migration and deprecation process for ccxp-skills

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
- Out of scope here: implementing the tooling (filed as sub-tasks), cutting any release, performing the 8.0.0 removals (T20261212-146673 stays parked), and the `Blocked by` removal (T20261211-125733).

## Done criteria

- A new "Upgrade, migration and deprecation" section or file, linked from `dev/guidelines.md` and (generic part) from `repo-conventions`.
- Release process step list in `dev/guidelines.md` updated to check deprecations due and migrations required.
- The existing windows (task aliases, `Blocked by`) re-expressed under the one process, each with a removal task and trigger.
- Sub-tasks filed for each tooling piece the design finds necessary (candidates: deprecated-names-past-window lint, release-note checklist, upgrade-action notice, `/retro` or `/ipm` overdue check); the designer confirms the list at `/iterate`.
- Decision recorded on the `/migrate` versus `/task migrate` naming.

## Related

- T20261212-146673 (parked): the 8.0.0 alias removal, the first deprecation the new process must track.
- T20261212-346021 (closed): task router design, the origin of the alias mechanism.
- T20261211-125733 and epic E3: the `Blocked by` window it must fit.
- T20261212-373549 (closed): the `/migrate` skill and its unit contract.
