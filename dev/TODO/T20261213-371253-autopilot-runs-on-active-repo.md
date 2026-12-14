---
status: Open
estimation: 1
source: Owner chat 2026-12-13, decisions d100000029 and d100000030 (repo:ccxp-skills)
description: /autopilot re-resolves its target at the start of every cycle from the session's active repo (cwd repo when unset), with no prompt, shows the target, and keeps all its bookkeeping in the session slot next to the ledger
related: T20261209-117117
type: feature
---

# T20261213-371253: /autopilot follows the session's active repo, cycle by cycle

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- After `/repo switch <name>`, `/task next` and the HUD show that repo's queue, but `/autopilot on` still runs on the session cwd repo.
  - Owner: "this maybe misleading, since if I "switch" to a new repo, and I run "autopilot", then I expect the "autopilot" to run from that "repo"'s queue"
  - Owner, on the option that follows the switch: "L82 option A, and you don't need to ask, since /autopilot will always run on the <active repo>"
- d100000029 (repo:ccxp-skills): "/autopilot always runs on the active repo (the /repo switch pointer when set, else the cwd repo), with no confirmation prompt".
- d100000030 (repo:ccxp-skills): "the state of the autopilot should be captured in the session along with the ledger, not in the repo."
- Owner on the first design (keep the starting repo until `off`/`on`): "L97, rethink about the design." This task replaces that design with per-cycle re-resolution (below).
- Evidence for today's behaviour:
  - `repo/SKILL.md:28`: "Mutating work (`/drive`, `/task stage`, `/task top`, `/task bottom`, `/task sweep`, `/autopilot`) still acts on the repo of the session cwd, never on the pointer."
  - `repo/SKILL.md:55`: `todo-next.sh --skip-gated`, `--check`, `--ids`, `--tier`, `--exclude` ignore the pointer (`todo/scripts/todo-next.sh:68`).
  - `autopilot/scripts/autopilot-state.sh:130-132`: `_ap_root` is the cwd's `git rev-parse --show-toplevel`; the state file is `<root>/dev/.autopilot-state.json`; `ap-clone-path` and Phase 3's `REPO_ROOT` derive from the same root.
- Done looks like: after a switch, the next autopilot cycle runs on the switched repo's queue, the owner always sees which repo that is, and no autopilot bookkeeping is written into any repo.

## Design

### 1. Target = this session's active repo, not the profile pointer

- Source: the session record's `active_repo` field (`_session/session.sh active-repo`, written by `/repo switch`); cwd repo when empty. Autopilot does not read the profile-wide pointer file (`_repos/active.sh`, `<profile>/state/ccxp-active-repo`).
  - That removes the stale-pointer-from-another-session risk: another session's switch can never retarget this session's loop.
- Checked in the code (findings):
  - **Per session, really.** Records are one file per session, `<profile>/ccxp-sessions/<session_id>.json` (`session.sh:37`); `session_active_repo` writes only `.active_repo` of the record that `session_whoami` resolves for the caller, under the registry lock (`session.sh:506-523`). `whoami` resolves by `CCXP_SESSION`, hook session id, process ancestry to the claude pid, and only then "the cwd repo when exactly one live session has it" (`session.sh:43`). A wake fires inside the same session, so it resolves the same record.
  - **It stores a name, not a path.** `active_repo` is the folder name, characters outside `[A-Za-z0-9._-]` replaced by `-`, at most 80 (`_repos/active.sh` `active-record`, `session.sh:516`). Two clones with one folder name, or a renamed folder, are ambiguous.
  - **So autopilot needs a name-to-path step.** Resolve the name through the repo registry (`_repos/resolve.sh` `repo-resolve`: exact, prefix, substring; ambiguous or no match is an error). Not resolvable (unknown, ambiguous, folder gone, or no `dev/TODO`): fall back to the cwd repo and print why in the cycle's dispatch line and `status`. Never guess among candidates.
  - Implementation choice (not a design question): have `/repo switch` also write an additive `active_repo_path` into the record and prefer it, falling back to name resolution. It removes the ambiguity at the source.
- One resolver for everyone: `autopilot-state.sh target` prints the absolute repo path and `source=session|cwd` (plus the fallback reason); skills, `status` and tests call it, never read the record themselves.

### 2. Re-resolve at the start of every cycle

- Phase 3 starts each cycle by running `autopilot-state.sh target`; no sticky binding, no `off`/`on` to follow a switch, no prompt (d100000029).
- The clone, `pull`, `holds-check`, `prune`, `pickable`, `top`, `todo-next.sh --skip-gated`/`--check` and the dispatch prompt all take that cycle's target.
- A switch while a cycle is busy takes effect at the next cycle; the running cycle finishes on the repo it started on (its slot records its target; a wake or Phase 4 for that cycle uses the slot's target, not a fresh resolve).
- With parallel slots (`max_dop`), each dispatch resolves its own target; slots already in flight keep theirs.
- `status` shows: `target: <repo> (source=session|cwd)` for the current or last cycle, each busy slot's repo, and, when the session's active repo now differs from the current cycle's target, `next cycle will run on <repo>`.

### 3. State lives in the session slot, keyed by target where needed (d100000030)

- File: `autopilot-state.json` in the directory `ledger.sh file` resolves to, `<profile>/ccxp-sessions/<slot>/`, next to the ledger. Nothing from autopilot bookkeeping is written into the cwd repo or the target repo.
- Session-wide: `status` (on/paused/off), `started_at`, counters and daily caps counters, `next_wake_at`, `notices`, `lifetime_*`, `current_target`.
- Keyed by target repo path (so repos never mix):
  - `dispatch_clone_paths` (one clone per target and slot; `clone-path <target>` already hashes the root) and the dispatch-clone record;
  - `slots` entries (`busy_since`, `current_task`, plus `target`);
  - `last_outcome`, `last_task`, `last_stuck_reason` of the last cycle on that target;
  - `holds` and `cursors` (a hold on one repo's task must not hide another repo's task of the same id shape);
  - history lines (`dev/.autopilot-history.jsonl` today) carry the `target`; where the file lives is an open question below.
- What this changes:
  - **Read/write path:** `autopilot-state.sh` `ap-state-file` (keep the `AUTOPILOT_STATE_FILE` test override) resolves the slot dir through the ledger resolver (`session.sh ledger-file`); with isolation off it falls back to the directory of the legacy ledger file.
  - **HUD:** the AP cell, trend snapshot and stats read through the same resolver, not `$repo_root/dev/.autopilot-state.json` (`hud/scripts/hud-lib.sh` `sl-autopilot-fields` and the clone lookup near `:756`, the stats call near `:365`, `hud-trend.sh:136`). The cell shows the session's own run and may tag the current target.
  - **`overdue`:** `ap-overdue` and the `report` line "overdue: no wake fired since ..." (`autopilot-state.sh:376`, `:1090`) read the slot state; a slot with no state reads as off, never overdue.
  - **Wake/resume after a restart:** same session, same slot, same state, so a wake (`/autopilot on`) and `resume` find the run. A session with a new slot starts with no run; an old slot's run is not adopted.
  - **Existing `dev/.autopilot-state.json`:** legacy and read-only. Either a one-time unit in `migrate/migrations/` that moves an `on`/`paused` one into the slot, or ignore it (reads as off, as a pre-schema-2 file does today); decide in implementation and put it in the release notes. No repo file is written any more.
  - **Tests:** `tests/autopilot_state.bats` plus the HUD autopilot tests that set up `dev/.autopilot-state.json`.

### 4. Visibility (never hidden)

- The `/repo switch` reply gets one line: `autopilot will run its next cycle on <repo>` (or, with the loop on and a cycle busy, `the running cycle finishes on <repo-A>; the next one runs on <repo-B>`).
- `/autopilot on` names the target (first reply line, and the `already on` line); `/autopilot status` as in section 2.
- Each cycle's dispatch line (and the sub-agent prompt header) names the repo, e.g. `cycle 7 on <repo> (source=session)`; the Phase 5 final report lists the repos worked on.

### 5. Docs to update

- `repo/SKILL.md:28` and `:55`: remove `/autopilot` from the "still acts on the repo of the session cwd" list and say it follows the session's active repo; keep that list for `/drive` and `/task stage|top|bottom|sweep`.
- `autopilot/SKILL.md`: a "Target repo" section (section 1-2 rules), Phase 3 using `$TARGET`, Phase 0 status lines, and the "Helper and files" bullet: state in the session slot, not `dev/.autopilot-state.json`.
- `hud/README.md` and the `hud/` comments naming `dev/.autopilot-state.json`; the `.gitignore` entry can go once the migration decision lands.
- `_repos/README.md` consumers list; `dev/guidelines.md` Multi-repo bullet "Mutating work stays in the launch repo" (autopilot works in its own dispatch clone, never in the target's working tree, so the rule holds).
- Release note: MINOR (no change without a switch; with one, the loop now follows it).

### 6. Open questions for the owner (not decided here)

- **Config and history files.** Should `dev/.autopilot-config.json` (caps, `max_dop`) and `dev/.autopilot-history.jsonl` (the log behind `stats`, trend, final report) stay per repo or move to the session slot? The owner said only "state"; until answered this task moves only the state file, and history lines carry a `target` field either way.
- **Other commands.** Should `/drive` and `/task stage|top|bottom|sweep` follow the session's active repo too? d100000029 covers only `/autopilot`. A bare `/drive` would otherwise disagree with `/autopilot` after a switch.
- **Per-cycle follow versus sticky binding.** This task follows per cycle (owner: "rethink"); sticky (bind at `start`, move only on `off`/`on`) stays an alternative.
  - Per cycle, pros: matches "always runs on the active repo"; no extra step after a switch; no stale binding to explain.
  - Per cycle, cons: an accidental switch silently moves unattended work at the next cycle (mitigated by the switch reply line, `status`, and each dispatch line naming the repo); per-target holds/cursors/clones multiply state; a flip-flop switch alternates repos.
  - Sticky, pros: predictable, one clone and one holds set per run, simplest state. Sticky, cons: the surprise the owner reported (switch, then autopilot still on the old repo) unless it prompts or rebinds.
- **Two sessions on one target.** With state per session, nothing refuses two sessions looping on the same repo; the task claim (`claimed_by`) already stops them taking the same task. Keep that, or add a start-time warning?

## Acceptance criteria

- With the session's `active_repo` naming repo B (registered) and cwd repo A, the cycle's clone, `pickable`/`top` and `todo-next --skip-gated` use B, and the cycle's dispatch line, `/autopilot on` and `status` name B with `source=session`.
- With `active_repo` empty, behaviour is today's (target = cwd repo A, `source=cwd`). Unknown, ambiguous or vanished name: target = A, with the reason printed; no prompt in any case.
- Another session's `/repo switch` (and the profile pointer file) never changes this session's target.
- A switch while a cycle is busy: that cycle finishes on its starting repo (its slot, clone and report unchanged); the next cycle runs on the new repo with no `off`/`on`; `status` shows `next cycle will run on <repo>` in between.
- Clones, `slots`, last-cycle result, holds and cursors are kept per target: a cycle on B never reads or releases A's holds or reuses A's clone, and switching back to A finds A's entries intact.
- State is read and written only in the session slot next to the ledger; a run writes no `dev/.autopilot-state.json` (or other autopilot file) into any repo's `dev/` for state; after a restart of the same session `status`, `resume` and a wake find the same run.
- The HUD AP cell and `overdue` read the slot state; a session with no run shows AP off whatever the cwd or switch says.
- The `/repo switch` reply carries the autopilot line; docs in section 5 are updated and `repo/SKILL.md` no longer lists `/autopilot` as cwd-only.

## Test plan (bats)

- `tests/autopilot_state.bats` (temp `CCXP_PROFILE_DIR` with `ccxp-sessions/` and a session record, the `ccxp-repos.json` registry fixture, built the way `tests/repos.bats` does (`CCXP_REPO_ROOTS` plus `scan`), temp git repos with `dev/TODO`):
  - `target`: record `active_repo` set and registered gives that repo with `source=session`; empty gives the cwd repo `source=cwd`; unknown, ambiguous (two registry hits) and gone-folder give the cwd repo plus a reason; the profile pointer file set differently is ignored.
  - Per-session: two records with different `active_repo`; each caller resolves its own.
  - Per-cycle: `start`, run the cycle-begin step, change `active_repo`, run it again: second cycle's target and clone differ; a busy slot keeps its recorded `target`; `status` prints `next cycle will run on <repo>` between them.
  - Per-target keys: holds, cursors, `last_outcome` and `dispatch_clone_paths` for A survive a cycle on B and are not seen by it.
  - The state path resolves into the slot (legacy ledger dir with isolation off); no file appears under any repo's `dev/`; a new process on the same slot reads the same state, wake and `resume` included; `overdue` and `report` read the slot, an empty slot reads as off.
  - `pickable`/`top` against B's queue return B's tasks, not A's.
- `tests/repos.bats`: the `/repo switch` and `switch -` output includes the autopilot line (idle and busy-cycle variants); a grep guard that `repo/SKILL.md` no longer lists `/autopilot` as cwd-only.
- `tests/session*.bats` (or the existing session test file): `active-repo` is per record, if not already covered.
- HUD tests (`sl-autopilot-fields`, trend snapshot): the cell reads the slot state, ignores a stale repo `dev/.autopilot-state.json`, shows AP off for a session with no run.
- Existing `autopilot_state.bats`, `repos.bats` and `todo_next` tests stay green (no-switch behaviour unchanged; only the state path moves).

## Queue position

- Staged at the back of `queue.md`, no `/task top`: a behaviour fix the owner wants soon, not an incident. Move it up at the next IPM if the owner switches repos daily.
