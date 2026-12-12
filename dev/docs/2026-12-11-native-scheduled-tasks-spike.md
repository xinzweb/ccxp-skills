# Spike T20261207-321460: native scheduled tasks as the routine wake

Result: **drop as a replacement, keep `routine-due.sh` and the persona wake.** No native option runs a ccxp routine without a machine and profile we already depend on, or without losing the once-per-day/week and catch-up semantics. One optional, owner-run use is noted for desktop tasks; it needs no repo change, so no implementation task is filed.

## Docs re-check (2026-12-11, code.claude.com/docs/en/routines, scheduled-tasks, desktop-scheduled-tasks) (read on the pages named; figures as printed there, not independently tested: the cloud pages are a research preview and may change)

| | Cloud scheduled task (was "routine") | Desktop task | Session `/loop` |
|---|---|---|---|
| Status | **research preview**; Team/Enterprise need the org "Remote sessions" toggle | stable page, needs Claude Desktop 1.1.5368+ | bundled skill |
| Plans | Pro, Max, Ultra, Team, Enterprise | same account | any |
| Runs on | Anthropic cloud, fresh clone of listed repos, no local files | your machine, local folder | open session only |
| Machine on | no | app open and computer awake; a sleeping slot is skipped | session open and idle |
| Min interval | 1 hour | 1 hour in the forms (1 minute if Claude sets it) | 1 minute |
| Missed run | not caught up | one catch-up run for the latest miss within 7 days | none |
| Expiry | none | none | recurring tasks expire after 30 days |
| Cost | draws subscription usage like a session; 100 scheduled runs/hour per account; overage only with usage credits | normal session usage | normal session usage |

- Cloud runs push `claude/` branches under the owner's connected GitHub identity; env vars are visible to anyone using that environment; default network is the "Limited" allowlist.
- Cron on cloud is UTC unless the expression starts with `CRON_TZ=`; a run on the hour can start minutes late; each task also gets jitter (up to 30 minutes late on session `/loop`).

## Per routine type

| Routine | Needs | Cloud | Desktop task | `/loop` | Verdict |
|---|---|---|---|---|---|
| standup (`/ccxp`, daily, also claims retro on Friday) | profile dir markers, local repos, `gh` as xinzweb, Slack token, 1Password | **No**: no profile dir, no local `gh`/1Password, fresh clone, preview | Possible, but no `once_per day` dedupe with the persona's own wake, no `also_claims` | Expires in 30 days, fires only when idle | **Keep** `routine-due.sh` |
| ipm (weekdays, once per week, Mon with Tue-Fri catch-up) | same | No (cron fires every listed day) | Fires every listed day unless the prompt calls `routine-due.sh claim`; catch-up semantic differs (latest miss only) | no | **Keep** |
| retro (Fri-Sun, once per week) | same | No | same as ipm | no | **Keep** |
| `every:` routines (none built in; the persona's `alerts-due.sh` and `idle-wake.sh` are not routines) | live session context, `ScheduleWakeup` | Min 1 hour, no session | New session per run, no resume of the persona | Same job as `ScheduleWakeup`; session-scoped | **Keep** persona wake |
| Nightly check / CI RCA (not a routine today) | GitHub only | Fits a cloud GitHub-event or schedule trigger (read-only diagnosis) | n/a | n/a | **Out of scope**; revisit with T20261207-514966 (RCA caps), cost and the preview status first |

## Why drop

- **Dedupe and claims**: `routine-due.sh claim` is an O_EXCL claim shared by every wake path (persona turns, autopilot wakes). A native schedule would be a second, unsynchronized trigger. It could double-run unless its prompt also calls `claim`, and then the schedule only replaces the timer, not the script.
- **What would go away is small**: the persona wake costs nothing (it piggybacks on turns it already takes) and the persona still needs it for `alerts-due.sh` and `idle-wake.sh`. Removing the routine wake saves about 490 persona bytes (the Routines due section size from the sibling hooks spike), not a concept.
- **Reliability**: cloud is a preview with 1-hour granularity; desktop needs the app open and awake (the persona wake needs a Claude session open, the same burden); `/loop` expires.
- **Money and account**: a cloud task spends subscription usage and acts under the owner's GitHub identity. Creating one is an owner action.

## Optional, owner-run (no change in this repo)

- A Desktop task per routine whose prompt is just `bash agent-pairing/scripts/routine-due.sh claim`-then-run, with "Keep computer awake" on, can start a session without a persona. It is an additional trigger; `claim` keeps it idempotent only if the session shares the same `CCXP_PROFILE_DIR` markers and calls `done`/`release` afterwards (untested). Not recommended until the owner wants unattended runs; autopilot already covers that.

## Demo and test

- `agent-pairing/scripts/routine-native-plan.sh`: dry run that reads the merged routine config and prints, per routine, the cron line and the gaps against a native task. It creates nothing and never calls `/schedule` or `/loop`.
- `tests/routine_native_plan.bats` (6 tests, temp dirs only). Run: `bats tests/routine_native_plan.bats`.
