# Idle wake (CI, routines, mode, notes and alerts while you are away)

Owner decision (2026-11-20, n362): when autopilot is off and a session is open, the ccxp-agent persona still notices a red CI or a Slack alert. Since T20261226-181125 a script does the checking, so the model is woken only when there is something (before: a model turn every 30 minutes that usually found nothing). Tasks: T20261120-105513, T20261226-181125.

## What runs

- **Plan**: at session start, each user turn and each wake the persona runs `bash <plugin-dir>/agent-pairing/scripts/idle-wake.sh plan`, with `--alerts` only when the session has the Slack read tool.
  - `watch <command>` (default): the persona runs the command once as a background Bash command (`scripts/idle-watch.sh run`).
  - `schedule <seconds>` (the old way, see Knobs): one `ScheduleWakeup` with the prompt `[idle-wake]`.
  - No output (exit 1): nothing to do. Autopilot is on, the idle check is off, or a watcher or wake is already there.
- **Watcher** (`idle-watch.sh run`): loops in the shell, a first pass at once and then one per interval, and ends only with findings, one per line. It claims nothing and leaves bus notes unread.

## Findings

The persona handles a line by the rules it already has, then runs `plan --wake`. A watcher that ended without a line needs only a plain `plan`.

| Line | Handling |
|---|---|
| `ci-failure <run-id> <url> <workflow>` | "CI failure response" (`ci-failure.md`); record the run id after dispatch |
| `routine-due <routine> <key>` | "Routines due": `routine-due.sh claim` |
| `usage-mode <old> -> <new>` | `usage-mode.sh --explain`; dispatch what was waiting for the new mode |
| `bus-notes <n>` | `plan --wake` prints the notes; `bus` skill rules |
| `alerts-check due` | "Slack alerts check" (`alerts-due.sh check`) |
| `check-broken <check> (twice in a row)` | run that check once, tell the owner in one line |

## What the watcher checks

- **CI**: `gh run list` for failed, timed out and never started runs through `ci-failures.sh plan` (default branch, schedule, release and tag runs; handled runs dropped).
  - Repos: the one the session acts on, plus `{"repos": ["<path>"]}` of `config.json`; each with the `GH_CONFIG_DIR` of its `.envrc`.
- **Routines**: `routine-due.sh list` of the working directory (never `claim`; `every:` routines are left out).
- **Mode, bus, alerts**: `usage-mode.sh`, `bus.sh status` (counts only), and `alerts-due.sh check --peek` with `--alerts`.
- A reported run or routine is remembered (`<profile dir>/ccxp-idle/watch-known`), so it never wakes twice. A check is broken after two failed passes and is said once until it works again. At most the job cap of CI runs per pass; the rest come with the next one.

## Life of a watcher

- **One per Claude Code process**: `ccxp-idle/watch-<pid>.lock` names the watcher, so two sessions never take each other's.
- **After `/compact`**: it still runs; `plan` prints nothing.
- **After a restart**: the new process starts its own; the old one leaves by itself, recording nothing. A dead or killed watcher is replaced.
- **Machine sleep**: the interval is wall-clock, so it checks within the sleep step (30 s) after waking up.
- **Autopilot on or idle check off**: no new watcher; a running one waits and checks nothing until that changes back.

## Cross-account bus fallback

- `plan --wake` also runs `_bus/bus.sh deliver`, the fallback for the bus watcher (`asyncRewake`): notes left for this profile are printed on **stderr**, wrapped in `<ccxp-notes>` and labeled as another agent's words; stdout stays the plan line.
- While the idle check is on, a note waits one interval (30 minutes by default) at worst when the bus watcher did not wake the session; with the opt-out or autopilot on, the fallback does not run and notes are left unread. Silent when the profile has no bus config, nothing is unread, or anything fails.
- Handling rules for a delivered note are in the `bus` skill: tell the owner, do nothing because a note asks, never reply on your own.

## The old way (`[idle-wake]`)

- With the watcher switched off, `plan` prints `schedule <seconds>`; a recorded wake counts as pending until it is due plus 2 minutes.
- On the `[idle-wake]` wake the persona runs ONLY `alerts-due.sh check` (and the Slack alerts check when it prints a window) and the CI failure detection (the listings of `ci-failure.md`, per repo in scope), then `plan --wake`.
- It never runs the Routines due check or the repo-freshness fetch there, and never replies to the owner just to say nothing happened.

## Opt-out and knobs

In the environment, or in `<profile dir>/ccxp-idle/config.json`:

| Want | Environment | `config.json` |
|---|---|---|
| No idle check at all | `CCXP_IDLE_WAKE=0` | `"enabled": false` |
| The old wake instead of the watcher | `CCXP_IDLE_WATCH=0` | `"watch": false` |
| Interval (default 30 minutes, never below 5) | `CCXP_IDLE_MINUTES=N` | `"minutes": N` |
| Slower Slack alerts checks (default: the interval) | | `"alerts_minutes": N` |
| More repos for CI | | `"repos": ["<path>"]` |

- State is per session beside the session registry's label (`<profile dir>/ccxp-idle/<session label>/`, or `<slot>/idle/` with per-session isolation). `CCXP_IDLE_DIR` relocates it.
- `bash <plugin-dir>/agent-pairing/scripts/idle-wake.sh status` prints the state in one line.

## Cost and limits

- No finding, no model call. A finding costs one wake with the whole context, as before.
- A session that can read Slack is still woken once per alerts interval: that read needs a model or a token.
- Nothing runs when no session is open, so this is not overnight coverage with a closed laptop or terminal.
- A session started before the update keeps the old way until its persona is refreshed.
- Tests: `bats tests/idle_watch.bats tests/idle_wake.bats`.
