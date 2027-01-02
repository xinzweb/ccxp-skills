# Slack alerts check (automatic RCA of #slack-automation-alerts failures)

The ccxp-agent persona reads #slack-automation-alerts and starts one `labrun-rca` job per unanswered failure
alert. Task: T20261113-631854. Owner decision d115 (design and rejected options: T20261112-160248). No cloud
routine, no workflow, no launchd: the persona piggybacks on the places it already wakes up.

## What runs when

- **Check points**: session start, every user turn, every autopilot wake.
  - At session start the `session-brief-hook.sh alerts` hook (T20261211-203779; only when the profile uses this persona) runs `alerts-due.sh check --peek`, which prints what `check` would print and writes nothing, and adds the line `Slack alerts check: a read is due now, window start <w>.` to the session context.
  - On that line run `check` once yourself: it records the window, so the first turn's `check` is not a second read. No line: not due, nothing to do. An autopilot wake may not fire the per-turn hooks (unverified), so the wake `check` stays.
- Each check runs `bash <plugin-dir>/agent-pairing/scripts/alerts-due.sh check` (token-free, network-free).
  - Within 5 minutes of the last check it prints nothing and exits 1: the persona does nothing.
  - **Duty owner (several sessions on one profile)**: exactly one session owns this duty, the oldest live one in the session registry (`started_at`, ties by session id; `_session/session.sh is-primary`). Any other session gets "not due" (no output, exit 1) and does not touch the rate-limit state, so one failure alert starts one `labrun-rca` job. When the owner ends, the next oldest live session becomes the owner at its next check, so the duty is never unowned. One live session, no registry, or a caller the registry cannot resolve: the check runs as before.
  - Otherwise it records the check and prints the read window start: the last-seen ts minus 10 minutes, or `-`.
- **Read**: `slack_read_channel` on #slack-automation-alerts only (owner whitelist d1-8), newest 20 messages, nothing older than the window start. Read tools only; posting stays inside jobs. Count each thread's replies; `slack_read_thread` only when needed (ack-only = the only reply starts `Running RCA`).
- **Candidate**: a bot-authored message announcing a failure (`failed`/`failure`, not success or recovered). Cheap filter; the job decides the rest (branch, already green) and stays silent for a non-failure.
- **Plan**: one whitespace-separated line per candidate, `<ts> <reply_count> <ack_only 0|1> <age_minutes>`, piped to `alerts-due.sh plan`.
  - A reply saying `report only: nothing filed` (a `/ci check` report) is not counted.
  - Handled (no output): the thread has a reply, or a file under `<profile dir>/ccxp-context/` (not a nightly briefing or the handled list) or a ledger row carries the `ts`. A run id alone does not count: a bare `/rca` job of the CI-failure response never replies in the thread, so the alert job still runs and reuses that RCA and task (`/rca` step 3.5).
  - Exception: an ack-only thread (only the "Running RCA" reply) older than 60 minutes with no live job (no context file touched in the last hour, no ledger row) is not handled.
  - Output, oldest first: `dispatch <ts>` for at most 3 alerts, `next <ts>` for the rest (listed under Next).
- Afterwards `alerts-due.sh done <newest ts the read returned>` advances the marker (never backwards). When the cap held alerts back, `done` pins the marker to just before the oldest `next` alert, so the following read sees them again. A state failure makes `check`/`done` exit 3 with a message (exit 1 only ever means "not due"); on exit 3 the persona says so once and skips the check. A read that finds nothing new writes only the marker.
- **Record for the HUD** (T20261211-271843): for each candidate the persona runs `alerts-due.sh record <ts> <state> [run-id] [workflow]`: `reported` when first seen, `running` for a `dispatch` line (and for an unhandled alert whose job is live), `done` when the plan treats it as handled, `unhandled` for an ack-only thread past 60 minutes. `alerts-due.sh list` prints the last 7 days from `<state dir>/alerts.tsv` (`<ts> <state> <run-id> <workflow> <updated-epoch>`; a `-` run id or workflow means empty, not known); older lines are dropped on each record (`CCXP_ALERTS_KEEP_DAYS`). Local file only; the HUD reads it, never Slack.
- **Dispatch**: per `dispatch` line one background job, repo context block resolved from the run URL's `owner/repo`, whose prompt runs `/ci alert <channel_id> <ts>` through the Skill tool. Isolation per "Jobs that could collide" of the persona. Job title and context file carry the run id and the `ts`: that is the dedupe record; never re-dispatch a `ts` that `plan` did not print as `dispatch`; `next <ts>` lines go under Next. Pre-authorized: the one thread reply (d2-3) and task filing and driving per the CI-failure rule (d0-4); nothing else; no publish, promote, tag or release.
- **One path**: when the CI-failure response finds a failed run that has an alert in the channel, it dispatches the `labrun-rca` job instead of a bare `/rca` job. A failed run with no alert keeps the `/rca` job.

## Autopilot health

- **Check points**: session start and every user turn: `bash <plugin-dir>/autopilot/scripts/autopilot-state.sh overdue` (read-only, token-free).
  - A number above 0 means autopilot is on, no cycle is running, and `next_wake_at` is past by more than the 10-minute grace: the loop is dead, not due. The same rule colours the HUD `stalled` cell red (`hud/model.ts` `stalledFor`).
  - 0 means healthy, paused, busy, off or no wake time yet: nothing to say.
- **Offer**: at most once per hour the persona says one line, `Autopilot stalled <span>: say "restart autopilot" and I run /autopilot on.` On the owner's yes it runs `/autopilot on` itself (the autopilot exception of the persona). It never restarts autopilot unasked.
- Why: on 2026-11-20 autopilot was `on` with `next_wake_at` two days overdue and nobody noticed (n362); the Slack and CI checks piggyback on autopilot wakes, so a dead loop also meant no overnight coverage.

## Known limit

The persona runs only while a session is open: no overnight coverage; autopilot wakes give partial cover. The next
check catches up on everything unanswered within the 20-message read plus the 10-minute overlap. An ack-only thread
is re-dispatched only while its alert is still inside that window (the marker moves to the newest message read),
so a dead job on an alert older than about 70 minutes with newer channel traffic is not retried automatically.

## Knobs

`CCXP_ALERTS=0` turns it off. `CCXP_ALERTS_DIR`, `CCXP_CONTEXT_DIR`, `CCXP_LEDGER_FILE` relocate state;
`CCXP_ALERTS_MIN_GAP` (300), `CCXP_ALERTS_OVERLAP` (600), `CCXP_ALERTS_CAP` (3); `CCXP_ALERTS_NOW` is a test hook.
`CCXP_ALERTS_CAP` is separate from the CI failure response cap (`CCXP_CI_JOB_CAP`, default 6; see `hud/README.md` key `ciJobCap`).
Tests: `bats tests/alerts_due.bats`.
