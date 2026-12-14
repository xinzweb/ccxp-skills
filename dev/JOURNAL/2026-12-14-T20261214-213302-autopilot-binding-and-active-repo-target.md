---
status: Done
estimation: 1
source: Split of T20261213-371253 at drive time (phase 1, part B); owner decisions d100000031 and d100000034
description: /autopilot on binds the active repo in the session record, every helper call and wake runs against the bound clone, /repo switch is refused while bound, off always clears the binding
related: T20261213-371253
type: feature
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261214-213302: autopilot binding and the active repo as autopilot target

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: `/autopilot` acts on the cwd repo (`autopilot/scripts/autopilot-state.sh:129`) whatever `/repo switch` set, and nothing stops a switch moving the work mid-run.
- **Solution**: `/autopilot on` stores a binding (slug and clone path) in this session's record via `session.sh autopilot-bind`; helpers resolve the target as `AUTOPILOT_TARGET_ROOT`, then the binding, then the cwd toplevel; `repo.sh switch` is refused while a binding exists; `off` clears it on every route. Part B of phase 1 of T20261213-371253.

## Problem

- `_ap_root` is `git rev-parse --show-toplevel` of the cwd and the state file sits under it (`autopilot-state.sh:129-134`), so after `/repo switch` the HUD shows one repo while `/autopilot on` runs in another.
- Owner: "I expect the "autopilot" to run from that "repo"'s queue" and "if the AP is on, we don't allow /repo switch, e.g. AP has to be off in order to switch the repo" (d100000031).
- No field in the session record can hold a binding: `session.sh` only has `active_repo` (`_session/session.sh:506-523`).

## Context

- Decisions carried: d100000031 (act on the active repo; switch refused while this session's autopilot is on or paused; bind at `on`, keep until `off`) and d100000034 (binding in the session record).
- State location does not change in this part (still `<clone>/dev/.autopilot-*`, rooted at the bound clone); part C (T20261214-220182) moves it to the slug directory.
- Open-question defaults chosen at drive time (recorded in the parent task): exact-match lookup for the stored `active_repo` (an additive `active_repo_path` is written by `/repo switch` and preferred); `/autopilot resume` in a new session binds like `on`.

## Solution

- **`session.sh autopilot-bind <slug> <path> | --clear | (no arg: print)`** next to `active-repo`: one field `autopilot_bind {slug, path}`, this session's own record, under the registry lock, nothing else changes (model `session_active_repo`, `session.sh:509-523`).
- **Active repo resolution** (new `active-resolve` in `_repos/active.sh`, the one shared resolver; `autopilot-state.sh target` is a thin wrapper): the record's `active_repo_path` if it is a repo with `dev/TODO`, else the registry lookup of `active_repo` by exact folder name, else the cwd repo with a printed reason (unknown, ambiguous, gone folder, no `dev/TODO`). The profile pointer file is never used. `repos-switch` also writes `active_repo_path` (additive; cleared with `--clear`).
- **Target override order** for `_ap_root`: `AUTOPILOT_TARGET_ROOT` (tests), the session binding, the cwd toplevel. `AUTOPILOT_REPO_ROOT` keeps its meaning (dispatch clone).
- **`on`** binds before it runs; while a binding exists `on` (typed or wake) never re-resolves. `target` names the repo (`bound <slug> (<path>)` or `not bound (target <slug> (<path>))`), also the `repo:` line of `report`; `status` stays `on|paused|off` because the HUD and the wake parse it; `config show|set|reset` use the bound repo or the resolved one when unbound and never bind.
- **`repos-switch`**: every form checks this session's record first; with a binding exit 8 and `autopilot binding exists (autopilot on|paused for <repo>); run /autopilot off first`. No registry, no jq or no resolvable record: no binding, check passes. Another session's binding and a restarted session do not block.
- **`off`** clears the binding inside `autopilot-state.sh off` on every route; tolerates a missing dispatch clone (skip the pull, final report from the repo root), a missing wake, missing or already-off state (`noop`, binding still cleared) and a gone bound folder. Stale `on` state in a new session: `start` prints `dispatch` once `next_wake_at` has passed, `already-on` before that; `paused` prints the resume hint; `resume` binds like `on`.
- **Alternatives rejected**:
  - Per-cycle follow of the pointer: a switch mid-run would move a running autopilot (owner dropped it).
  - Binding in the profile pointer file: shared by all sessions, so session A's switch would move session B (d100000034).
  - An "overdue" escape for `off`: `off` must always work; the `ap-overdue` logic stays informational.

## Root cause

- `_ap_root` was written when one session meant one clone and no pointer existed (`autopilot-state.sh:129`); the pointer (T20261209-117117) added a second notion of "which repo" without telling the autopilot: an oversight of the pointer's read-only scope, documented as deliberate in `repo/SKILL.md:28` until d100000031 reversed it.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `autopilot/scripts/autopilot-state.sh` | `118-134`, `376`, `914-920`, `1242-1245`, `1293` | root resolution, overdue, work root, clone path, off |
| `_session/session.sh` | `31-32`, `253`, `287`, `506-523` | record schema and the single-field writer to copy |
| `_repos/repos.sh`, `_repos/active.sh` | `563-601` | `repos-switch` refusal; home of `active-resolve` |
| `autopilot/SKILL.md`, `repo/SKILL.md`, `_repos/README.md` | autopilot "Helper and files", switch notes | docs |
| `tests/autopilot_binding.bats` (new), `tests/autopilot_state.bats` | n/a | the new file holds the binding cases; the old one keeps its isolation |

## Test plan

- [x] `tests/autopilot_binding.bats`: `autopilot-bind` sets and clears only its field, per record, under the lock; invalid args refused.
- [x] `tests/autopilot_binding.bats` (temp `CCXP_PROFILE_DIR`, session record, registry fixture, temp git repos): target resolution (registered `active_repo`, `active_repo_path`, empty, unknown, ambiguous, gone folder, pointer file ignored); `on` binds and later calls from another cwd use the bound repo; `target` names it.
- [x] `tests/autopilot_binding.bats`: `off` clears the binding with a missing dispatch clone, no wake, missing or already-off state, gone bound folder and a leftover binding; stale `on` before and after `next_wake_at`; `paused` hint; `resume` binds.
- [x] `tests/autopilot_binding.bats`: a bound session is refused in every switch form with the `/autopilot off` message and writes nothing; unbound, another session's binding and no resolvable record are not refused; docs guard that `repo/SKILL.md` no longer lists `/autopilot` as cwd-only.

## Done criteria

- [x] `session.sh autopilot-bind` writes one field per record: `tests/autopilot_binding.bats`.
- [x] `/autopilot on` binds the active repo (cwd repo plus reason when none or unresolvable), no prompt; later helper calls use it from any cwd: `tests/autopilot_binding.bats` target cases.
- [x] Every `/repo switch` form is refused while this session is bound, allowed after `off`, not blocked by another session or a crashed one: `tests/autopilot_binding.bats`.
- [x] `off` clears the binding on every route listed above: `tests/autopilot_binding.bats` off cases.
- [x] `target` and `report` name the target repo (`status` stays `on|paused|off`): `tests/autopilot_binding.bats` target cases, `autopilot/binding.md`.
- [x] Open-question defaults (exact match, `resume` binds) behave as stated: `tests/autopilot_binding.bats`.

## Closed (2026-12-14)

- Shipped in one PR: `session.sh autopilot-bind` and `active-repo <name> <path>`, `active-resolve` in `_repos/active.sh`, target resolution and the binding in `autopilot-state.sh` (`start`, `resume`, `off`, `target`, a `repo:` line in `report`), the exit 8 refusal in `repos-switch`, and the docs (`autopilot/binding.md`, `autopilot/SKILL.md`, `repo/SKILL.md`, `_repos/README.md`, `glossary.md`). Claim PR #411, split PR #404.
- Design approved in-conversation 2026-12-14 (owner decisions d100000031 and d100000034, parent T20261213-371253); design-score 100.
- Met: all six done criteria; tests in `tests/autopilot_binding.bats` (22 cases, hermetic: temp profile, temp sessions dir, temp git repos), `tests/repo_active.bats` adjusted for the additive `active_repo_path`.
- Deviations from the task text, on purpose:
  - `status` still prints `on|paused|off` (the HUD and the wake parse it); the repo is named by `target` and by the `repo:` line of `report`.
  - Tests live in one new file, `tests/autopilot_binding.bats`, instead of extending three files; `tests/autopilot_state.bats` is unchanged and keeps its isolation (with `AUTOPILOT_STATE_FILE` set and no `CCXP_SESSIONS_DIR` the session record is never read or written, so no test touches a real record).
  - The detail text moved to `autopilot/binding.md` to keep `autopilot/SKILL.md` at its score baseline.
- Open-question defaults used (the owner can veto): two sessions on one repo share the state; no resolvable record falls back to the cwd repo; a stored `active_repo` is matched by exact folder name, preferring `active_repo_path`; `/autopilot resume` binds like `on`; a stale `on` run is adopted once `next_wake_at` has passed.
- Interim limit: the state files still live in the bound clone (part C moves them to the slug directory), and the HUD still reads the cwd clone until part C.
- Carried-over nit from part A fixed: the `gh-config.sh` comment now says the last assignment line wins, as the code does.
- Quality probe: 13 files, no new shellcheck findings (`_repos/active.sh`, `_repos/repos.sh`, `gh-config.sh` clean; `_session/session.sh` 2 and `autopilot-state.sh` 30 findings, identical to `origin/main`).
- Quality regression (shellcheck_warning,shellcheck_info,file_loc): the probe scores whole touched files and this change touches `autopilot/scripts/autopilot-state.sh` (30 findings, 2 warnings, more than 1400 lines) and `_session/session.sh` for the first time in the recorded series; the finding counts per file are unchanged from `origin/main`.
- Review round 1 (independent agent) fixed before merge: `start`, `resume` and `off` no longer run their work inside `$(...)` (it dropped `set -e`, so a failed state write still printed `started`); `AP_TARGET` is a local, not exported; a failed bind or clear is loud on stderr and a failed clear exits non-zero; the switch refusal prints the real state of the bound run; docs (`_repos/README.md`, the `idle-wake.sh` comment) and one test's cwd corrected. Left as is on purpose: the target is resolved for every command (about 0.4 s when unbound and no session env, nothing on the HUD path, which sets `AUTOPILOT_STATE_FILE`), and `start` on a stale `on` run binds the new session even when the previous run's session is still alive (a live one is the user's own to `off` first).
- Review round 2 (fresh agent on the fix commit) fixed before merge: `off` with an unwritable state still clears the binding (and exits non-zero); the bind-failure notice no longer claims only a missing record.
- Follow-ups: none filed; parts C to E of T20261213-371253 continue.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0, code-class (cases written against the design before the code)
- Verification (`ccxp-skills:verification-before-completion`): yes, per-criterion evidence run in Phase 3.6
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR comments
