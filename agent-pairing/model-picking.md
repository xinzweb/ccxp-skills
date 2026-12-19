# Token throttling and model picking

Decisions d256, d257, d258 (owner): fable is never used; a fork does not inherit the model of its parent, the work picks it; the dispatcher always runs on opus and the usage MODE only limits how many jobs run at once. Goal: enough tokens to last to the next reset (the 5-hour DAY window or the 7-day WEEK window).

## Modes (`scripts/usage-mode.sh`)

- `bash <plugin-dir>/agent-pairing/scripts/usage-mode.sh [--explain | --json] [--no-write]` prints `GREEN`, `AMBER` or `RED`; `--explain` adds the DOP and one line per window; `--json` feeds the HUD; `--display` prints the word with its traffic-light dot (`🟢 GREEN`, `🟡 AMBER`, `🔴 RED`) for people, the default stays the bare word that scripts and hooks parse. Read-only except its own hysteresis state file; no live window or no data means GREEN (fail open).
- GREEN: no new cap. AMBER: 2 jobs at a time. RED: 1 job at a time. Jobs = Agent calls and `claude --bg` launches together; further requests are queued and announced, a SendMessage resume of a running job is always allowed.
- Enforcement: `hooks/dop-hook.sh` (PreToolUse on `Agent`, gates only numbered dispatches `#<n> ...`) and `job-launch.sh` (exit 4) call `scripts/dop-gate.sh`, which counts the running rows of the dispatcher's ledger (not autopilot rows, not `(reserved)` rows, not the job being launched). Refusals read `AMBER: 2 jobs at a time, queued` and `RED: one job at a time, queued`.
- The persona reads the mode at each user turn and on every job result and announces a CHANGE once in one line (`mode now 🟡 AMBER: 2 jobs at a time`). There is no model switching: the dispatcher stays on opus.

## The formula

- Per window, with W = window length (DAY 5 h, WEEK 168 h) and one cell of time c = W / 10 (DAY 30 min, WEEK 16.8 h): elapsed e, used u (0..1), fill f = 10 u cells.
- Rate r: the use over the trailing span from the latest sample at least `USAGE_MODE_SPAN` old (DAY 1800 s, WEEK 60480 s, one cell; never shorter; the window start counts as a sample at 0%); with no such sample, `r = u / c`. So a burst of 5% in the first 2 minutes counts as 5% per 30 minutes.
- Projected runout from the window start `T = e + (1 - u) / r`; marker `p = min(10, 10 T / W)` cells (cell k = k tenths of the window; 10 = at or past the window end, or nothing used). The HUD draws `$` at `round(p)`, at least cell 1.
- Colour (owner decision d100000190): RED when `f >= p - 0.5` (fill reaches the marker or is within 5%). Otherwise AMBER whenever the marker is not at the end (drawn cell `round(p) < 10`, i.e. `p < 9.5`: we burn faster than the pace and would run out before the reset), whatever the fill. GREEN only when the marker is at the end (the `$` on the last cell). An empty, absent or rolled window (reset not known yet) is GREEN.
- Early-window guard (the burn rate is noisy early on): no AMBER while the window is younger than `USAGE_MODE_WARMUP` = 900 s (RED still applies at once); and a window that was AMBER or RED goes back to GREEN only after the marker has stayed at the end for `USAGE_MODE_HOLD` = 600 s (a new departure from the end restarts the clock). Both are env-overridable like `USAGE_MODE_HYST`.
- Mode = the worst of DAY and WEEK. Hysteresis `USAGE_MODE_HYST` = 0.2 cell: a window that was RED stays RED until the fill is 0.2 cell below the threshold; the way back from AMBER is the hold time above. State kept per window and reset time in `usage-mode.json` next to the rate cache.

## Worked examples (the test fixtures, `tests/usage_mode.bats`)

| DAY burn | Runs out | Marker | Colour steps |
|---|---|---|---|
| steady 40%/h | 2:30 | cell 5 | 0:10 GREEN (guard), 0:30 20% AMBER, 1:00 40% AMBER, 1:15 50% RED, 1:30 60% RED |
| steady 25%/h | 4:00 | cell 8 | AMBER from 0:15 (low fill), RED from 75% (3:00) |
| steady 22%/h | 4:33 | cell 9 | AMBER from 0:15, RED from about 3:54 |
| steady 10%/h | after the window | cell 10 | always GREEN |
| 5% in 2 minutes | after the window | cell 10 | GREEN (counts as 10%/h) |
| burst, then calm | back past the window end | marker moves right | AMBER holds 10 min after the marker is back at the end, then GREEN |

- WEEK has the same shapes with 16.8 h cells: 1.19%/h runs out at half the window (cell 5): AMBER from the start (after the 15 min guard), RED from fill 4.5.
- The marker moves left as the burn rate rises and right as it falls. A window with nothing left (u >= 1) puts the marker at the elapsed time (p = 10 e / W). Exit codes: `usage-mode.sh` 0 (64 bad option), `dop-gate.sh check` 0 allow or 10 refused, `job-launch.sh` 4 refused.

## Model picking (`scripts/pick-model.sh`)

- `bash <plugin-dir>/agent-pairing/scripts/pick-model.sh <kind> [--owner <model>] [--explain]` prints `haiku`, `sonnet` or `opus`; `--explain` prints `<model> <source>[: <detail>]` (source: `owner`, `decision`, `config`, `table`). Exit 2 for an unknown kind, an unknown option or a model name that is not `haiku|sonnet|opus`: `fable` is refused everywhere (`--owner fable` exits 2; a decision or config naming it is skipped).
- Read-only, no network; needs `jq` for the decision and config sources. Tests: `bats tests/pick_model.bats`. `--task-file`, `--estimation` and `--type` are accepted and ignored.
- This is the written instruction for job models: jobs run on sonnet or haiku, never opus and never fable, unless the owner names a model.

| Kind | Model | Examples |
|---|---|---|
| `lookup`, `status-probe` | `haiku` | find a path, read one file, "what is the PR state" |
| `docs`, `record-answers`, `code`, `review` | `sonnet` | doc edits, recording owner answers, normal repo changes, a PR review |
| `research`, `design`, `debug`, `rca` | `sonnet` | research synthesis, design docs, hard debugging, root-cause analysis |
| `autopilot` | `sonnet` | every autopilot cycle runs a full `/drive` |

- Autopilot call: `MODEL=$(bash <skills-root>/agent-pairing/scripts/pick-model.sh autopilot)`, then `model: $MODEL` on the Agent call and `--agent general-purpose/$MODEL` on the ledger start line.
- `fork` is not inherited: its model is picked by its work like any job.

## Choosing the kind

- Pick the kind of the work the job mainly does: a job that only reads or answers is `lookup` or `status-probe`; edits to docs or the ledger are `docs` or `record-answers`; a change to code, scripts or tests is `code`; a PR review is `review`.
- A mixed job (for example "find the bug, fix it and open a PR") takes the heaviest kind involved (`debug` here); when unsure use `code`.
- Fallback: a failing helper (non-zero exit, a missing script in a stale plugin cache) or a job that fits no kind means `sonnet`.

## Overrides (first hit wins)

1. **Owner choice**: `--owner <model>`, passed when the owner named a model in the request; a full model id is mapped by the dispatcher to its alias and said in the ack. An owner-named `opus` for a job is honoured because it is an explicit owner choice. `fable` is refused: say so and use `sonnet`. A bad value is exit 2.
2. **Decision**: an active, global decision whose whole text is `model-pick: <kind|all>=<model>` (a tier prefix such as `[T1]` is allowed). Newest first; a kind match beats `all`. Repo-scoped, retired and superseded decisions never apply. Record one only when the owner states a standing rule ("always use sonnet for research"), as the exact line: `ledger.sh decision add "model-pick: research=sonnet" --quote "<owner words>"`.
3. **Profile config**: `modelPick` in `<profile dir>/ccxp-hud.json`, for example `{"modelPick": {"lookup": "haiku", "all": "sonnet"}}` (a kind key beats `all`). A value that is not a model name is skipped.
4. **Table** above.

## Where it is used

- Autopilot: `autopilot/SKILL.md` Phase 3 and `autopilot/parallel.md` pass the result as the cycle `Agent` call's `model` and record `--agent general-purpose/<model>` in the ledger start line.
- Dispatcher jobs: the persona's "Writing a job prompt" and `job-prompt.md` pick the kind and say the chosen model in the ack; the persona's "Usage mode (throttling)" section reads the mode.
- HUD: the `$` runout marker and `mode 🟢 G|🟡 A|🔴 R` (`hud/HELP.md`, section `rate`).
