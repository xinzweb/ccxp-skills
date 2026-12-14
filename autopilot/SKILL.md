---
name: autopilot
description: Use when the user explicitly asks to turn the unattended background /drive loop on or off, pause or resume it, or check its status — "/autopilot on", "/autopilot off", "/autopilot pause", "/autopilot resume", "/autopilot status", "/autopilot config"
argument-hint: "on | off | pause | resume | status | config [show | set <key> <value> | reset [<key>]]"
---

While `on`, keep running `/drive` one task after another, using `ScheduleWakeup` to survive without one long turn, until `/autopilot off`. Nothing drivable → notify once, wait, try again. No standup/IPM/retro (that is `/ccxp`'s job). This skill owns the on/off/loop/pause bookkeeping, not selection, implementation or merging. Each cycle's `/drive` runs in a dispatched sub-agent, so context grows by one report per cycle.

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Argument

Exactly one of these (case-insensitive; `config` takes its own sub-arguments, nothing else is accepted). There is no duration argument and no resume token.

- `on` — start the loop, or (when already on) run the next cycle if one is due. Binds the active repo (target and binding: `binding.md`).
- `off` — stop the loop and remove the dispatch clone. Phase 0.1.
- `pause` / `resume` — stop dispatching but keep the clone and state / continue. Phase 0.1.
- `status` — read-only report. Phase 0.
- `config [show]` / `config set <key> <value>` / `config reset [<key>]` — view or change the settings in the config file. Phase 0.2. It reads and writes only that file: it never starts, stops, pauses or dispatches the loop and never calls `ScheduleWakeup`.

Anything else (including a leftover pre-redesign wake such as `/autopilot until <ISO> stuck=<n>` or `/autopilot 6h`): run Phase 0's report, say the command is not supported, and do nothing else. A state file from the old design (no `"schema": 2`) reads as `off`.

## Helper and files

All state arithmetic lives in `<skills-root>/autopilot/scripts/autopilot-state.sh` (unit-tested in `tests/autopilot_state.bats`); call it instead of editing JSON by hand. One command per call.

- **Data directory** `<profile>/ccxp-autopilot/<owner>--<repo>/` (keyed by the repo: its clones share it, no clone is written; legacy `dev/.autopilot-*`: `/migrate`):
- `state.json` (schema 2) — the loop's source of truth. Fields: `status` on|paused|off, `started_at`, `paused_at`, counters (`cycle_count`, `merged_count`, `stuck_count`, `waiting_count`, `*_today`), `last_outcome`/`last_task`/`last_stuck_reason`, `next_wake_at`, `busy_since`, `current_task` (the busy cycle's task id, informational; with parallel cycles both mirror the oldest running slot), `slots`, `dispatch_clone_paths`, `last_hold`, notify-once flags, `notices`. Also `holds` and `cursors` (below), local to this machine and carried over `off`/`start`. There is **no skip list and nothing in any task file** that says why a task could not be finished: the queue order is the record of priority (Phase 3).
- Holds (state `holds`, kept over `off`/`start`): `hold-add <T-id> waiting|needs-human|stalled <condition> "<reason>"`, `holds`, `release <T-id>`, `holds-check`. Condition: `until <time>`, `run:<id>`, `pr:<n>`, `file-changed <path>`, `task-left-todo <T-id>`; no hold without both (d152).
- Tier cursors (state `cursors`): `top` picks in the highest tier (`tier:` 1-4, default 3) with a free, not-held task, the last-dispatched task of a tier last; `top --urgent`: tiers 1-2.
- Hub pins (member repos only, opt-in; `todo/hub.md`): with `AUTOPILOT_HUB_DIR` or a string `hub` (a hub clone path) in the config file, `top` first takes the hub's pins for this repo (`todo/scripts/hub-pins.sh`: hub clone's `origin/<default>` `dev/HUB.md`, repo listed under `## Members`), in pin order, then its tier order. A pin is only a reorder: a held, in-flight, claimed, gated or closed task is passed over as always. No hub set, not a member, hub missing, no `HUB.md` or a read over 5 s (when `timeout` or `gtimeout` is installed): today's order, silently. `pickable` and `eligible` ignore the hub.
- `history.jsonl` (append-only) — one `{ts, outcome, merged, task}` line per `record` call (`task` is a task id or `""`; no free text, no secrets). Written by `record` itself (so nothing else logs a merge), a write failure is swallowed and never breaks `record`. It survives `off`/`start`. The state file also keeps `lifetime_started_at`, `lifetime_cycles` and `lifetime_merged`, which `start` carries over (a state from before they existed is seeded from its run counters), so `off` then `start` never resets the lifetime baseline.
- `autopilot-state.sh stats [--json]` — progress over the rolling last 24 h (merged, cycles, stuck, waiting, idle; `capped` ticks are not cycles) and the lifetime average per 24 h (`lifetime_merged / max(1, days since lifetime_started_at)`), with a trend (`up`/`down`/`flat`). The 24 h figures are exact when the log reaches back over the whole window, or when no cycle ran inside it; otherwise (`approx: true`) an estimate: the larger of the log and the state's calendar-day counters (HUD: `~`). The HUD's AP band shows it (`hud/README.md`).
- `config.json` (optional) — `{"daily_cycle_cap": 64, "daily_merge_cap": 64, "idle_retry_minutes": 32, "max_dop": 3, "reserved_slots": 2}`. Missing keys use these defaults. `max_dop` (3-16, default **3**): `/drive` cycles at once, `reserved_slots` (0-8, default 2) kept for urgent work. Opt-in quota steering (default off): see `parallel.md`.
- This skill must run in the main session: only it can `ScheduleWakeup` and receive `pause`/`off`.

## Workflow

### Phase 0: Status (read-only)

For `status` (and for an unsupported argument): run `autopilot-state.sh report` and relay it. Then add, derived live and never from a cache:

- **Done**: `autopilot-state.sh done` (journal files added since `started_at`, one bullet each; prints "- No tasks merged this run" when empty).
- **Needs your attention**: `autopilot-state.sh holds` (each held task with its kind, reason and release condition), plus an open PR stuck in a way no skill resolves; apply the filter in Important Notes.

No Slack post, no `ScheduleWakeup`: this phase never touches the loop.

### Phase 0.2: config

The helper validates and writes atomically (mode 600, other keys kept); never edit the JSON by hand.

- `config` / `config show`: `config-show [--json]`, read-only: effective value, `default` or `override`, range, file path.
- `config set <key> <value>`: `config-set`. Keys `daily_cycle_cap`, `daily_merge_cap` (1-1000), `idle_retry_minutes` (30-60), `max_dop` (3-16, default 3), `reserved_slots` (0-8, default 2), `quota_steer` (0-1), `quota_low_pct` (1-90, default 20), `quota_max_age_minutes` (1-120, default 10); a non-negative integer. Exit 2 = refused, nothing written: relay the message. On success relay `config-show`.
- `config reset [<key>]`: `config-reset [<key>]` drops that override or all; unknown keys stay.
- Any other `config` form: show the usage, stop.

Touches neither the state file nor the schedule; a running loop reads the value at its next cap check or wake. No Slack post, no `ScheduleWakeup`.

### Phase 0.1: off / pause / resume

1. `ScheduleWakeup(stop: true)` first, always (for `off` and `pause`).
2. A sub-agent dispatched (mid-cycle: the cycle agents)? `SendMessage` each to commit and push WIP (no PR needed, `/drive` resumes from a pushed branch) and report; wait up to 2 minutes, then `TaskStop`. When they have reported (or been stopped), run `autopilot-state.sh busy off`.
3. `off`: first `ROOT=$(autopilot-state.sh target --path)`, then `autopilot-state.sh off` prints `off <clone-path>` (plus a `clone <path>` line per extra slot clone) and clears the binding. Capture the final report **before** removing the clone, from the clone's fresh `main`: `git -C <clone-path> pull -q`, then `AUTOPILOT_TARGET_ROOT=$ROOT AUTOPILOT_REPO_ROOT=<clone-path> autopilot-state.sh final-report > <tmp file>` (Phase 5). Then remove each clone directory with `rm -rf` of the literal path (they are under `/tmp`, which the rm-guard hook allows) and post the saved report to the user. `noop` (already off, or nothing to pause): report the current state and stop.
4. `pause`: `autopilot-state.sh pause` (`noop` if not on: report the state); keep the clone and state; report.
5. `resume`: `autopilot-state.sh resume` prints `dispatch` (go to Phase 2, the cap check, then one cycle now) or `busy` (the interrupted cycle is still finishing: do nothing, its Phase 4 re-reads `on` and arms the next wake) or `noop` (not paused: report).

### Phase 1: on

Run `autopilot-state.sh start`:

- `started` — fresh run; go to Phase 2.
- `dispatch` — already on, a slot is free and the wake is due (the wake fired); go to Phase 2.
- `already-on` — a typed `on` before the next wake is due, or every slot is busy: report `already on, next cycle at <next_wake_at>` and stop. Never dispatch. A fired wake with every slot busy re-arms with `wake <seconds> "slots busy"` plus the `ScheduleWakeup`; a typed `on` arms nothing.
- `busy` — a previous run's cycle is still finishing: report it and do nothing; that cycle's Phase 4 arms the next wake. A re-armed wake is recorded first (`wake <seconds> busy`).
- `paused` — report "paused; use /autopilot resume" and stop.

### Phase 2: Cap check

`autopilot-state.sh cap` prints `ok` or `capped:cycles|merges`. On `capped:*`: `autopilot-state.sh record capped`, send its notice kind if not `none` (Phase 4 Notify), then `ScheduleWakeup(<delay capped>, "/autopilot on")` and end the turn. The loop stays on; it re-checks hourly and resumes after the daily rollover.

### Phase 3: Run one cycle

**Dispatch clone** (once per run, one per slot; the same path keeps the same `claimant_id`). Read `dispatch_clone_path`; if `null` or missing, create it (full clone, never a worktree or shallow; a dirty or mid-rebase leftover: remove it and re-run) and record the path:

```bash
REPO_ROOT="$(bash <skills-root>/autopilot/scripts/autopilot-state.sh target --path)"
CLONE_PATH="$(bash <skills-root>/autopilot/scripts/autopilot-state.sh clone-path "$REPO_ROOT")"
[ -d "$CLONE_PATH" ] || git clone --recurse-submodules "$(git -C "$REPO_ROOT" remote get-url origin)" "$CLONE_PATH"
```

**No pick in the dispatcher** (no queue walk, no skip list; priority is the queue and task files stay clean). `git -C "$CLONE_PATH" checkout main -q && git -C "$CLONE_PATH" pull -q`, then `autopilot-state.sh holds-check "$CLONE_PATH"` (releases met holds), `autopilot-state.sh prune "$CLONE_PATH"` (drops holds of tasks that left `dev/TODO`) and `autopilot-state.sh pickable "$CLONE_PATH"` (cheap read, no agent):

- `pick`: a task `/drive` may take. Dispatch.
- `drift`: nothing pickable but `todo-sweep.sh plan` has mechanical findings; `/drive`'s own sweep fixes them. Dispatch (a drift dispatch that merges nothing ends `idle`/`stuck` and waits out its back-off).
- `none`: queue empty, or every task gated or held. Phase 4 `idle`, no dispatch.

Rules: nothing is written to a task file to say why a cycle could not finish it, and `queue.md` is never reordered by the loop. A cycle ending `NEEDS-ATTENTION`, `STUCK` or `WAITING` gets a recorded **hold** (Phase 4), passed over by `top` and `pickable` until `holds-check` releases it. A task with open `depends_on` yields its first free open leaf (`todo-deps.sh leaf`; none free means it is passed over, the goal keeps its status); an external `depends_on` entry (or a legacy `needs:` list; `todo-deps.sh external` names them) or typed `Blocked by person:`/`ext:` wait is skipped by the picker, and an explicit `/drive` of that goal chases it (`drive/SKILL.md` Phase 6 step 1a: check, push in-repo work, draft, end `NEEDS-ATTENTION` with the ask, never send or act for the owner); `SUPERVISED`, `BLOCKED`, `needs manual` and `sign-off` are plain prose (d174). Task size is never a reason to stall.

**Dispatch** with `ID=$(autopilot-state.sh top "$CLONE_PATH")` (tiers, cursor and holds decide; an empty id on a `drift` pickable means bare `/drive --auto-selected --no-isolate`), after `autopilot-state.sh busy on "$ID"`: an `Agent` call (`subagent_type: general-purpose`, no `isolation`) whose prompt is `autopilot-state.sh dispatch-prompt "$CLONE_PATH" "$ID"` (self-contained: `cd` rule, eligibility guardrail (a)-(h), big-task rule, report format; template `autopilot/dispatch-prompt.md`). Big tasks: no size limit, the sub-agent splits into sub-tasks (give the original `depends_on: [<sub-ids>]`, `/task stage` each) and `/drive`s the first. Note the `agentId`; its ledger start line passes `--flags autopilot` (HUD `running r<n>`). Never start a second cycle while one is busy. A `/task sweep` park ask needs a human: the sub-agent reports it `STUCK`. Parallel or urgent: `<skills-root>/autopilot/parallel.md`.

Wait for the completion notification; don't poll. A failed dispatch or an unparseable report is **Stuck** ("dispatch failed or report unparseable"). An `off`/`pause` arriving during the wait takes priority (Phase 0.1).

### Phase 4: Classify, notify, reschedule

Once per finished cycle (`autopilot/parallel.md`). First re-read `autopilot-state.sh status`: not `on` means off/pause won while the cycle ran; run `busy off`, record nothing further and schedule nothing.

Write the sub-agent's final message to a temp file and run `autopilot-state.sh classify <file>`: it prints `<outcome> <merged-count> <task-id|-> <reason>` (exit 2 = unparseable, printed as a stuck line). `autopilot-state.sh delay <outcome>` gives the wake seconds. Outcomes:

- **progress**: merged or advanced, nothing stuck. Wake 60 s.
- **waiting**: only `WAITING:` reported. Back-off 5, 10, 20, 30 min on `waiting_count`.
- **stuck**: errored, or nothing merged or advanced. Same ladder on `stuck_count`.
- **bottomed**: only `NEEDS-ATTENTION` (the cycle ends in a hold). Wake 60 s; touches no counter or notice flag.
- **idle**: nothing eligible. Retry every `idle_retry_minutes`.

**Holds (before `record`).** From the owner's repo, not `$CLONE_PATH`: `autopilot-state.sh hold-report <file> --fallback <id from busy on> --repo "$CLONE_PATH"` prints `held <id> <kind>` per hold or `skip <id>` (a run of stuck cycles, likely an outage). `NEEDS-ATTENTION` gives `needs-human` (released when the task file changes, else after 24 h), `STUCK` gives `stalled` (2 h), `WAITING` gives `waiting` on the `busy on` task (1 h). An advanced task gets no hold; a report naming no task, an unparseable report and a failed dispatch hold nothing. No `/task bottom`, no `queue.md` edit, no housekeeping agent or PR; `autopilot-state.sh holds` lists holds, `release <id>` frees one, and the held task's claim stays until this clone's next claim runs `release-others`.

Then `autopilot-state.sh record <outcome> <merged-count> <task-id> "<reason>"` with the `classify` fields (id `-`: pass `""`); it prints a notice kind or `none` and sets the next wake time. **Notify** each non-`none` kind: `autopilot-state.sh notify <kind> "<text>"`, one concise bullet list (`idle` names the held tasks from `holds` and says retries are silent; `resumed` says work is flowing; `stuck` names task and reason; `waiting` names the PR; `capped` names the cap). It never errors: never retry or escalate it.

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
- <held tasks (from `holds`), stuck tasks, PRs stuck beyond any skill>
(or "- Nothing outstanding")
```

Every `T<id>`/`PR #<n>` carries a short slug (bare id if it cannot be recovered).

## Important Notes

- **Needs-your-attention filter**: only items no skill can resolve unattended. Exclude tasks that only wait on open `depends_on` and an open PR with routine CI/review/rebase work (drained by the next `/drive` Phase 0). Include `holds` entries (`needs-human` and `stalled`), `last_outcome == "stuck"`, and tasks whose `status:` names a human-only condition.
- **Never loop inside one turn.** One cycle (per slot) is exactly one `ScheduleWakeup` boundary.
- **One run per repo, best-effort.** No lock beyond the state file's write lock, the busy marks and `next_wake_at`.
- **Idle is not a stop.** Going idle notifies once; retries are silent; new work (`/task stage`, `/task sweep`) is picked up on the next retry.

## Cross-references

- `/drive` — does the selection/implementation/merge work, one cycle per dispatch (`/drive T<id> --auto-selected --no-isolate`)
- `/slack` — `notify` posts to `--channel dev`
- `/task` — `next --skip-gated` and `sweep` plan feed `pickable`; `/address-pr` — drains and merges PRs
- `hud/` — `AP on/off` band reads the data directory's `state.json` (`hud/scripts/hud-lib.sh`)
