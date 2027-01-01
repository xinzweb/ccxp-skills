---
name: autopilot
description: Use when the user explicitly asks to turn the unattended background /drive loop on or off, pause or resume it, or check its status — "/autopilot on", "/autopilot off", "/autopilot pause", "/autopilot resume", "/autopilot status", "/autopilot config"
argument-hint: "on | off | pause | resume | status | config [show | set <key> <value> | reset [<key>]]"
---

While `on`, keep running `/drive` one task after another, using `ScheduleWakeup` to survive without one long turn, until off. Nothing drivable → notify once, wait, try again. No standup/IPM/retro (that is `/ccxp`'s job). This skill owns the on/off/loop/pause bookkeeping, not selection or merging. Each cycle's `/drive` runs in a dispatched sub-agent, so context grows by one report per cycle.

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Argument

Exactly one of these (case-insensitive; `config` takes its own sub-arguments, nothing else is accepted). There is no duration argument and no resume token.

- `on` — start the loop, or (when already on) run the next cycle if one is due. Binds the active repo (target and binding: `binding.md`).
- `off` — stop the loop and remove the dispatch clone (one with work found nowhere else stays). Phase 0.1.
- `pause` / `resume` — stop dispatching but keep the clone and state / continue. Phase 0.1.
- `status` — read-only report. Phase 0.
- `config [show]` / `config set <key> <value>` / `config reset [<key>]` — view or change the settings in the config file. Phase 0.2. It reads and writes only that file: it never starts, stops, pauses or dispatches the loop and never calls `ScheduleWakeup`.

Anything else (including a leftover pre-redesign wake such as `/autopilot until <ISO> stuck=<n>` or `/autopilot 6h`): run Phase 0's report, say the command is not supported, and do nothing else. A state file from the old design (no `"schema": 2`) reads as `off`.

## Helper and files

All state arithmetic lives in `<skills-root>/autopilot/scripts/autopilot-state.sh` (unit-tested in `tests/autopilot_state.bats`); call it instead of editing JSON by hand. One command per call.

- **Data directory** `<profile>/ccxp-autopilot/<owner>--<repo>/` (keyed by the repo: its clones share it, no clone is written; legacy `dev/.autopilot-*`: `/migrate`):
- `state.json` (schema 2) — the loop's source of truth. Fields: `status` on|paused|off, `started_at`, `paused_at`, counters (`cycle_count`, `merged_count`, `stuck_count`, `waiting_count`, `*_today`), `last_outcome`/`last_task`/`last_stuck_reason`, `next_wake_at`, `busy_since`, `current_task` (the busy cycle's task id, informational; with parallel cycles both mirror the oldest running slot), `slots`, `dispatch_clone_paths`, `last_hold` (a guard or ramp wake, not a task), notify-once flags, `notices`. Also `cursors`, `visit_log` and `lap` (below), local to this machine (`cursors` and `visit_log` carried over `off`/`start`); the retired per-task list of an old file is dropped on its next write. There is **no skip list and nothing in any task file** that says why a task could not be finished: the queue order is the record of priority and the scanner (Phase 3) looks at every task once per lap.
- Scanner state: `cursors` (tier to the last task visited), `visit_log` (each task's last visit: `advanced`, `stalled` or `not-ready`, its reason, time and the readiness snapshot; a record to compare with, never a skip list) and `lap` (visited ids, progress). Commands: `next-visit [--urgent]`, `probe-decision`, `visit`, `lap-end`; the loop is in `parallel.md`.
- Hub pins (member repos only, opt-in; `task/hub.md`): with `AUTOPILOT_HUB_DIR` or a string `hub` (a hub clone path) in the config file, `next-visit` and `top` first take the hub's pins for this repo (`task/scripts/hub-pins.sh`: hub clone's `origin/<default>` `dev/HUB.md`, repo listed under `## Members`), in pin order, then the tier order. A pin is only a reorder: an in-flight, gated or closed task is passed over as always. No hub set, not a member, hub missing, no `HUB.md` or a read over 5 s (when `timeout` or `gtimeout` is installed): the local order, silently. `pickable` and `eligible` ignore the hub.
- `history.jsonl` (append-only) — one `{ts, outcome, merged, task}` line per `record` call (`task` is a task id or `""`; no free text, no secrets). Written by `record` itself (so nothing else logs a merge), a write failure is swallowed and never breaks `record`. It survives `off`/`start`. The state file also keeps `lifetime_started_at`, `lifetime_cycles` and `lifetime_merged`, which `start` carries over (a state from before they existed is seeded from its run counters), so `off` then `start` never resets the lifetime baseline.
- `autopilot-state.sh stats [--json]` — progress over the rolling last 24 h (merged, cycles, stuck, waiting, idle; `capped` ticks are not cycles) and the lifetime average per 24 h (`lifetime_merged / max(1, days since lifetime_started_at)`), with a trend (`up`/`down`/`flat`). The 24 h figures are exact when the log reaches back over the whole window, or when no cycle ran inside it; otherwise (`approx: true`) an estimate: the larger of the log and the state's calendar-day counters (HUD: `~`). The HUD's AP band shows it (`hud/README.md`).
- `config.json` (optional) — `{"daily_cycle_cap": 64, "daily_merge_cap": 64, "idle_retry_minutes": 32, "max_dop": 3, "reserved_slots": 2}`. Missing keys use these defaults. `max_dop` (3-16, default **3**): `/drive` cycles at once, `reserved_slots` (0-8, default 2) kept for urgent work. Opt-in quota steering (default off): see `parallel.md`.
- This skill must run in the main session: only it can `ScheduleWakeup` and receive `pause`/`off`.

## Workflow

### Phase 0: Status (read-only)

For `status` (and for an unsupported argument): run `autopilot-state.sh report` and relay it. Then add, derived live and never from a cache:

- **Done**: `autopilot-state.sh done` (journal files added since `started_at`, one bullet each; prints "- No tasks merged this run" when empty).
- **Needs your attention**: the `stalled:` lines of that report (each stalled visit with its reason and last probe time), plus an open PR stuck in a way no skill resolves; apply the filter in Important Notes.

No Slack post, no `ScheduleWakeup`: this phase never touches the loop.

### Phase 0.2: config

The helper validates and writes atomically (mode 600, other keys kept); never edit the JSON by hand.

- `config` / `config show`: `config-show [--json]`, read-only: effective value, `default` or `override`, range, file path.
- `config set <key> <value>`: `config-set`. Keys `daily_cycle_cap`, `daily_merge_cap` (1-1000), `idle_retry_minutes` (30-60), `max_dop` (3-16, default 3), `reserved_slots` (0-8, default 2), `quota_steer` (0-1), `quota_low_pct` (1-90, default 20), `quota_max_age_minutes` (1-120, default 10), `probe_recheck_hours` (1-168, default 24: how long an unchanged, stalled task is skipped before it is dispatched again); a non-negative integer. Exit 2 = refused, nothing written: relay the message. On success relay `config-show`.
- `config reset [<key>]`: `config-reset [<key>]` drops that override or all; unknown keys stay.
- Any other `config` form: show the usage, stop.

Touches neither the state file nor the schedule; a running loop reads the value at its next cap check or wake. No Slack post, no `ScheduleWakeup`.

### Phase 0.1: off / pause / resume

1. `ScheduleWakeup(stop: true)` first, always (for `off` and `pause`).
2. A sub-agent dispatched (mid-cycle: the cycle agents)? `SendMessage` each to commit and push WIP (no PR needed, `/drive` resumes from a pushed branch) and report; wait up to 2 minutes, then `TaskStop`. When they have reported (or been stopped), run `autopilot-state.sh busy off`.
3. `off`: first `ROOT=$(autopilot-state.sh target --path)`, then `autopilot-state.sh off` prints `off <clone-path>` (plus a `clone <path>` line per extra slot clone) and clears the binding. Capture the final report **before** removing the clone, from the clone's fresh `main`: `git -C <clone-path> pull -q`, then `AUTOPILOT_TARGET_ROOT=$ROOT AUTOPILOT_REPO_ROOT=<clone-path> autopilot-state.sh final-report > <tmp file>` (Phase 5). Then `bash <skills-root>/_worktree/only-here.sh remove-clone <clone-path> [<clone-path> ...]`: it moves to the Trash only a clone whose work all exists elsewhere. Post the saved report and every `kept <path>: <why>` line to the user (exit 10: a clone stayed; never remove it any other way). `noop` (already off, or nothing to pause): report the current state and stop.
4. `pause`: `autopilot-state.sh pause` (`noop` if not on: report the state); keep the clone and state; report.
5. `resume`: `autopilot-state.sh resume` prints `dispatch` (go to Phase 3 now) or `busy` (the interrupted cycle is still finishing: do nothing, its Phase 4 re-reads `on` and arms the next wake) or `noop` (not paused: report).

### Phase 1: on

Run `autopilot-state.sh start`:

- `started` — fresh run; go to Phase 3.
- `dispatch` — already on, a slot is free and the wake is due (the wake fired); go to Phase 3.
- `already-on` — a typed `on` before the next wake is due, or every slot is busy: report `already on, next cycle at <next_wake_at>` and stop. Never dispatch. A fired wake with every slot busy re-arms with `wake <seconds> "slots busy"` plus the `ScheduleWakeup`; a typed `on` arms nothing.
- `busy` — a previous run's cycle is still finishing: report it and do nothing; that cycle's Phase 4 arms the next wake. A re-armed wake is recorded first (`wake <seconds> busy`).
- `paused` — report "paused; use /autopilot resume" and stop.

### Phase 2: Cap check (at a dispatch)

Only when a cycle is about to be dispatched, never for a skipped visit (probes do not count toward `daily_cycle_cap`).

`autopilot-state.sh cap` prints `ok` or `capped:cycles|merges`. On `capped:*`: `autopilot-state.sh record capped`, send its notice kind if not `none` (Phase 4 Notify), then `ScheduleWakeup(<delay capped>, "/autopilot on")` and end the turn. The loop stays on, re-checks hourly and resumes after the daily rollover.

**Usage gate (RED, d100000201).** Before dispatching any cycle, urgent ones included, run `bash <skills-root>/agent-pairing/scripts/dop-gate.sh check`. Exit 10 with a message starting `RED:` (DOP 0, no override) means no dispatch (any other refusal, AMBER or the owner cap, counts the dispatcher's own jobs and does not stop an autopilot cycle): re-arm like `slots busy` (`wake <seconds> "usage RED"` plus the `ScheduleWakeup`) and end the turn; the loop stays on and tries again at the next wake. A running cycle is not stopped by this check.

### Phase 3: Walk the queue, run one cycle

**Dispatch clone** (once per run, one per slot; the same path keeps the same `claimant_id`). Read `dispatch_clone_path`; if `null` or missing, create it (full clone, never a worktree or shallow; a dirty or mid-rebase leftover: `bash <skills-root>/_worktree/only-here.sh remove-clone --aside <clone-path>`, report a `moved aside` line, and re-run) and record the path:

```bash
REPO_ROOT="$(bash <skills-root>/autopilot/scripts/autopilot-state.sh target --path)"
CLONE_PATH="$(bash <skills-root>/autopilot/scripts/autopilot-state.sh clone-path "$REPO_ROOT")"
[ -d "$CLONE_PATH" ] || git clone --recurse-submodules "$(git -C "$REPO_ROOT" remote get-url origin)" "$CLONE_PATH"
```

**The scanner.** Pull the clone (`git -C "$CLONE_PATH" checkout main -q && git -C "$CLONE_PATH" pull -q`), then run the loop in `<skills-root>/autopilot/parallel.md` ("The scanner loop"): `next-visit` names the next task of the lap, `drive/scripts/task-ready.sh` reads it (no claim, no write, no agent), `probe-decision` says `dispatch` or `skip <reason>`; a skip is recorded with `visit` and the next id follows in the same wake. Every task is revisited once per lap, a blocked one included. A lap with no progress ends `idle` (`idle_retry_minutes`): no spin.

Rules: nothing is written to a task file to say why a cycle could not finish it, and `queue.md` is never reordered by the loop. A task with open `depends_on` yields its first free open leaf (`todo-deps.sh leaf`; none free means it is passed over); an external `depends_on` entry (`person:`/`ext:` included) reads `NOT-READY` in the script, and an explicit `/drive` of that goal chases it (`drive/SKILL.md` Phase 6 step 1a); a `target-repo:` naming another repo is passed over by rule; `SUPERVISED`, `BLOCKED`, `needs manual` and `sign-off` are plain prose (d174). Task size is never a reason to stall.

**Dispatch** (`probe-decision` said `dispatch`, or an idle lap found `drift`): Phase 2, then `autopilot-state.sh busy on "$ID"`, then an `Agent` call (`subagent_type: general-purpose`, no `isolation`, `model` via `pick-model.sh`) whose prompt is `autopilot-state.sh dispatch-prompt "$CLONE_PATH" "$ID"` (self-contained; template `autopilot/dispatch-prompt.md`; an empty id means bare `/drive --auto-selected --no-isolate`). Big tasks: no size limit, the sub-agent splits into sub-tasks (give the original `depends_on: [<sub-ids>]`, `/task queue` each) and `/drive`s the first. Before the call, its ledger start line passes `--flags autopilot --agent general-purpose/$MODEL --class code` (HUD `running r<n>`). Never start a second cycle in one slot. A `/task sweep` park ask needs a human: the sub-agent reports it `STUCK`. Parallel or urgent: `parallel.md`.

Wait for the completion notification; don't poll. A failed dispatch or an unparseable report is **Stuck** ("dispatch failed or report unparseable"). An `off`/`pause` arriving during the wait takes priority (Phase 0.1).

### Phase 4: Classify, notify, reschedule

Once per finished cycle (`autopilot/parallel.md`). First re-read `autopilot-state.sh status`: not `on` means off/pause won while the cycle ran; run `busy off`, record nothing further and schedule nothing.

**Verify (first).** `autopilot-state.sh verify <file> > <verified-file>` (rules: `parallel.md`) rewrites an unconfirmed `MERGED:` line to `NEEDS-ATTENTION`, never `merged`.

Then run `autopilot-state.sh classify <verified-file>` (and `plan`, `attention` on it): it prints `<outcome> <merged-count> <task-id|-> <reason>` (exit 2 = unparseable, printed as a stuck line). `autopilot-state.sh delay <outcome>` gives the wake seconds. Outcomes:

- **progress**: merged or advanced, nothing stuck. Wake 60 s. It also marks the lap as having progressed.
- **waiting**: only `WAITING:` reported. Back-off 5, 10, 20, 30 min on `waiting_count`.
- **stuck**: errored, or nothing merged or advanced. Same ladder on `stuck_count`.
- **bottomed**: only unmarked `NEEDS-ATTENTION` (a claimed cycle that could not move). Wake 60 s; touches no counter or notice flag.
- **probed**: only `NEEDS-ATTENTION: T<id> — [probe] <reason>`: `/drive` stopped at its read-only first phase, no claim. Not a cycle: never counts toward `daily_cycle_cap`, wake 60 s.
- **idle**: nothing eligible (an idle lap). Retry every `idle_retry_minutes`.

**Visit (before `record`).** For the cycle's task (the id from `busy on`; none for a bare `/drive`): `autopilot-state.sh plan <verified-file> --fallback <id>` gives that id `advanced` or `stalled` (ignore other ids it names); run `task-ready.sh <id> --root "$CLONE_PATH"` once more (after a pull and the cycle's own claim release) and pass its `snapshot:` digest, quoted (`""` when empty): `autopilot-state.sh visit <id> advanced|stalled "<reason>" "$SNAP"`. A stalled visit is a record, never a skip list; no `/task queue ... bottom`, no `queue.md` edit, no housekeeping agent or PR. A report naming no task, an unparseable one and a failed dispatch are `stalled`.

Then `autopilot-state.sh record <outcome> <merged-count> <task-id> "<reason>"` with the `classify` fields (id `-`: pass `""`); it prints a notice kind or `none` and sets the next wake time. **Notify** each non-`none` kind: `autopilot-state.sh notify <kind> "<text>"`, one concise bullet list (`idle` names the stalled visits from `report` and says retries are silent; `resumed` says work is flowing; `stuck` names task and reason; `waiting` names the PR; `capped` names the cap). It never errors: never retry or escalate it.

Then `ScheduleWakeup(delaySeconds: <autopilot-state.sh delay <outcome>>, prompt: "/autopilot on", reason: "autopilot <outcome>")` and end the turn. Every wake carries the same prompt; the state file decides whether it dispatches (Phase 1).

**Never arm a wake without recording it.** Each `ScheduleWakeup` follows, in the same step, a state write: `record` (Phases 2 and 4), `hold <s> <reason>` (guard hold, ramp) or `wake <s> [reason]` (an idle or busy re-arm). Otherwise `next_wake_at` goes stale and the HUD reports a stall.

### Phase 5: Final report (on `off`)

After `autopilot-state.sh off` (and before the clone is removed, see Phase 0.1), run `autopilot-state.sh final-report` (with `AUTOPILOT_TARGET_ROOT=$ROOT AUTOPILOT_REPO_ROOT=<clone-path>`) and post its output unchanged (it also serves as the `off` notice text for `notify`). Append to "Needs your attention" any open PR stuck beyond what a skill resolves (not derivable from state). The template it prints:

```
Autopilot run: <elapsed> elapsed — stopped: user-requested

Done:
- Merged T<id> (<slug>) — PR #<n>
(one bullet per merged task this run, from the `done` journal scan; "- No tasks merged this run" if none)

Needs your attention:
- <stalled visits (from `visit_log`, with their last probe time), stuck tasks, PRs stuck beyond any skill>
(or "- Nothing outstanding")
```

Every `T<id>`/`PR #<n>` carries a short slug (bare id if it cannot be recovered).

## Important Notes

- **Needs-your-attention filter**: only items no skill can resolve unattended. Exclude tasks that only wait on open `depends_on` and an open PR with routine CI/review/rebase work (drained by the next `/drive` Phase 0). Include the stalled visits of `visit_log`, `last_outcome == "stuck"`, and tasks whose `status:` names a human-only condition.
- **Never loop inside one turn.** One cycle (per slot) is exactly one `ScheduleWakeup` boundary.
- **One run per repo, best-effort.** No lock beyond the state file's write lock, the busy marks and `next_wake_at`.
- **Idle is not a stop.** Going idle notifies once; retries are silent; new work (`/task queue`, `/task sweep`) is picked up on the next retry.

## Cross-references

- `/drive` — does the selection/implementation/merge work, one cycle per dispatch (`/drive T<id> --auto-selected --no-isolate`)
- `/slack send` — `notify` posts to `--channel dev`
- `/task` — `next --ids` and `sweep` plan feed `next-visit` and the `drift` check (`pickable`); `/pr address` — drains and merges PRs
- `hud/` — `AP on/off` band reads the data directory's `state.json` (`hud/scripts/hud-lib.sh`)
