---
status: Design
estimation: 1
source: owner request 2026-12-15 (this conversation); supersedes the holds half of T20261124-989194
related: T20261124-989194, T20261124-115593, T20261102-296642, T20261102-261809, T20261215-206625
type: feature
description: autopilot walks the queue like a scanner (a cursor, no hold list), revisits every task once per lap with a read-only readiness check shared with /drive, and a task is claimed only when it can move
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261215-188784: Autopilot as a scanner: drop holds, revisit every task once per lap with a read-only probe

## Problem

- **Type**: feature (design first; the designer settles details at `/iterate` and may split it)
- Owner's words, verbatim (2026-12-15):
  > AP will like a scanner, just keep scanning the queue.md from the last working position, instead of always start from the top?
  >
  > we don't need to change the task file, as part of the /drive, the task file is already updated. and cursor is good enough. I do want you to revisit a task if that has been visited in the last full cycle of scanning, since those external conditions can be different, and hence the tasks needs to be reevaluated, instead of kept skipping, assuming nothing actually changed.
  >
  > for the tasks doesn't belong to us, why in our queue? the tasks should be migrated.
  >
  > A read-only probe to check if anything changes for a given task would be a good idea, that will skip the heavy /drive cycle.
  >
  > again, I don't need to see "held by autopilot", since AP doesn't really HOLD anythings.
  >
  > here is the thing, then for the "probe" it is more like a "probe and claim", and then "drive" is only going to work on the task which is already claimed, is that a better design?
  >
  > why claim a task, but don't work on it?
- What exists today (T20261124-989194, journaled 2026-11-24; owner decisions d152 and d156)
  - `autopilot/scripts/autopilot-state.sh` keeps a per-tier cursor: `top` picks in the highest tier with a free task, the last-dispatched task of a tier comes last (`autopilot/SKILL.md`, "Tier cursors").
  - It also keeps a local list of holds in `<profile>/ccxp-autopilot/<owner>--<repo>/state.json`: `hold-add`, `holds`, `release`, `holds-check`, `prune`; kinds `waiting|needs-human|stalled`; release conditions `until`, `run:`, `pr:`, `file-changed`, `task-left-todo`.
  - `hold-report` turns a `NEEDS-ATTENTION`, `STUCK` or `WAITING` cycle into a hold (`SKILL.md` Phase 4); about 21 tasks sit on the list at the time of filing, mostly waiting on owner decisions, the work session or a live session.
- Why holds are the wrong tool (the owner's complaints)
  - They assume nothing changed: only an `until` time or a task-file edit releases one, but external conditions (a PR merged, a run finished, a decision made in chat) change without any file change, so a task is skipped long after it could move.
  - They are invisible to everyone but one machine and need manual re-holding.
  - "held by autopilot" is a misleading word: the autopilot holds nothing. It appears in `hud/model.ts` (the AUTOPILOT row, `N held by autopilot`), `hud/README.md`, `hud/HELP.md`, `hud/pure.test.ts` and `types/index.d.ts` (the `apholds` count also flows through `hud/scripts/hud-data.sh` and `hud/scripts/hud-lib.sh`); the skill text says "held tasks" and "holds" instead. The state script's `holds`, `hold-add`, `release` and the `final-report` held-tasks list carry the same idea.
- Observed problem (2026-12-15): the HUD showed 7 claimed tasks but only 1 working, because cycles that ended blocked left their claims behind; three were released by hand afterwards. A claim that nobody is working is the same "assume nothing changed" mistake as a hold, kept in the task file.
- Filing note: the facts above were re-read on `main`; the HUD queue cell does not show the hold count, the AUTOPILOT details row does (`apholds`), so the wording change lands there.

## Design direction (owner chose; details at `/iterate`)

- **1. The cursor alone.**
  - No hold list and no task-file marker. The one thing kept per task is the scanner's own last-visit record in the local autopilot state (task id, last verdict, time, and the snapshot the `NOT-READY` verdict was derived from, for example the blockers and PR or run states read), because "unchanged" needs something to compare with; it is a visit log, not a skip list, and never makes the picker pass over a task. Within the highest tier the loop walks `queue.md` order from the last working position and wraps at the end of the tier: one wrap is a lap.
  - `/drive` already records a block in the task file, so the task file needs no marker.
- **2. Every task is revisited once per lap**, including one that was visited and found blocked in the previous lap.
- **3. Every scanner visit starts with a read-only probe, not a `/drive` cycle** (a first visit and a revisit of a task whose last result was blocked alike; the readiness check of item 3b is the probe).
  - A script answers the machine-checkable conditions: `depends_on` tasks that left `dev/TODO`, external `depends_on` entries with PR or run conditions (legacy `Blocked by` still read), claim state, related PR and run state.
  - The script prints one verdict, `READY` (the task can move: dispatch) or `NOT-READY` plus one reason line (for a task whose last result was blocked: nothing relevant moved since that result). One vocabulary, no agent.
  - What the script cannot read is left to `/drive`'s own read-only first phase (item 3b), which stops before claiming; there is no separate probe agent.
  - A probe never claims, never writes and never opens a PR. Only `READY` dispatches the real `/drive` cycle, whose own first phase (item 3b) re-checks and then claims.
- **3b. Readiness check before claim, shared by `/drive` and the scanner** (owner's later words, quoted above; the owner answered "add it" to the proposal below, 2026-12-15).
  - First proposal (owner): the scanner's visit is "probe and claim", and `/drive` works only on a task already claimed. Refined to the shape below, which keeps `/drive` usable on its own:
  - `/drive` gets a read-only readiness check as its first phase: design, blockers, `depends_on`, open owner decisions already written in the task, claim state, related PR and run state.
    - The claim (and its claim PR, the commit point) happens only after the check passes.
    - A task that cannot move ends `NEEDS-ATTENTION` with no claim and no claim PR.
    - This covers every caller: interactive `/drive T<id>`, autopilot cycles and dispatcher jobs.
    - An explicit `/drive` the owner types on a blocked goal keeps today's chase behaviour (`drive/SKILL.md` Phase 6 step 1a: check, push in-repo work, draft, end `NEEDS-ATTENTION`) and claims only when there is real work to push.
  - A script form of the same check (shared code, for example a `task-ready.sh` or probe helper) is what the scanner calls on every visit, without starting an agent.
    - Only when it passes does the scanner dispatch a full `/drive` cycle.
    - Conditions the script cannot read are left to `/drive`'s own read-only first phase, which stops before claiming.
    - Probe says unchanged or blocked: no claim, no PR.
  - Claim-only-while-working invariant: a claim exists only while a PR, a branch or a session is actually progressing the task. A cycle that ends blocked after claiming (for example an open owner decision found only mid-run) releases its claim at the end of that cycle.
  - The HUD shows claimed and working separately.
- **4. A lap in which every visit ended blocked and unchanged makes the loop idle** for the usual `idle_retry_minutes` before the next lap, so it cannot spin.
- **5. Probes do not count toward `daily_cycle_cap`**; only real `/drive` cycles do. A `/drive` that stops at its read-only first phase with `NEEDS-ATTENTION` (no claim) counts as a probe, not a cycle, and as a blocked, unchanged visit for the idle-lap rule of item 4; the designer pins how the report marks it.
- **6. Tasks whose target repo is not this repo do not belong in this queue.**
  - The picker skips a task whose `target-repo` is foreign by rule, not by hold.
  - Moving them out (`/task migrate`) is separate work and the owner's call: sessions on this account write nothing in the repos of another organization (owner decision d98), so who moves them is not settled here. File that as related work when the designer confirms the list.
- **7. Wording.**
  - Remove "held by autopilot" from the skill text, the HUD text, the README and replies.
  - The HUD shows claimed and working separately (3b): "working" means a claimed task with a running cycle (a busy slot in the autopilot state, or a live session), "claimed" is every claim; the designer settles the data source.
  - The HUD loses the hold count (`apholds`), or shows blocked-and-probed counts without the word "held".
  - The whole hold surface of `autopilot-state.sh` goes away: `hold-add`, `holds`, `release`, `holds-check`, `prune` and `hold-report` (Phase 4 of `autopilot/SKILL.md` stops creating holds), or becomes "blocked, last probed <time>" read from the last-visit record; the final report's held-tasks list follows.
  - Wording also lives in `autopilot/dispatch-prompt.md` ("the dispatcher holds the task"), which every cycle reads.
- **8. Compatibility.** Existing holds in `state.json` are ignored and dropped on upgrade. The designer decides whether that needs a `/migrate` unit (`migrate/SKILL.md`) or a silent drop is enough, and checks T20261215-206625 (the upgrade, migration and deprecation process) for the rule.
- **9. Tests and docs.**
  - Tests in `tests/autopilot_state.bats`: cursor wrap, lap detection, probe `READY` and `NOT-READY`, probe not counted in the cap, a no-progress lap goes idle, foreign-repo skip.
  - Tests in the drive and claim bats (`tests/` files for `drive/scripts/claim-pr.sh` and the claim flow): a blocked task ends `NEEDS-ATTENTION` with no claim and no claim PR; an owner-typed `/drive` on a blocked goal claims only when there is real work to push; a cycle that ends blocked after claiming releases its claim.
  - Test for the HUD showing claimed and working separately (`hud/pure.test.ts`).
  - Docs in `autopilot/SKILL.md`, `autopilot/dispatch-prompt.md`, `autopilot/parallel.md`, `drive/SKILL.md` (the new first phase and the claim after it) and `hud/README.md` (plus `hud/HELP.md` and the HUD tests that quote the old wording).

## Supersedes (decision record)

- Per owner decision d85, the owner's chat decisions for this task live here, not in the global decision log.
- d152 ("the dispatcher never skips or holds an eligible task on its own judgment; any hold is a recorded hold with a reason and a release condition") is superseded for the autopilot by this task: there are no holds, and the dispatcher skips a task only by rule (a foreign target repo, an open `depends_on`, a gate) or after the probe says `NOT-READY`; the probe's one-line reason is the record. The designer words the replacement and states it in the task's Closed section when it ships.
- d156 (retire the visits counter, cursor replaces bottoming) stands; the cursor stays and loses its hold-skipping half.

## Estimation and split

- Filed at `estimation: 1` as always; the designer re-sizes at `/iterate`.
- Likely sub-tasks: (a) the shared readiness check and its script form (verdict contract), (a2) "reorder /drive: readiness check before claim" (`drive/SKILL.md` Phase order, `drive/scripts/claim-pr.sh`, tests in the drive and claim bats, docs in `drive/SKILL.md`), release on a blocked end, (b) scanner and lap logic with the idle rule and the cap exemption, (c) HUD and wording (including `autopilot/dispatch-prompt.md`), claimed versus working, (d) docs and the upgrade path for old holds.

## Done criteria

- No hold list and none of `hold-add`, `holds`, `release`, `holds-check`, `prune` or `hold-report`; the loop picks by tier, cursor and lap.
- A blocked task is probed read-only on its next lap and dispatched only when the probe says `READY`.
- `/drive` opens with a read-only readiness check and claims only after it passes; a task that cannot move ends `NEEDS-ATTENTION` with no claim and no claim PR; the scanner calls the same check as a script before dispatching.
- A cycle that ends blocked after claiming releases its claim; no claim outlives its work.
- The HUD shows claimed and working separately.
- A no-progress lap idles for `idle_retry_minutes`; probes do not consume `daily_cycle_cap`.
- A foreign-repo task is skipped by rule.
- The words "held by autopilot" no longer appear in skills, HUD, README or replies.
- The tests listed under item 9 pass; `claude plugin validate .` shows zero warnings.

## Related

- T20261124-989194 (journaled): the cursor and holds this task rewrites.
- T20261124-115593 (journaled): retired the visits counter.
- T20261102-296642 and T20261102-261809 (journaled): bottom-and-park and the dispatcher-only `/drive`, the earlier answers to the same "blocked task" problem.
- T20261215-206625: the upgrade, migration and deprecation process, for the old-holds compatibility decision.
