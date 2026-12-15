---
status: Open
estimation: 1
source: owner request 2026-12-15 (this conversation); supersedes the holds half of T20261124-989194
related: T20261124-989194, T20261124-115593, T20261102-296642, T20261102-261809, T20261215-206625
type: feature
description: autopilot walks the queue like a scanner (a cursor, no hold list), revisits every task once per lap, and a blocked task is revisited with a read-only probe instead of a /drive cycle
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
- What exists today (T20261124-989194, journaled 2026-11-24; owner decisions d152 and d156)
  - `autopilot/scripts/autopilot-state.sh` keeps a per-tier cursor: `top` picks in the highest tier with a free task, the last-dispatched task of a tier comes last (`autopilot/SKILL.md`, "Tier cursors").
  - It also keeps a local list of holds in `<profile>/ccxp-autopilot/<owner>--<repo>/state.json`: `hold-add`, `holds`, `release`, `holds-check`, `prune`; kinds `waiting|needs-human|stalled`; release conditions `until`, `run:`, `pr:`, `file-changed`, `task-left-todo`.
  - `hold-report` turns a `NEEDS-ATTENTION`, `STUCK` or `WAITING` cycle into a hold (`SKILL.md` Phase 4); about 21 tasks sit on the list at the time of filing, mostly waiting on owner decisions, the work session or a live session.
- Why holds are the wrong tool (the owner's complaints)
  - They assume nothing changed: only an `until` time or a task-file edit releases one, but external conditions (a PR merged, a run finished, a decision made in chat) change without any file change, so a task is skipped long after it could move.
  - They are invisible to everyone but one machine and need manual re-holding.
  - "held by autopilot" is a misleading word: the autopilot holds nothing. It appears in `hud/model.ts` (the AUTOPILOT row, `N held by autopilot`), `hud/README.md`, `hud/HELP.md`, `hud/pure.test.ts` and the skill text. The state script's `holds`, `hold-add`, `release` and the `final-report` held-tasks list carry the same idea.
- Filing note: the facts above were re-read on `main`; the HUD queue cell does not show the hold count, the AUTOPILOT details row does (`apholds`), so the wording change lands there.

## Design direction (owner chose; details at `/iterate`)

- **1. The cursor alone.**
  - No hold list. Within the highest tier the loop walks `queue.md` order from the last working position and wraps at the end of the tier: one wrap is a lap.
  - No task-file marker: `/drive` already records a block in the task file.
- **2. Every task is revisited once per lap**, including one that was visited and found blocked in the previous lap.
- **3. A revisit of a task whose last result was blocked is a read-only probe, not a `/drive` cycle.**
  - A script answers the machine-checkable conditions: `depends_on` tasks that left `dev/TODO`, `Blocked by` entries with PR or run conditions, claim state, related PR and run state.
  - What a script cannot answer goes to a small read-only agent that replies `CHANGED` or `UNCHANGED` plus one line.
  - A probe never claims, never writes and never opens a PR. Only `CHANGED` dispatches the real `/drive` cycle.
- **4. A lap in which every visit ended blocked and unchanged makes the loop idle** for the usual `idle_retry_minutes` before the next lap, so it cannot spin.
- **5. Probes do not count toward `daily_cycle_cap`**; only real `/drive` cycles do.
- **6. Tasks whose target repo is not this repo do not belong in this queue.**
  - The picker skips a task whose `target-repo` is foreign by rule, not by hold.
  - Moving them out (`/task migrate`) is separate work and the owner's call: sessions on this account write nothing in the repos of another organization (owner decision d98), so who moves them is not settled here. File that as related work when the designer confirms the list.
- **7. Wording.**
  - Remove "held by autopilot" from the skill text, the HUD text, the README and replies.
  - The HUD loses the hold count (`apholds`), or shows blocked-and-probed counts without the word "held".
  - `autopilot-state.sh holds`, `hold-add` and `release` go away, or become "blocked, last probed <time>"; the final report's held-tasks list follows.
- **8. Compatibility.** Existing holds in `state.json` are ignored and dropped on upgrade. The designer decides whether that needs a `/migrate` unit (`migrate/SKILL.md`) or a silent drop is enough, and checks T20261215-206625 (the upgrade, migration and deprecation process) for the rule.
- **9. Tests and docs.**
  - Tests in `tests/autopilot_state.bats`: cursor wrap, lap detection, probe CHANGED and UNCHANGED, probe not counted in the cap, a no-progress lap goes idle, foreign-repo skip.
  - Docs in `autopilot/SKILL.md`, `autopilot/parallel.md` and `hud/README.md` (plus `hud/HELP.md` and the HUD tests that quote the old wording).

## Supersedes (decision record)

- Per owner decision d85, the owner's chat decisions for this task live here, not in the global decision log.
- d152 ("the dispatcher never skips or holds an eligible task on its own judgment; any hold is a recorded hold with a reason and a release condition") is superseded for the autopilot by this task: there are no holds, and the dispatcher skips a task only by rule (a foreign target repo, an open `depends_on`, a gate) or after a probe says `UNCHANGED`; the probe's one-line answer is the recorded reason. The designer words the replacement and states it in the task's Closed section when it ships.
- d156 (retire the visits counter, cursor replaces bottoming) stands; the cursor stays and loses its hold-skipping half.

## Estimation and split

- Filed at `estimation: 1` as always; the designer re-sizes at `/iterate`.
- Likely sub-tasks: (a) the probe script and agent contract, (b) scanner and lap logic with the idle rule and the cap exemption, (c) HUD and wording, (d) docs and the upgrade path for old holds.

## Done criteria

- No hold list, no `hold-add`, `release` or `holds-check`; the loop picks by tier, cursor and lap.
- A blocked task is probed read-only on its next lap and dispatched only on `CHANGED`.
- A no-progress lap idles for `idle_retry_minutes`; probes do not consume `daily_cycle_cap`.
- A foreign-repo task is skipped by rule.
- The words "held by autopilot" no longer appear in skills, HUD, README or replies.
- Tests listed under item 9 pass; `claude plugin validate .` shows zero warnings.

## Related

- T20261124-989194 (journaled): the cursor and holds this task rewrites.
- T20261124-115593 (journaled): retired the visits counter.
- T20261102-296642 and T20261102-261809 (journaled): bottom-and-park and the dispatcher-only `/drive`, the earlier answers to the same "blocked task" problem.
- T20261215-206625: the upgrade, migration and deprecation process, for the old-holds compatibility decision.
