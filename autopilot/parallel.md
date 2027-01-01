# Autopilot: parallel cycles and reserved slots

Loaded by `autopilot/SKILL.md` Phase 3, which sends the per-wake loop and the parallel slots here. `max_dop` is 3-16 (default 3) and `reserved_slots` (0-8, default 2, at most `max_dop` minus 1) are kept for urgent tier 1 or tier 2 work (d154, d157).

- Routine picks fill at most `max_dop` minus `reserved_slots`: `autopilot-state.sh routine-free` prints how many more routine cycles may start (0 = none); `slots --summary` prints `routine 8 of 10, reserved 2, busy 3, routine-free 5, free 7`. With the default (one routine slot) the loop is single-cycle for routine work and the rest of this file applies only to urgent work.
- Urgent work (a new task, one moved up with `/task queue <id> top`, a CI-failure response) takes the lowest free slot number up to `max_dop` with `busy on <id> --slot <N> --urgent`, even when `routine-free` is 0 while `free` (in `slots --summary`) is above 0. An urgent cycle never counts against `routine-free`. Only urgent work belongs in the reserved slots: visit it with `autopilot-state.sh next-visit --urgent`, which considers only tier 1 and tier 2 tasks (`tier:` frontmatter, default 3).
- A `max_dop` below 3 in the config file reads as 3 (`config-show` and `report` print a notice); `config set max_dop 2` is refused.

## The scanner loop (every wake, every free slot)

The queue is walked like a scanner (parent design `T20261215-188784`): a cursor per tier, one lap, a last-visit record, no skip list. State commands run from the owner's repo, `$CLONE_PATH` is the freshly pulled dispatch clone. Per free slot, in this order:

1. `ID=$(autopilot-state.sh next-visit "$CLONE_PATH")` (`--urgent` for a reserved slot). It prints the next task of this lap: hub pins first, then tiers 1 to 4, each in queue order from its cursor (wrapping), leaving out ids already visited this lap, in flight in a busy slot, or whose `target-repo:` names another repo; a task with open dependencies yields its first free open leaf. Empty means the lap is complete: step 5 (a reserved slot's empty `--urgent` walk is only "no urgent work": skip that slot and end the turn, never call `lap-end`). An exit 3 (no `queue.md`, a clone caught mid-checkout) is an error: go to step 5's unreadable-queue line.
2. `bash <skills-root>/drive/scripts/task-ready.sh "$ID" --root "$CLONE_PATH"` (read-only, no agent) prints `READY` or `NOT-READY`, `reason: <line>` and `snapshot: <digest>`. Exit 3 (no task file) counts as `NOT-READY` with its reason and an empty snapshot. Quote the snapshot in every later call (`"$SNAP"`): an empty one is passed as `""`, never dropped.
3. `autopilot-state.sh probe-decision "$ID" <READY|NOT-READY> "$SNAP"` prints one line:
   - `skip not-ready`: `autopilot-state.sh visit "$ID" not-ready "<reason line>" "$SNAP"`, then step 1 again in the same wake (cheap, no agent).
   - `skip unchanged since <time>: <last reason>` (`READY`, but the last cycle stalled on this very snapshot less than `probe_recheck_hours` ago): `visit "$ID" stalled "<that text>" "$SNAP" --unchanged` (the stall keeps its time, so the recheck bound counts from the last cycle), then step 1 again.
   - `dispatch`: the cap check (Phase 2), the machine guard below, `busy on "$ID" --slot <N>` (exit 3 = already in another slot: step 1 again), then the `Agent` call.
4. A finished cycle is visited in Phase 4 (`plan` verdict, a fresh `task-ready.sh "$ID" --root "$CLONE_PATH"` snapshot after `git -C "$CLONE_PATH" pull -q`, `visit`, `record`). A `WAITING` or stuck cycle is a stalled visit too: it is retried when the snapshot moves or after `probe_recheck_hours`. Probes never count toward `daily_cycle_cap`; only dispatched cycles do, and a `[probe]` stop is recorded as `probed`, not as a cycle.
5. Empty `next-visit`: `autopilot-state.sh lap-end`.
   - `busy` (exit 1, a cycle is still running): record nothing and end the turn; the running cycle's Phase 4 re-arms the wake.
   - Any other failure (the queue could not be read), also a `next-visit` exit 3: no cycle will re-arm the wake, so run `autopilot-state.sh wake 600 "queue unreadable"` and `ScheduleWakeup(600, "/autopilot on")`, then end the turn.
   - `open <id>` (exit 1): the lap is not complete after all; step 1 again.
   - `continue`: the lap made progress (a merge or an advance); the next lap starts now, step 1.
   - `idle`: nothing moved this lap. Run `autopilot-state.sh pickable "$CLONE_PATH"`: `drift` (`todo-sweep.sh plan` has mechanical findings) dispatches one bare `/drive --auto-selected --no-isolate` (an empty `$ID`; a sweep that merges nothing ends `idle` and waits out its back-off); `pick` or `none` records `record idle` and waits `idle_retry_minutes` (Phase 4), so the loop cannot spin.

The dispatch step of that loop for several slots:

For each free routine slot in turn, all in the same reply (one `Agent` call per slot, issued together so they run side by side):

1. Slots beyond the first running cycle need the machine guard: `autopilot-state.sh guard` prints `ok` or `hold <reason>` (free memory under 20 % of the total, or 1-minute load per CPU over 1.5, or a probe that cannot be read). On `hold`: dispatch no more slots this wake, tell the user why (`slot <N> not started: <reason>`), run `autopilot-state.sh hold 300 "<reason>"` and end with the Phase 4 `ScheduleWakeup(300, ...)` (`hold` has recorded that wake) unless a cycle is about to be dispatched. **One extra slot per wake**: after starting a slot beyond the first, stop filling; if slots are still free, run `autopilot-state.sh hold 120 ramp` and `ScheduleWakeup(120, "/autopilot on")`, so the next guard read includes the new cycle's load (record `hold` with the same seconds you schedule; `ScheduleWakeup` rounds to the minute and `start` accepts a wake up to 59 s early, so the ramp does not stall one wake). The guard never delays slot 1 with nothing running.
2. Take `ID` from the scanner loop above (`next-visit`, `task-ready.sh`, `probe-decision`), never the same task in two slots (`next-visit` leaves in-flight ids out). An empty id (the lap is complete) means no extra cycle: skip this and every later slot, and when other cycles are still running record nothing (no `record idle`, which would free a running slot): just end the turn, the running cycles' Phase 4 re-arms the wake. If instead you re-arm an idle wait yourself (slots busy, nothing to dispatch), run `autopilot-state.sh wake <seconds> "idle, slots busy"` before the `ScheduleWakeup`: never arm a wake without recording it.
3. `autopilot-state.sh busy on "$ID" --slot <N>` (exit 3 = the task is already in another slot: skip it), then `MODEL=$(bash <skills-root>/agent-pairing/scripts/pick-model.sh autopilot)`, then `ledger.sh start <n> "autopilot cycle s<N>" --flags autopilot --agent general-purpose/$MODEL --class code`, then the `Agent` call (`model: $MODEL`) for `/drive T<id> --auto-selected --no-isolate` (an explicit id, so no two cycles auto-pick the same task) with that slot's `$CLONE_PATH` in the prompt (create the clone first, as Phase 3 does for slot 1, with the Notes command below).

The cycles are independent: each has its own clone, claim, ledger row and report. Counters, daily caps (`cap` counts running cycles, so parallel dispatch cannot overshoot the cycle cap; the merge cap can be exceeded by at most `max_dop` - 1 merges) and the wake timer stay global.

## Notes

- Slot clones: `clone-path <repo-root> --slot <N>` (slot 1 unchanged, slot N appends `-s<N>`), recorded with `set-clone <N> <path>`; `off` prints every clone to remove.
- Lowering `max_dop` never stops a running cycle: the extra slots finish and are not refilled.
- State: `slots` = `{"<n>": {task, since}}`; `busy_since`/`current_task` mirror the oldest running slot; a mark older than 3 h is a crashed cycle.
- Finish: `busy off --slot <N>` and `record <outcome> <merged> <task> "<reason>" --slot <N>` free that slot only (default slot 1); with several cycles finishing close together handle one completely (verify, classify, `visit`, `record`) before the next: state writes are locked. The wake timer is one global value, the latest write wins and free slots wait for it. A `ScheduleWakeup` from a finishing cycle is harmless while others run: the state decides whether a wake dispatches.
- `next-visit` leaves out tasks in flight in another slot; `pickable` (the `drift` check of an idle lap) ignores them too, and `drift` only counts while no slot is running a cycle. `lap-end` waits for every slot to be free.
- Slot numbers are 1 to `max_dop`; a free slot is a number up to `max_dop` that `autopilot-state.sh slots` does not list.

## Quota steering (opt-in)

- Off by default (`config set quota_steer 1` turns it on). The configured `max_dop` is never rewritten; `autopilot-state.sh effective-dop [--json]` prints the effective value, and `status --long`, `report`, `slots --summary` and the HUD AP cell show it while it differs.
- Input: the HUD's `rate-limits.json` (`hud/scripts/hud-rate-cache.sh read`), only when younger than `quota_max_age_minutes` (10); absent or stale changes nothing.
- Decision per window (5h and 7d, the tighter wins): the burn rate so far projected over the time left. A window that would not run out before its reset changes nothing, however little is left. One that would: at or below `quota_low_pct` (20) left it is the floor (`reserved_slots` + 1, new routine dispatch paused, `routine-free` 0, running cycles finish); up to twice that it is reduced to half of `max_dop` (never under the floor).
- Caveats: running cycles cannot be shrunk; the quota is shared by every session of the account, so the cache can lag another session's burn; urgent work in the reserved slots is not paused.

## Verify before record (T20261218-257146)

- `autopilot-state.sh verify <report> [--clone <dir>]` (default clone: the dispatch clone) runs `agent-pairing/scripts/verify-delivery.sh --expect-merged` on each `MERGED:` line: the PR must be merged with its commit on `origin/main`, and no claim PR of the task may be left open.
- A failed check becomes `NEEDS-ATTENTION: T<id> — delivery check failed: <why>`; an unverifiable one (no PR named, `gh` or origin unreadable) becomes `… delivery not verified: <why>`. Neither is ever `merged`, so `ap-record`, `ap-cap` and `merged_count` count only verified merges, and the visit is stalled.
- An `ADVANCED:` line is kept unless a claim PR of its task is still open (an unreadable `gh` keeps it). Other lines pass through unchanged. Report text is never executed or echoed in a reason.
- Feed the output of `verify` to `classify`, `plan` and `attention`.
