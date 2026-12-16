---
status: Done
estimation: 2
depends_on: [T20261215-118117]
source: split of T20261215-188784 at its design (2026-12-15)
related: T20261215-188784
type: feature
description: autopilot-state.sh gains probe-decision with the probe_recheck_hours bound, the probed outcome from the [probe] mark, and the cap exemption
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261215-298278: Scanner: probe-decision, 24 h recheck, probed outcome, cap exemption

## TLDR

- **Type**: feature (a part of the T20261215-188784 design: see its sections "The scanner" and "Decisions" 3 and 5)
- **Problem**: the scanner has no rule for "the readiness script says READY but nothing readable moved since a stalled visit", no outcome for a `/drive` that stopped at its read-only first phase, and `record` would count such a stop as a cycle against `daily_cycle_cap`
- **Solution**: `probe-decision` (`dispatch` or `skip <reason>`, bounded by the new config key `probe_recheck_hours`), the `probed` outcome (`classify` reads the `[probe]` mark, `record` and `delay` and `stats` know it), `record progress` sets `lap.progress`
- **Compat**: additive; an old state file and an old report without the mark behave as today; the only visible changes to an existing command are `classify` reading a `[probe]` report as `probed` instead of `bottomed` (S2 is live, so this applies as soon as it merges; harmless for a loop that pipes the output into `record`: the stop stops counting as a cycle, wake 60 s; the installed skill text still writes a hold for it until S4) and `record progress` adding a `lap` object (accepted risk: the installed loop never calls `lap-end`, so the first S4 lap may read `continue` once; one extra lap)

## Problem

- Part of T20261215-188784 (autopilot as a scanner). The parent design names this part and its place in the order: this task is its row in the "Sub-tasks" table (S3b).
- Backward compatible by rule: an old state file with `holds` and `cursors` must still read, and nothing is renamed or removed that a caller types.
- Reproduction (verified on `main` at `eb4ad537`): a report `NEEDS-ATTENTION: T20260101-000001 — [probe] waits on an owner decision` goes through `autopilot-state.sh classify` as `bottomed 0 - only needs-attention tasks reported` (`autopilot/scripts/autopilot-state.sh:1427`), so a probe stop looks like a cycle that ended in a hold. `record bottomed` adds 1 to `cycles_today` (`:982-985`, `cycle=1` unless `capped`), so every probe would consume `daily_cycle_cap`. `record progress` does not touch `lap.progress` (`:997-1000`; only `visit advanced` does, `:1282`).

## Context

- Parent design: `T20261215-188784`, section "The scanner" (`probe-decision`, `record` learns `probed`, the cap) and Decisions 3 (revisit bound) and 5 (report mark); verified by reading it on `main` (PR #555).
- Built on S1 `drive/scripts/task-ready.sh` (its third output line is the `snapshot:` digest), S2 (`/drive` ends a read-only stop `NEEDS-ATTENTION: T<id> — [probe] <reason>`) and S3a (`visit_log`, `lap`, `visit`, `lap-end`, merged as PRs #563 to #565).
- Not in this task: the loop wiring and hold removal (S4 `T20261215-333055`), the HUD (S5 `T20261215-267511`: its `hud/scripts/hud-trend.sh` `ht-ap-series` counts every history line but `capped` as a cycle and `hud/scripts/hud-lib.sh` shows any other last outcome as running, so S5 must also skip `probed` there; noted in the S5 task file), `task-ready.sh`, the `/drive` skill. The new command and outcome are unused until S4; an installed loop keeps using today's commands.

## Solution

- `probe-decision <id> <verdict> <snapshot>` (read-only, prints one line):
  - `NOT-READY` prints `skip not-ready`; `READY` prints `dispatch`, unless the id's `visit_log` entry has verdict `stalled`, the same non-empty snapshot, and an `at` younger than `probe_recheck_hours`: then `skip unchanged since <at>: <last reason>`.
  - An older stall, a changed snapshot, an `advanced` or `not-ready` last visit, no entry, no state file and an empty snapshot all print `dispatch` (fail open: an unreadable change must never hide a task for long; the bound is the owner's decision 3).
  - `<snapshot>` is whitespace-stripped like `visit` stores it, so the two compare equal; an empty snapshot, on either side, is never "unchanged".
  - Age is `now - at`; a skip needs `0 <= age < probe_recheck_hours * 3600`. An age equal to the bound, a future `at` (clock skew) and an unparseable `at` dispatch (fail open).
  - A bad task id, any verdict other than `READY` or `NOT-READY` (exact case) or a wrong argument count is usage error 2; nothing is written.
- Config key `probe_recheck_hours`: default 24, range 1-168, added to `_ap_config_spec`, so `config-show`, `config-set` and `config-reset` handle it like the other keys.
- `classify` returns `probed 0 <id> <reason>` (the mark stripped) when the report has at least one `NEEDS-ATTENTION: T<id> — [probe] ...` line, every NEEDS-ATTENTION line that names a task id (the lines `classify` already counts) carries the mark (`[probe]`, lowercase, case-sensitive) at the start of its reason as `_ap_id_reason` splits it (id, then an optional `—` or `-`), and there is no counted MERGED or ADVANCED line (an empty or template `MERGED:` line and an `ADVANCED:` line without an id are ignored as today). With several marked lines the id and reason of the last one are reported (as `merged_id` keeps the last); the reason has the mark and any `; runs:` suffix stripped, and an empty one reads `probe stopped`. A report with a merge or an advance stays `progress` (Phase 0 of `/drive` may merge PRs before the stop), a STUCK or WAITING line keeps its present precedence, a NEEDS-ATTENTION line without the mark is `bottomed` as today.
- `record probed [merged] [task] [reason]`: the merged argument is forced to 0 (a probe merged nothing, so `lifetime_merged` and `merges_today` cannot move); logged to the history like any outcome; `cycle_count`, `cycles_today`, lifetime counters and `last_cycle_at` unchanged (the same `cycle=0` path as `capped`), the stuck and waiting counters and every notice flag left alone (like `bottomed`), `last_stuck_reason` cleared (as for `bottomed`), not progress, wake 60 s (`delay probed`).
- `record progress` also sets `lap.progress` true; when `lap` is absent it creates `{n: 1, started_at: <now>, visited: [], progress: true}` (the defaults `visit` uses), otherwise only the flag changes. No other outcome touches `lap`.
- `stats`: a `probed` line is not a cycle (the `cyc` filter excludes it like `capped`), and the JSON gains `probed_24h`; the text form is unchanged.
- Docs: the header usage text of `autopilot-state.sh` lists `probe-decision`, the `probed` outcome of `record` and `delay`, the `[probe]` rule of `classify`, the config key and the `stats` field. No `SKILL.md` wiring (S4).
- The cap needs no code: `cap` reads `cycles_today` (`:620`), which `record probed` never moves.

## Test plan

- [x] `tests/autopilot_state.bats`, new tests after the scanner block: the `probe-decision` table (NOT-READY, READY first time, READY unchanged under 24 h, unchanged over 24 h, changed snapshot, last visit `advanced`, empty snapshot, config bound, usage errors write nothing).
- [x] `classify` of the `[probe]` shapes (lone mark, mark with MERGED, with ADVANCED, mixed with an unmarked line, no mark), `record probed` (no counters, no notices, wake 60 s, history line), `record progress` sets `lap.progress`, `cap` unchanged after probed stops, `stats` ignores probed in `cycles_24h`, a no-progress lap goes idle through `lap-end` and `delay idle` is `idle_retry_minutes`, `config-show` lists the key, an old state file still reads.
- [x] Run bats one suite at a time with `</dev/null`, a timeout and `env -u CCXP_LEDGER_FILE -u CCXP_SESSION -u CCXP_HUD_CACHE_DIR CLAUDE_CONFIG_DIR=$(mktemp -d)`; fixtures from `mktemp -d`, `cd` into it and check `pwd`; never touch the owner profile state.

## Alternatives considered and rejected

- Dispatch every READY task each lap, no time bound: rejected by the parent (Decision 3), a task blocked on a chat decision leaves no readable change and would cost one agent run per lap; the 24 h bound caps it at one per day.
- Skip an unchanged `READY` forever until the snapshot moves: rejected by the parent, it fails when the cause is unreadable; hence `probe_recheck_hours`.
- A new `record` argument instead of a new outcome: rejected, `record <outcome>` is the one place that writes counters, history and the wake delay, and the history and `stats` already switch on the outcome word.
- Classify `probed` when any NEEDS-ATTENTION line carries the mark, mixed or not: rejected, an unmarked line means a claim happened (S2 rule: a stop after the claim has no mark and counts as a cycle), so a mixed report stays a cycle and cannot undercount the cap.
- Add `probed` to `visit`'s verdicts: rejected, `visit` records the scanner's view (`advanced`, `stalled`, `not-ready`); a `[probe]` stop is a `stalled` visit, as the parent says.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `autopilot/scripts/autopilot-state.sh` | 20-160 | header usage text (`record`, `delay`, `classify`, `stats`, config keys, the new command) |
| `autopilot/scripts/autopilot-state.sh` | 614-624 | `ap-cap`: counts `cycles_today`, no change |
| `autopilot/scripts/autopilot-state.sh` | 626-642 | `ap-delay`: gains `probed` (60) |
| `autopilot/scripts/autopilot-state.sh` | 926-970 | `ap-stats`: `cyc` filter and counts |
| `autopilot/scripts/autopilot-state.sh` | 973-1014 | `ap-record`: outcome list, `cycle`, `lap.progress` |
| `autopilot/scripts/autopilot-state.sh` | 1264-1285 | `ap-visit`: the `lap` object shape `record progress` mirrors |
| `autopilot/scripts/autopilot-state.sh` | 1380-1432 | `ap-classify`: the `[probe]` mark |
| `autopilot/scripts/autopilot-state.sh` | 1614-1617 | `_ap_config_spec`: the new key |
| `tests/autopilot_state.bats` | 2012-2307 | the scanner tests; new tests follow them |

## Done criteria

- [x] `probe-decision` and the 24 h bound: `tests/autopilot_state.bats:2314-2392` and `:2525-2540` (tests "probe-decision: ...").
- [x] `classify` reads the `[probe]` mark and `record probed` changes no counter: `tests/autopilot_state.bats:2394-2445` and `:2504-2524` (tests "classify: ... [probe] ..." and "record probed: ...").
- [x] Probes do not consume `daily_cycle_cap`: `tests/autopilot_state.bats:2447` ("cap: probed stops never consume daily_cycle_cap").
- [x] A no-progress lap idles for `idle_retry_minutes`: `tests/autopilot_state.bats:2480` ("lap walk: a lap of probes and stalls goes idle ...", with `delay idle`).
- [x] Old state files, old reports and existing commands behave as today: the 202 existing tests of `tests/autopilot_state.bats` stay green (223 in all) and `tests/autopilot_quota_steer.bats`, `tests/autopilot_binding.bats` pass; `tests/autopilot_state.bats:2494`.
- [x] `claude plugin validate .` shows zero warnings: command output at close (`Validation passed`, no warning lines).

## Closed (2026-12-15)

- Shipped in **PR #568** (claim PR #566, design PR #567): `probe-decision`, the `probe_recheck_hours` config key (1-168, default 24), the `probed` outcome (`classify`, `record`, `delay`, `stats`), `record progress` setting `lap.progress`, header usage text, 21 new tests in `tests/autopilot_state.bats` (223 in the suite, all green in CI).
- Met: every done criterion above; `claude plugin validate .` printed `Validation passed` with no warning lines; design-score 78.
- Review: the design PR took four independent rounds (anchors, edge rules, the HUD consumers); the implementation PR two: the first found an empty stored snapshot collapsing into the reason field and an unclamped hand-edited bound (both fixed, with tests), the second was a clean bill.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the one new info note is the jq-in-single-quotes style the file already uses (SC2016); `max_fn_lines` is `ap-classify` growing by 13 lines for the `[probe]` branch; `file_loc` grows because `probe-decision`, 21 tests and the header text live in two existing files. No new shellcheck warning (two old ones remain in code this task does not touch).
- Decisions made while implementing: a mixed report (a marked and an unmarked NEEDS-ATTENTION line) stays `bottomed` because an unmarked line means a claim happened; `record probed` ignores its merged argument; an empty snapshot, a future or unparseable visit time and an age at the bound all dispatch (fail open); a hand-edited `probe_recheck_hours` is clamped to 168 and read as decimal; `autopilot/SKILL.md` is untouched (the key is documented in the script header; adding it to the skill text dropped the skill-quality score below its ratchet, and the wiring is S4).
- Not in this task (by design): the loop wiring and hold removal (S4 `T20261215-333055`) and the HUD (S5 `T20261215-267511`). Follow-up noted in the S5 task file (PR #567): `hud/scripts/hud-trend.sh` counts every history line but `capped` as a cycle and `hud/scripts/hud-lib.sh` shows any other last outcome as running, so S5 must treat `probed` like `capped`. The new command and outcome are unused until S4; an installed loop that classifies a `[probe]` report now records `probed` (a 60 s wake, not a cycle) while the installed skill text still writes a hold for it, and its first `lap-end` after S4 may read `continue` once because `record progress` now sets `lap.progress`.
- Follow-up: none filed beyond the S5 note.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0, code-class (tests written first, 14 of the first 16 red)
- Verification (`ccxp-skills:verification-before-completion`): yes, via the pre-merge gate and fresh test runs (Phase 3.6 + 7.0 + /address-pr gate)
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, the review findings were fixed directly; low notes were answered in PR comments
