---
status: Open
estimation: 1
source: Owner chat 2026-12-13, decision d100000029 (repo:ccxp-skills)
description: /autopilot always runs on the active repo (the /repo switch pointer when set, else the cwd repo), with no confirmation prompt, and says which repo it targets
related: T20261209-117117
type: feature
---

# T20261213-371253: /autopilot runs on the active repo (the /repo switch pointer)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- After `/repo switch <name>`, `/task next` and the HUD show that repo's queue, but `/autopilot on` still runs on the session cwd repo.
  - The owner finds this misleading: "this maybe misleading, since if I "switch" to a new repo, and I run "autopilot", then I expect the "autopilot" to run from that "repo"'s queue"
  - Owner pick, on the option that follows the pointer: "L82 option A, and you don't need to ask, since /autopilot will always run on the <active repo>"
- Decision d100000029 (repo:ccxp-skills): "/autopilot always runs on the active repo (the /repo switch pointer when set, else the cwd repo), with no confirmation prompt".
- Evidence for today's behaviour:
  - `repo/SKILL.md:28`: "Mutating work (`/drive`, `/task stage`, `/task top`, `/task bottom`, `/task sweep`, `/autopilot`) still acts on the repo of the session cwd, never on the pointer."
  - `repo/SKILL.md:55`: `todo-next.sh --skip-gated`, `--check`, `--ids`, `--tier`, `--exclude` ignore the pointer (`todo/scripts/todo-next.sh:68`, "they must never see another repo's backlog").
  - `autopilot/scripts/autopilot-state.sh:130-132`: `_ap_root` is `git rev-parse --show-toplevel` of the cwd, and the state file is `<that root>/dev/.autopilot-state.json`; `ap-clone-path` and Phase 3's `REPO_ROOT` derive from the same root.
- Done looks like: after a switch, `/autopilot on` dispatches against the switched repo's queue, and the owner can always see which repo that is.

## Design

### Behaviour (owner chose option A's spirit, minus the prompt)

- **Target resolution.** `/autopilot on|status|off|pause|resume|config` resolve the target repo through `_repos/active.sh` `active-get`, and fall back to the cwd repo when there is no pointer (exit 1) or it is stale (exit 3, which already prints a note).
  - No confirmation prompt, ever (d100000029).
  - One helper, `autopilot-state.sh target` (prints the absolute repo path, and `source=pointer|cwd`), so skills and tests share a single resolver; no second reader of the pointer.
- **What follows the target.** The dispatch clone (`clone-path <target>`, clone of the target's `origin`), the `todo-next.sh --skip-gated` / `--check` calls and `pickable`/`top`/`holds-check`/`prune` (all already take `$CLONE_PATH`), `config`, and the state file.
  - The state records `target_repo` (absolute path) when `start` runs, so a wake, `off` and `status` never have to guess.
- **Pointer change while on (explicit, not silent).** Decision for the task: autopilot keeps its binding; it does not rebind on its own.
  - Why: a rebind would orphan in-flight slots, holds, cursors and the dispatch clone, which are all per-repo.
  - `/autopilot status` prints `target: <repo> (bound at start)` and, when the pointer now names another repo, `pointer is now <other>; /autopilot off then /autopilot on to follow it`.
  - A typed `/autopilot on` while bound to another repo changes nothing and says so (same line); it is not a rebind trigger.
  - Alternative the owner may prefer: `on` while on and the pointer differs rebinds after a clean drain of the busy slots. Left as an open question below; the keep-binding default is the safe one.
- **Visibility (never hidden).** Three places print the target repo and where it came from (`pointer` or `cwd`):
  - the `/repo switch` reply, with one added line: `autopilot will target <repo>` (or `autopilot is on for <bound repo>; it keeps that binding` when a run is live);
  - `/autopilot on` (first line of the reply, and the `already on` line);
  - `/autopilot status` (and the Phase 5 final report header).

### State file location (the one real design choice)

- Today `dev/.autopilot-state.json` lives in the cwd repo (gitignored), and the HUD AP band reads it from there.
- Recommended: keep it in the cwd repo, add `target_repo`, and keep one active run per target by refusing `start` when another cwd repo's state already names that target as `on` or `paused`.
  - Wakes (`/autopilot on`) fire in the session cwd, so they find the state regardless of later pointer changes.
  - HUD unchanged; `ap-work-root` already prefers the state's clone path.
- Alternative: put the state in the target repo. It matches "one run per repo, best-effort", but a wake after a pointer change could no longer find its state, and the gitignore must exist in every target. Not recommended.

### Docs to update

- `repo/SKILL.md:28` and `:55`: remove `/autopilot` from the "still acts on the cwd repo" list and say it follows the pointer; keep the list for `/drive`, `/task stage|top|bottom|sweep`.
- `autopilot/SKILL.md`: a "Target repo" section (resolution, binding, rebind rule), Phase 1/3 using `$TARGET` instead of `git rev-parse --show-toplevel`, Phase 0 status lines, the state-file field list (`target_repo`).
- `_repos/README.md` consumers list; `dev/guidelines.md` Multi-repo bullet "Mutating work stays in the launch repo" (autopilot works in its own dispatch clone, so the rule holds: nothing is claimed or committed in the pointed clone itself).
- Release note (MINOR: backward-compatible behaviour for anyone without a pointer; users with a pointer see the change, so call it out).

### Open questions for the owner

- **Stale pointer risk.** The pointer is a per-profile file shared by every session in the profile, so another session's `/repo switch` can silently retarget a new `/autopilot on`. `/task stage` already refuses this on purpose ("a pointer set by another session must never redirect `/drive` or `/task new`").
  - Proposed mitigations: the always-printed target line (above), and binding at `start` so a running loop is never moved by someone else's switch.
  - Question: also refuse `start` when the pointer was set by a different session? Needs the writer's session id stored in the pointer file; not in scope unless the owner asks.
- **Should `/drive` and `/task stage|top|bottom|sweep` follow the pointer too?** d100000029 covers only `/autopilot`; this task changes nothing for the others. `/drive` on a bare `/task next` pick would otherwise disagree with `/autopilot` on the same switch.
- **Rebind on `on` when the pointer changed** (instead of the keep-binding default above).
- **State file location** (recommendation above).

## Acceptance criteria

- With a valid pointer to repo B and cwd repo A, `/autopilot on` creates the clone of B, the `pickable`/`top` calls read B's queue, and the first reply line names B with `source=pointer`.
- With no pointer, or a stale one, behaviour is exactly today's (target = cwd repo A, `source=cwd`); the stale note is printed once.
- `/autopilot status` shows `target: <repo>` in every state (on, paused, off) and the "pointer is now X" line when it differs from the bound repo.
- After `start`, a pointer change does not change the dispatch clone, the state file, the holds or the next wake; no prompt is shown at any point.
- `/repo switch <name>` and `/repo switch -` replies carry the autopilot target line.
- A second `start` for a target that another state already holds `on` or `paused` is refused with a message naming the owner state.
- Docs listed above are updated, and `repo/SKILL.md` no longer lists `/autopilot` under "acts on the cwd repo".

## Test plan (bats)

- `tests/autopilot_state.bats` (use `CCXP_ACTIVE_REPO_FILE`, `AUTOPILOT_STATE_FILE`, temp git repos with `dev/TODO`):
  - `target` prints the pointer repo with `source=pointer`; cwd repo with `source=cwd` when there is no pointer; cwd repo plus a stderr note when the pointer is stale.
  - `start` writes `target_repo`; a pointer change afterwards leaves `target_repo`, `clone-path` and `status` target unchanged, and `status` prints the "pointer is now" line.
  - `clone-path` for the target differs from the cwd repo's and is stable across calls.
  - `start` refuses a target already `on` in another state file; allows it when that state is `off`.
  - `pickable`/`top` against the pointed repo's queue return its tasks, not the cwd repo's.
- `tests/repos.bats`: the `/repo switch` and `switch -` output includes the autopilot target line; `repo/SKILL.md` text no longer lists `/autopilot` as cwd-only (a grep guard).
- Existing `autopilot_state.bats`, `repos.bats` and `todo_next` tests stay green (no-pointer behaviour unchanged).

## Queue position

- Staged at the back of `queue.md`, no `/task top`: it is a behaviour fix the owner wants soon, not an incident. Move it up at the next IPM if the owner is switching repos daily.
