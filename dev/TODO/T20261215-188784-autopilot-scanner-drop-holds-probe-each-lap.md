---
status: Design
estimation: 8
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

## TLDR

- **Type**: feature (design, then a split; this task is the umbrella and closes when its sub-tasks ship)
- **Problem**: a hold list assumes nothing changed, and a claim kept after a blocked cycle is the same mistake kept in the task file
- **Solution**: a scanner (cursor, lap, a last-visit log, no skip list) that runs one read-only readiness script before every dispatch; `/drive` runs the same check before it claims, so only a task that can move is ever claimed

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

- [ ] No hold list and none of `hold-add`, `holds`, `release`, `holds-check`, `prune` or `hold-report`; the loop picks by tier, cursor and lap. Verified by: `tests/autopilot_state.bats` (S4: the commands are gone, `start` drops `holds`) and `autopilot/scripts/autopilot-state.sh` (no `.holds` reader left).
- [ ] A blocked task is probed read-only on its next lap and dispatched only when the probe says `READY`. Verified by: `tests/autopilot_state.bats` (S3: `next-visit`, `probe-decision`, the lap walk) and `tests/drive_task_ready.bats` (S1: verdict contract).
- [ ] `/drive` opens with a read-only readiness check and claims only after it passes; a task that cannot move ends `NEEDS-ATTENTION` with no claim and no claim PR; the scanner calls the same script. Verified by: `tests/drive.bats` and `tests/drive_claim_pr.bats` (S2), `drive/SKILL.md` Phase 1.
- [ ] A cycle that ends blocked after claiming releases its claim; no claim outlives its work. Verified by: `tests/drive_release_claim.bats` (S2, `drive/scripts/release-claim-pr.sh`).
- [ ] The HUD shows claimed and working separately. Verified by: `hud/pure.test.ts` and `tests/hud_data.bats` (S5).
- [ ] A no-progress lap idles for `idle_retry_minutes`; probes do not consume `daily_cycle_cap`. Verified by: `tests/autopilot_state.bats` (S3: `lap-end`, `record probed`, `cap`).
- [ ] A foreign-repo task is skipped by rule. Verified by: `tests/autopilot_state.bats` (S3: `next-visit` skips a foreign `target-repo`).
- [ ] The words "held by autopilot" no longer appear in skills, HUD, README or replies. Verified by: `grep -rn "held by autopilot"` over the tree returns nothing (S5, S4), and `tests/hud_help.bats`.
- [ ] The tests listed under item 9 pass; `claude plugin validate .` shows zero warnings. Verified by: `bats` per suite and the plugin validator at each sub-task's close.

## Related

- T20261124-989194 (journaled): the cursor and holds this task rewrites.
- T20261124-115593 (journaled): retired the visits counter.
- T20261102-296642 and T20261102-261809 (journaled): bottom-and-park and the dispatcher-only `/drive`, the earlier answers to the same "blocked task" problem.
- T20261215-206625: the upgrade, migration and deprecation process, for the old-holds compatibility decision.

## Context

- Today's pick (`ap-top`, `autopilot/scripts/autopilot-state.sh:1088`) walks tiers 1..4, rotates each tier by a cursor (the last task dispatched), and passes over every task in `.holds` (`_ap_exclude`, line 1042); `ap-pickable` (line 1139) does the same for the cheap read.
- Holds are created from a cycle report by `ap-hold-report` (line 800) and released by `ap-holds-check` (line 865), conditions in `_ap_hold_met` (line 846). `autopilot/SKILL.md` Phase 3 and 4 wire them in.
- `/drive` claims first (`drive/SKILL.md` Phase 1, `drive/scripts/claim-pr.sh`) and only then reads the design; a cycle that ends blocked leaves its claim until this clone's next `release-others`.
- What the read-only check can reuse (verified, all read-only): `todo-gated` and `todo-external` (`todo/scripts/_lib.sh`), `todo-claim-state` (`_lib.sh:181`), `todo-deps.sh external|leaf`, `task_claim.sh read|reclaimable`, `preflight.sh` (gate order and verdict style).
- The `target-repo:` frontmatter key already exists (`repo-conventions/scripts/lint_tasks.py:26`); no task in `dev/TODO` carries it today (verified by grep), so the foreign-repo skip is a rule with nothing to skip yet.

## Solution (settled 2026-12-15)

### The readiness script (S1)

- `drive/scripts/task-ready.sh <T-id> [--root <dir>]`, read-only: no claim, no write, no PR, no agent.
- Output, always three lines, so a caller needs no parser beyond `sed -n Np`:
  - line 1 `READY` or `NOT-READY`
  - line 2 `reason: <one line>`
  - line 3 `snapshot: <digest>`, the facts the verdict came from
- Exit: 0 `READY`, 1 `NOT-READY`, 2 usage, 3 no task file in `<root>/dev/TODO` (closed or parked: nothing to visit).
- Checks, first failure wins, then `READY`:
  - a live peer claim (`todo-claim-state` says `peer:*`): `NOT-READY claimed by a live session`
  - a typed or prose `Blocked by` wait (`todo-gated`): `NOT-READY waits on a person or outside party`
  - an external `depends_on` entry: `pr:<n>` and `run:<id>` entries are read through `gh` (PR closed, run completed: met, not blocking); any other entry (`human`, `person:`, `ext:`, `owner-decision`) is `NOT-READY waits on <entry>`
  - an open task-id `depends_on`: `NOT-READY depends on T<a> (first free leaf T<b>)`; the scanner substitutes the leaf (`todo-deps.sh leaf`), as `top` does today
  - otherwise `READY` with `free`, `mine`, `reclaimable stale claim` or `work in flight on branch <b>` as the reason
- A fact the script cannot read (no network, `gh` failure) never blocks: that condition counts as met and the snapshot records the token `unread`, so the verdict fails open and `/drive`'s own first phase re-checks (the same rule `preflight.sh` uses for the freeze probe).
- The foreign `target-repo` rule is NOT in the script: an explicit `/drive` of a task whose code lands in another repo takes the cross-repo route (`drive/SKILL.md` Phase 1.5), so the script must say `READY`; only the scanner skips it (S3).
- Snapshot digest: sha256 over the task file bytes, each dependency id with in-`dev/TODO` yes/no, each `pr:`/`run:` state, the claimant, and the heads of remote branches `t<digits>*` (`git ls-remote` through `_gh/git.sh`, one call). Anything in it moving changes the digest.
- What it cannot read stays with `/drive`'s own first phase (S2): the design text, an owner decision written in prose, the guardrail (a) to (h) cases.

### `/drive` readiness phase and claim (S2)

- New Phase 1 step before preflight's `go` is acted on and before any status write: run `task-ready.sh`, then read the design and the guardrail cases, all read-only.
  - `NOT-READY`, or a guardrail stop, under `--auto-selected`: end `NEEDS-ATTENTION: T<id> — [probe] <reason>` with no claim, no claim PR, no status flip.
  - A human-typed `/drive T<id>` on a blocked goal keeps Phase 6 step 1a (check, push in-repo work, draft, ask) and claims only when there is real work to push.
- The `[probe]` prefix is the report mark (decision 5): `autopilot-state.sh classify` reads it as outcome `probed`.
- `drive/scripts/release-claim-pr.sh <id>`, new, the inverse of `claim-pr.sh`: branch `t<id>-release`, `task_claim.sh release <id> <status the file had before the claim>`, commit; the caller pushes and drives that docs-only PR through `/address-pr` (pure-status tier).
  - Run at the end of any cycle that ends `NEEDS-ATTENTION`, `STUCK` or `WAITING` after claiming, unless a branch or open PR for the task is in flight (then the claim stays: work is progressing).
  - Never forces a live claim of another session (same rule as `claim-pr.sh`).

### The scanner (S3 script, S4 skill wiring)

- State, additive (an old file with `holds` and `cursors` still reads; `start` deletes `holds`):
  - `visits`: `{ "<T-id>": {at, verdict, reason, snapshot} }`, verdict `ready|not-ready|advanced|blocked`; the last-visit log, a record and never a skip list; pruned of ids that left `dev/TODO`
  - `lap`: `{n, started_at, visited: [ids], progress: bool}`
  - `cursors`: kept, now the last task visited per tier
- Commands (all in `autopilot-state.sh`, unit-tested):
  - `next-visit [root] [--urgent]`: the next id to visit this lap: tier order 1..4 (`--urgent`: 1 and 2), each tier rotated to start after its cursor, minus ids in `lap.visited`, in-flight ids and tasks whose `target-repo` names another repo; hub pins first, as today; open dependencies yield their first free leaf. Empty means the lap is complete.
  - `probe-decision <id> <verdict> <snapshot>`: prints `dispatch` or `skip <reason>`. `NOT-READY` is `skip`. `READY` is `dispatch`, unless the last visit was `blocked` with the same snapshot and is younger than `probe_recheck_hours` (default 24, config key): then `skip unchanged since <time>: <last reason>`. An older block is re-dispatched even if nothing readable moved (a decision made in chat leaves no file change; `/drive`'s read-only first phase settles it and counts as a probe).
  - `visit <id> <verdict> "<reason>" <snapshot>`: write the visit, add to `lap.visited`, move the tier cursor.
  - `lap-end`: prints `idle` when the lap had no `progress`, else `continue`; clears `visited`, bumps `n`.
- `record` learns outcome `probed` (from the `[probe]` mark): no `cycle_count`, `cycles_today` or lifetime change (like `capped`), not progress, wake 60 s. `record progress` sets `lap.progress`. `record` also writes the visit verdict from the outcome (progress: `advanced`; bottomed, stuck, waiting: `blocked`; probed: `not-ready`).
- Loop (S4, `autopilot/SKILL.md` Phase 3), per wake: `next-visit`, `task-ready.sh`, `probe-decision`; `skip`: `visit` and take the next id in the same wake (cheap, no agent); `dispatch`: the cap check, then the existing dispatch. Empty `next-visit`: `lap-end`; `idle` records `idle` (wake `idle_retry_minutes`), `continue` starts the next lap at once.
- The cap: `cap` counts `cycles_today`, so probes and `probed` stops never consume `daily_cycle_cap`.
- Removal (S4): `hold-add`, `holds`, `release`, `holds-check`, `prune`, `hold-report`, the held-tasks list of `final-report` (it lists blocked visits and their last probe time instead), and every "hold" word of `SKILL.md`, `parallel.md` and `dispatch-prompt.md`.

### HUD and wording (S5)

- `working` = busy slots in the state file (`slots`, fresh under 3 h); `claimed` = tasks whose `claimed_by` belongs to this machine's clones (`hud/scripts/hud-data.sh` already derives claim counts for the queue cell).
- `apholds` goes: `hud/model.ts` (lines 1737-1743 and the queue type at 215), `hud/scripts/hud-data.sh`, `hud/scripts/hud-lib.sh`, `types/index.d.ts`, `hud/README.md`, `hud/HELP.md`, `hud/pure.test.ts`, `tests/hud_*.bats`. The AUTOPILOT progress row shows `working N, claimed M`, and may show `N blocked, last probed <age>` read from `visits`; never "held".

## Alternatives considered and rejected

- Keep holds, shorten their `until`: still assumes nothing changed between releases and keeps a hidden per-machine list; the owner's complaint.
- A task-file marker for "blocked, probed at X": `/drive` already records what it needs in the task file; a marker is a write per visit, a PR per visit, and the owner said no file change.
- A probe agent per visit: costs a model run for facts a script can read; the script plus `/drive`'s own read-only first phase covers it (owner: no separate probe agent).
- Probe-and-claim in the scanner, `/drive` only on claimed tasks (owner's first proposal): breaks interactive `/drive T<id>` and dispatcher jobs; the shared readiness check before the claim gives the same invariant for every caller.
- Skip a probe `NOT-READY` forever until the snapshot moves: fails when the cause is unreadable (chat decision); hence `probe_recheck_hours`.
- A `/migrate` unit for old holds: see decision 6.

## Test plan

- [ ] S1 unit: `tests/drive_task_ready.bats`, a fixture repo from `mktemp -d` per case: each check (peer claim, typed wait, external entry, open dependency, free, in-flight branch, unreadable fact), the three-line contract and exit codes, snapshot stable on a re-run and changed by each input.
- [ ] S2 unit: `tests/drive.bats`, `tests/drive_claim_pr.bats`, `tests/drive_release_claim.bats`: a blocked task makes no claim commit and no branch; a claimed cycle that ends blocked produces the release commit with the prior status and leaves a task with a pushed branch alone.
- [ ] S3 unit: `tests/autopilot_state.bats`: cursor wrap and lap detection, `probe-decision` rules and the 24 h bound, `probed` not counted in the cap, a no-progress lap goes idle, foreign repo skipped, an old state with `holds` and `cursors` reads and `start` drops `holds`.
- [ ] S5 unit: `hud/pure.test.ts` and `tests/hud_data.bats`: claimed and working shown separately, no `apholds` anywhere.
- [ ] Local gates per sub-task: `bats` one suite at a time with `</dev/null`, `claude plugin validate .` with zero warnings, and the independent review of each PR.
- [ ] Post-merge, by the owner: none needed before `/plugin` update; the loop on this machine keeps the installed version until then.

## Decisions (this task's own record, per owner decision d85)

1. **d152 is superseded for the autopilot.** New wording: the dispatcher skips a task only by rule (a foreign `target-repo`, an open `depends_on` it resolves to a leaf, a gate, a live peer claim) or when the readiness script says `NOT-READY`; the script's one-line reason, kept in the last-visit record, is the record. No hold, no task-file marker. The owner's global log is theirs to change; nothing was written to it.
2. **d156 stands**: the cursor stays; it loses its hold-skipping half.
3. **Revisit bound**: an unchanged `NOT-READY`/blocked task is dispatched again after `probe_recheck_hours` (24) so an unreadable change cannot hide it for long; the owner may set it in the config file.
4. **Foreign repo**: skipped in `next-visit` only, never in the readiness script, so an explicit `/drive` keeps the cross-repo route. No task in this queue carries `target-repo` today, so no list to move; who moves one later (d98) stays the owner's call and is not filed here.
5. **Report mark**: a `/drive` that stops at its first phase ends `NEEDS-ATTENTION: T<id> — [probe] <reason>`; a stop after the claim (guardrail case found mid-run) has no `[probe]` mark and counts as a cycle.
6. **Old holds**: dropped silently by `start`, no `/migrate` unit. `holds` is a local cache of derived facts, not owner data: nothing is lost that the owner would act on, and the new reader ignores it either way. The removed subcommands are internal helper commands called only by `autopilot/SKILL.md`, not skill, alias or verb names, so no deprecation row (`upgrades.md` sections 1 and 3 cover names the owner types); the plugin ships helper and skill text together.
7. **Claim release**: a small release PR at the end of a blocked cycle, only when no branch or PR for the task is in flight.
8. **Compatibility order**: S1 to S3 add commands and state without removing any; the loop keeps working on the old text until S4 switches the skill over and removes the hold commands; S5 is independent of S3 after the state shape exists.

## Sub-tasks

| Id | Scope | Est | Depends on |
|---|---|---|---|
| S1 | `drive/scripts/task-ready.sh` and its verdict contract, `tests/drive_task_ready.bats` | 2 | none |
| S2 | `/drive` readiness phase before the claim, `[probe]` mark, `release-claim-pr.sh`, drive and claim bats, `drive/SKILL.md` | 2 | S1 |
| S3 | scanner commands in `autopilot-state.sh`: `visits`, `lap`, `next-visit`, `probe-decision`, `visit`, `lap-end`, `record probed`, `classify` mark, tests | 2 | S1 |
| S4 | autopilot skill wiring, remove the hold surface, `final-report`, `dispatch-prompt.md`, `parallel.md`, silent drop of `holds` | 2 | S2, S3 |
| S5 | HUD claimed and working, drop `apholds` and "held by autopilot", README, HELP, tests | 2 | S3 |

- Filed after this design merges (ids in the Closed section); each is staged in this order right before this task in `queue.md`, and this task gets `depends_on` on all five.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `autopilot/scripts/autopilot-state.sh` | 800-897, 946-990, 1022-1150 | hold-report, holds-check, record, tier cursor, `top`, `pickable` |
| `autopilot/SKILL.md` | Phase 3, 4, 5 | pick, hold-report, final report wording |
| `autopilot/dispatch-prompt.md` | "Stopping" | "the dispatcher holds the task" |
| `drive/SKILL.md` | Phase 1, 6 step 1a | claim order, chase behaviour |
| `drive/scripts/claim-pr.sh`, `drive/scripts/preflight.sh` | all | claim mechanics, gate verdict style |
| `todo/scripts/_lib.sh` | 35-60, 181-215 | `todo-gated`, `todo-claim-state` |
| `hud/model.ts` | 215, 1737-1743 | `apholds` and the AUTOPILOT progress row |
