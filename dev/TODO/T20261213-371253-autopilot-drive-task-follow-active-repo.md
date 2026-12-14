---
status: Open
estimation: 1
source: Owner chat 2026-12-13, decisions d100000031 and d100000032 (repo:ccxp-skills; they supersede d100000029 and d100000030)
description: /autopilot, /drive and /task act on the session's active repo; /repo switch is refused while this session's autopilot is on or paused; the binding lives in the session record, state, config and history stay per repo clone
related: T20261209-117117
type: feature
---

# T20261213-371253: /autopilot, /drive and /task follow the active repo

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- After `/repo switch <name>`, `/task next` and the HUD show that repo's queue, but `/autopilot`, `/drive` and the mutating `/task` verbs still act on the session cwd repo.
  - Owner: "this maybe misleading, since if I "switch" to a new repo, and I run "autopilot", then I expect the "autopilot" to run from that "repo"'s queue"
  - Owner: "L82 option A, and you don't need to ask, since /autopilot will always run on the <active repo>"
- Evidence for today's behaviour:
  - `repo/SKILL.md:28`: "Mutating work (`/drive`, `/task stage`, `/task top`, `/task bottom`, `/task sweep`, `/autopilot`) still acts on the repo of the session cwd, never on the pointer."
  - `task/verbs/stage.md:19`, `top.md:25`, `bottom.md:17`: a real run always acts on the cwd repo "(a pointer set by another session must never redirect `/drive` or `/task new`)"; `_repos/README.md:39`: "the pointer is per profile".
  - `repo/SKILL.md:55`, `todo/scripts/todo-next.sh:68`: `--skip-gated`, `--check`, `--ids`, `--tier`, `--exclude` ignore the pointer.
  - `autopilot/scripts/autopilot-state.sh:130-132`: `_ap_root` is the cwd's `git rev-parse --show-toplevel`; the state file is `<root>/dev/.autopilot-state.json`.
- Done looks like: after a switch, `/autopilot`, `/drive` and `/task` all act on the switched repo, the owner always sees which repo that is, and a switch can never move a running autopilot.

## Design

### Owner decisions this task carries

- d100000031 (repo:ccxp-skills), supersedes d100000029: `/autopilot`, `/drive` and `/task` all act on the active repo; `/repo switch` is refused while this session's autopilot is on or paused; autopilot binds at `on` and keeps the binding until `off`.
  - Owner: "yes, and "/drive" and "/task" will follow the active repo. And let's keep the design simple, each repo will have their own AP config along with the AP history."
  - Owner: "if the AP is on, we don't allow /repo switch, e.g. AP has to be off in order to switch the repo. Today, the .autopilot-*.json is in its correct location, e.g. each clone remembers their own AP progress, and as we switch repos, the HUD will read the corresponding AP history."
- d100000032 (repo:ccxp-skills), supersedes d100000030: state, config and history stay per repo clone (`dev/.autopilot-*.json` as today); only the binding lives in the session record; no shared config across repos.
- Earlier designs (per-cycle follow, state in the session slot) are dropped; nothing from them is carried.

### Phase 1: block-switch rule, autopilot binding, HUD

**1. The binding (session record).**

- A new field of the session record, `autopilot_repo` (absolute clone path), written only by autopilot through one new single-field command next to `active-repo` (`session.sh autopilot-bind <path> | --clear | (no arg: print)`, `session.sh:506-523` is the model: one record, the registry lock, nothing else changes). A binding exists exactly when it is set, which means autopilot is `on` or `paused` for this session.
- Source of the target at `on`: the record's `active_repo` (a folder name, see below), else the cwd repo.
  - `active_repo` is per session: records are one file per session (`<profile>/ccxp-sessions/<session_id>.json`, `session.sh:37`), and `session_active_repo` writes only the caller's own record (`session.sh:506-523`). The profile-wide pointer file is not used by autopilot.
  - It stores a name, not a path (characters outside `[A-Za-z0-9._-]` become `-`, at most 80; `_repos/active.sh` `active-record`). So `on` resolves the name through the registry (`_repos/resolve.sh` `repo-resolve`: exact, prefix, substring; ambiguous or no match is an error). Unresolvable (unknown, ambiguous, folder gone, no `dev/TODO`): use the cwd repo and say why in the reply. Never guess among candidates.
  - Implementation choice: have `/repo switch` also write an additive `active_repo_path` into the record and prefer it, to remove the ambiguity at the source.

**2. `/autopilot on`.**

- Resolves the target as above, stores the binding (target clone path) with `autopilot-bind`, then runs as today. Every helper call and every wake then runs against the bound clone: `_ap_root` order becomes the test override (new `AUTOPILOT_TARGET_ROOT`), then the session binding, then the cwd toplevel. `AUTOPILOT_REPO_ROOT` keeps its present meaning (the dispatch clone for `ap-work-root`); do not reuse it for the target.
- While bound, `on` (typed or a wake) uses the binding and never re-resolves; the clone, `dispatch_clone_paths`, state, config and history are all the bound clone's `dev/.autopilot-*` files, as today.
- `status` names the bound repo; with no binding it resolves the target the same way and shows `not bound (target <repo>)`. `config show|set|reset` act on the bound clone, or the resolved target when unbound; they never bind.

**3. `/autopilot off` and the stale cases.**

- `off` clears the binding (inside `autopilot-state.sh off`, so every route clears it) and tolerates all of: a missing dispatch clone (skip the pull, take the final report from the repo root; the literal-path `rm -rf` of a missing directory is fine), a missing wake (`ScheduleWakeup(stop: true)` with nothing armed is not an error), a state file that is missing or already `off` (`noop`, binding still cleared), and a bound folder that no longer exists.
- This also clears a stale binding in a restarted session (the same session id resumed keeps its record). No "overdue" escape is needed or added: `off` always works.
- A new session after a crash has a new record, so no binding: it is not blocked. Its stale peer is only a clone's `dev/.autopilot-state.json` that says `on` with a dead session behind it. Behaviour, as today:
  - `/autopilot on` in the new session (target resolves to that clone): `start` prints `dispatch` once `next_wake_at` has passed (it adopts the run: the new session binds, runs the cycle, arms its own wake), and `already-on` before that (it still binds, arms nothing, says `already on, next cycle at <time>`; typing `on` again after that time adopts it). `paused` state: `paused; use /autopilot resume`, binding set.
  - `/autopilot off` in the new session: resolves the target (active repo or cwd), clears that clone's state; if the stale state is in a different clone, `/repo switch` there first (allowed, the new session has no binding) and then `off`.

**4. `/repo switch` is refused while this session is bound.**

- `repo.sh switch` in every form (`<name>`, `-`, `--clear`, `--reset`, no argument) first asks the session record (`session.sh autopilot-bind` with no argument). A binding means exit non-zero, nothing written (neither the pointer file nor `active_repo`), and: `autopilot is on|paused for <repo>; run /autopilot off first`.
- The check is on this session's own record, never on any clone's state file or any other session: a new session has no binding and a switch in session A is not blocked by session B's autopilot. No record resolvable (no registry, no jq): no binding exists, the switch proceeds as today.

**5. HUD.**

- Finding, `hud/scripts/hud-data.sh`: repo identity and the queue cell already use `id_root` (the pointed clone, `:98-105`, `:134`), but `sl-autopilot-fields`, `sl-autopilot-stats`, `sl-autopilot-config` (`:124-128`) and `hud-trend-json` (`:189`) read `$repo_root`, the cwd clone. This is what `repo/SKILL.md:59` records: "autopilot, ledger, CI and trend stay with the session's clone".
- Change: the autopilot cell, its stats and config, and the trend/history read `id_root`, the active clone's `dev/.autopilot-*.json`. The ledger and CI stay with the session's clone.
- Safe because a session's autopilot is bound to the active repo while it runs (switch is refused), and with no binding this session runs none. Caveat to record in the docs: another session's autopilot running in a clone this session switched to is shown as that clone's run (same as two sessions sharing a cwd clone today).

### Phase 2: `/task` verbs follow the active repo

- Today `/task list` and `/task next` follow the pointer file (read-only, via `active-queue-dir`), while `stage`, `top`, `bottom` (real runs), `sweep`, `claim`, `release`, `new` and `migrate` act on the cwd repo by design.
- Real impact to handle:
  - **Source of truth.** The pointer file is per profile, the session record is per session. Mutating verbs must read the session's `active_repo` (via the same name-to-path resolver as `autopilot`), never the shared file, which is why the docs forbid it today; the read-only followers move to the same resolver, so the HUD, `/task list` and `/task stage` cannot disagree. The pointer file stays only as the fallback when no session record resolves.
  - **Writes in another clone.** `queue-op.sh --repo` already takes a path; self-isolation (`_worktree/self-isolate.sh`, based on the cwd's git root) and `land.sh` / the gh wrappers must run in a worktree of the active repo; claims key on the worktree path (`claimant_id`), so a claim now lives in that repo's worktree and `claim status` must look there.
  - **Instructions are the cwd repo's.** The session loaded the cwd repo's `CLAUDE.md` and `dev/guidelines.md`; acting on the active repo means reading that repo's own (merge policy, queue rules) before the first write.
  - **Profile and ownership.** `/repo switch` is the one choke point: it runs the persona's profile check (`agent-pairing/scripts/repo-profile.sh <path>`: `same|other|unknown`, `agent-pairing/assets/ccxp-agent.md:112-113`) and asks once on `other`; a repo of another org or profile (the d98 ownership answers encoded in `_session/migrate-isolation.sh:54,252,286` treat synx org repos as not this profile's) is the case it flags. Later verbs do not re-check. `dev/guidelines.md` still assumes one GitHub account for sibling repos.
  - **The rule text changes.** "Mutating work stays in the launch repo" (`dev/guidelines.md:99`, `repo-conventions/templates/guidelines.md:101`, `repo/SKILL.md:57`, "Read-only toward every repo") becomes: mutating work stays in the cwd repo or the session's active repo, always in a worktree or ephemeral clone, never in another live session's working tree. The ccxp-agent line "never for a job that writes" (`ccxp-agent.md:112`) changes with it.

### Phase 3: `/drive`

- A bare `/drive` pick and `/drive T<id>` resolve in the active repo. When it differs from the cwd repo, `/drive` handles it like Phase 1.5 (cross-repo dispatch): a fresh clone or a self-isolation worktree of the active repo (decide at drive time; the fresh ephemeral clone is the safe default, per "never `cd` into an existing local clone"), claim, design, PR and `/address-pr` from there. `_taskid/in-this-repo.sh` and `_taskid/url.sh` (cwd-based) must take the repo.
- Autopilot already dispatches `/drive` in its own clone with `--no-isolate`; the dispatch clone is now a clone of the bound repo, so nothing else changes for it.
- Phases 2 and 3 are larger than phase 1; the task may be split at drive time (phase 1 first, it settles the owner's report). No extra task is filed now.

### Docs and tests to update

- `repo/SKILL.md` (`:22-28` the switch refusal and what now follows the active repo, `:55`, `:57`, `:59` HUD), `_repos/README.md` (followers list, `:39`), `autopilot/SKILL.md` (Target repo and binding, `on`/`off`/stale behaviour, "Helper and files"), `task/SKILL.md` and `task/verbs/stage|top|bottom|sweep|claim|release|new.md` (the "Active repo" paragraphs), `drive/SKILL.md` (Phase 1 and 1.5), `dev/guidelines.md` and its template, `agent-pairing/assets/ccxp-agent.md`, `hud/README.md`.
- Release note: MINOR; behaviour changes only for a session that has used `/repo switch`.

### Open questions for the owner

- **Two sessions on one clone.** State is per clone, so two live sessions bound to the same clone share one `dev/.autopilot-state.json`; the busy marks and the task claim arbitrate (best-effort, as today). Add the owning session id to the state and refuse `on` when it names another live session?
- **Which source when no session record resolves** (no registry, no jq): fall back to the pointer file for `/task` and `/drive` as proposed, or to the cwd repo only?

## Acceptance criteria

- Phase 1:
  - With `active_repo` naming registered repo B and cwd repo A, `/autopilot on` binds B, clones B, reads B's queue and B's `dev/.autopilot-*.json`; its reply and `status` name B. With no `active_repo`, or an unresolvable one (reason printed), it binds A. No prompt in any case.
  - Every later helper call and wake uses the bound clone, whatever the cwd.
  - `/repo switch <x>`, `switch -` and `switch --clear` are refused while this session is `on` or `paused`, with the `/autopilot off` message, and write nothing; after `off` they work. A second session, or a new session after a crash, is not blocked.
  - `off` clears the binding even when the dispatch clone, the wake, the state file or the bound folder is missing.
  - Stale `on` state in a clone with no live session behaves as spelled out in 3 above.
  - The HUD autopilot cell, stats, config and trend read the active clone's `dev/.autopilot-*.json`; the ledger and CI stay with the session's clone.
  - Each repo keeps its own `dev/.autopilot-config.json` and history; nothing shared.
- Phase 2: `/task stage|top|bottom|sweep|claim|release|new` real runs act on the session's active repo (queue edit, claim, PR in that repo's worktree), read-only verbs agree with them, and a pointer set by another session changes nothing.
- Phase 3: `/drive` with an active repo other than the cwd works that repo's task end to end from its own clone or worktree and never writes in the live working tree of the active clone.
- Docs above updated; `repo/SKILL.md` no longer lists `/drive`, `/task` or `/autopilot` as cwd-only.

## Test plan (bats)

- `tests/autopilot_state.bats` (temp `CCXP_PROFILE_DIR` with `ccxp-sessions/` and a session record, the `ccxp-repos.json` registry fixture built as `tests/repos.bats` does with `CCXP_REPO_ROOTS` plus `scan`, temp git repos with `dev/TODO`):
  - target resolution: record `active_repo` registered gives that clone; empty gives the cwd repo; unknown, ambiguous and gone-folder give the cwd repo plus a reason; the profile pointer file set differently is ignored.
  - `on` writes the binding; later helper calls from another cwd use the bound clone; state, config and history are read and written only under that clone's `dev/`.
  - `off` clears the binding; it succeeds with a missing dispatch clone, no wake, a missing or already-off state file, and a bound folder that is gone; a leftover binding in a restarted session is cleared by `off`.
  - stale `on` state in a clone, no binding in the session: `on` before `next_wake_at` prints already-on and binds; after it, dispatches; `paused` prints the resume hint; `off` clears it.
  - per-clone files: a run on B leaves A's `dev/.autopilot-*.json` untouched and switching back after `off` finds A's history.
- `tests/repos.bats`: `switch` (name, `-`, `--clear`, `--reset`) with a binding in this session's record is refused with the message and leaves the pointer file and `active_repo` unchanged; without a binding (and with another session's binding) it works; no resolvable record means no refusal; docs guard: `repo/SKILL.md` no longer lists `/autopilot`, `/drive`, `/task` as cwd-only.
- Session test file (`tests/session_registry.bats`): `autopilot-bind` sets and clears only `autopilot_repo`, per record, under the lock.
- HUD tests (`tests/hud_*`): with a valid switch the AP cell, stats, config and trend come from the active clone's files; with none, from the cwd clone.
- Phase 2/3 (when implemented): `queue-op` real run with the active repo set acts in that repo's worktree; the read-only verbs and the mutating verbs resolve the same repo; a pointer file written by another session is ignored when the record resolves.
- Existing `autopilot_state.bats`, `repos.bats`, `todo_next` and HUD tests stay green (no-switch behaviour unchanged).

## Queue position

- Staged at the back of `queue.md`, no `/task top`. Move it up at the next IPM if the owner switches repos daily; phase 1 alone fixes the reported surprise.
