## overview

The band above the prompt is a row of cells, separated by `│`. Each cell answers one question; a cell with nothing to say is left out, so a short band is a quiet band. The look is retro, like an old phosphor monitor: no background, bold green text, and amber for the things that need a look; `/hud details` uses amber for the top group and the lower (session) group and green for the middle (repo) group. No red is about text: text is never red. One pair of marks says done or not: `✓` (success or done) is drawn green and bold, `✗` (failure) red and bold, everywhere (band, details, web page); the text beside a mark keeps its colour. The loudest signal is a bold, underlined cell with its `✗`: something failed and nobody has taken it on. Where the cell texts below say green, yellow or red they name the tone (fine, needs a look, broken): in colour it is the marks (`✓ ✗ ▲ ▼`) and the underline that carry it, amber where a cell is a warning or a failure. With `NO_COLOR` set the screen is the same rows and text with the colours removed (bold and underline stay), so the marks carry everything.

Try `/hud help <topic>` for one cell, `/hud help legend` for what every glyph and emoji means, `/hud config` for what is switched on and where each setting comes from, `/hud details` to expand the band into labeled sections (run it again to collapse).

Every number comes from local files or a cached, background lookup (`git`, `gh`); the band itself never waits on the network.

## repo | branch, worktree

Which repo you are working in: `owner/name @ branch ↑2 ↓134*`. It follows `/cd`.

- `↓N` = commits your branch is BEHIND its remote, `↑M` = commits it is AHEAD (only shown above 0; nothing at all when level, on a detached HEAD, or outside a repo). `↓` is neutral (dim) under 20 and yellow from 20; `↑` is always neutral.
- Compared with the branch's upstream (`@{u}`); with no upstream set, with `origin/<default branch>` instead. A narrow band drops `↑` first, then the whole indicator.
- It reads the remote-tracking branch already on disk, kept fresh by one background `git fetch origin` (at most every 5 minutes per repo, 15 s limit, no prompts; it only moves remote-tracking refs, never your branch or files). A failed fetch keeps the last number. Set `HUD_BEHIND_FETCH=0` to turn the background fetch off.

- `*` (yellow) = tracked files changed in the working tree. Untracked files are not counted.
- `(wt X)` = you are in a linked git worktree; `(account)` = the `gh` account of this directory; `(root: X)` = a shell `cd` moved you out of the session root; a leading `→` = the repo changed a moment ago; a leading `⇄` (and `(switched)` when there is room) = `/repo switch` points at this clone, so the repo, branch, dirty mark and task describe it instead of the clone you are in (clear it with `/repo switch -`).
- Source: `git` in your current directory (or the `/repo switch` clone), local only. Shown when autopilot is off (AP-on rows show the AP cell instead). Switch: `repo` (and `branch` when `repo` is not listed) in `fields`.

## task

`T<id> <slug>`: the task this clone currently holds (claimed in `dev/TODO`). No claim, no cell. Source: the working tree's `dev/TODO` claim. Switch: `task`.

## ap | autopilot

The unattended `/drive` loop (`/autopilot`). Example `AP 2/6h 3 loops ✓ 2 merged`: running 2 hours of a 6 hour request, 3 loops done, 2 merged.

- `⏸ paused` (yellow) = paused with `/autopilot pause`. A quiet word in yellow (idle, capped, probed) = on, but nothing to do right now, a daily cap was hit, or the last pick was checked and found not ready to start. `⚠N` (red) = N loops in a row got stuck.
- Narrow terminals shorten it to `AP 2/6h 3L ✓ 2`.
- Source: the autopilot's `state.json` (data directory of this repo, `autopilot/SKILL.md`). No autopilot state or `off`: no cell. Switch: `ap`.

## ap24h | 24h, progress

The autopilot's last 24 hours (a rolling window, not a calendar day) against its lifetime average per day: `✓ 8/24h ▲ 🔁26 AVG = 5.2/day` (`✓` = merged in the last 24 hours, `🔁` = loops in them, `AVG` = merged per day over the autopilot's lifetime). On a tight row it shrinks to `✓ 8▲/🔁26 AVG 5.2/d`, then `✓ 8▲`.

- Green `▲` = more merged than the average, red `▼` = fewer, no arrow = equal at one decimal.
- `~8` = an estimate (the history log is younger than 24 hours); an estimate never gets an arrow.
- Source: `autopilot-state.sh stats` over the autopilot's `history.jsonl`. Shown with AP on. Switch: `ap`.

## dop | max_dop | parallel

The autopilot's parallelism, so you can see the current config: `dop 8/16` = 8 cycles running out of `max_dop` 16.

- Neutral colour normally; yellow when the running routine cycles are at the routine limit (`max_dop` less the reserved slots, all of `max_dop` while there is no reserved key; urgent cycles run in the reserved slots and are not counted against it, though they are in the number shown) or when every slot is taken (`running` has reached `max_dop`): the cases where the autopilot can start no routine cycle. `dop 8/6` after lowering `max_dop` under live cycles stays yellow until they finish.
- `/hud details` spells it out on the first AUTOPILOT line: `max_dop 16 (14 routine + 2 reserved) · 8 running`, and `(limit lowered)` when more cycles run than `max_dop` allows. With the autopilot off but a config file present it shows the dim configured value: `max_dop 16`.
- The reserved part comes from the autopilot's `reserved_slots` setting (default 2); with an older autopilot script that does not report it, `max_dop` is shown alone, e.g. `max_dop 16`.
- A narrow terminal drops it whole (after the AP cell is at its shortest form, before the ctx cell). Silent with the autopilot off and no config file.
- Source: `autopilot-state.sh config-show --json` (the effective value, default or override, from the autopilot's `config.json`) and the number of busy slots in the autopilot's `state.json`. Shown with AP on. Switch: `ap`.

## stalled

Red `stalled 2d`: the autopilot should have woken up more than 10 minutes ago and has not (it is not paused and not mid-cycle). The number is how long it is overdue (largest unit). Nothing shows inside the 10 minute grace. Source: `next_wake_at` in the autopilot state.

## ctx

Context LEFT in this session, as a percent and a bar: `ctx 64% ▓▓▓▓▓▓░░░░`. Green above 75, yellow above 50, red at 50 or less (the limits `ctxWarn` / `ctxCrit` in the config). Low context means the session will soon need to be summarised or restarted. Source: the engine's own usage figure. Switch: `ctx`.

## jobs | ready, working

Background jobs from the job ledger: green `READY` = no job is running, yellow `WORKING (N)` = N jobs running now (a job number only reserved by the dispatcher, shown in the ledger as `(reserved)`, is not a running job and is not counted). Jobs the usage-mode limit refused wait in the ledger's queue (`ledger.sh queue`): `⏳ n` follows the state (`WORKING (2) ⏳ 1`, `⏳1` when narrow), only above 0, and a queued job is never counted as running. Source: the ledger file `hud/scripts/ledger.sh` writes (`ccxp-ledger.json` in the profile dir), not the engine's agent list. No ledger, no cell. `/hud details` shows the WORK row as `WORKING 🔨 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✓ 12/24h ▲ AVG(28d) = 9.3/day`: 🔨 = jobs running (`READY` instead while none run), `⏳ 1` after it = jobs held by the usage-mode limit (only above 0), 🅿️ = parked (jobs, then threads), 🙋 = threads waiting on you (yellow), 📂 = open threads (the threads group shows only when the ledger has threads), ✓ = tasks finished in the last 24 hours, then `AVG` = the average per day over the last 28 days (`AVG(9d)` for a younger journal, counted from the repo's `dev/JOURNAL` on `origin/<default>`; green `▲` above the average, red `▼` below). A narrow terminal shortens only the finished group (`✓ 12▲ AVG 9.3/d`, then `✓ 12▲`). Switch: `jobs`.

## queue

Where `dev/TODO/queue.md` stands: `📋44 🟢30 🔗6 📚3` = `📋` 44 tasks in all, `🟢` 30 ready to take (green), `🔗` 6 waiting on deps (an open task named in `depends_on`), `📚` 3 epics. `🔒2` claimed by another session and `🙋1` needs a human (an external `depends_on` entry such as `owner-decision` or `person:<alias>`) appear only when above 0; any other count at 0 is dim. `/task hands` lists what the two `🙋` counts (here and on the WORK row) stand for, and which to answer first. `@wt` after the total (`📋44@wt`) = the queue was read from the working tree because origin was unavailable; a branch other than `main` or `master` is named the same way (`📋44@trunk`). `/hud details` also shows the claimed task's dependency chain on the CLONE row: `chain T1 -> T2 -> T3 (depth 2)`. Tasks the autopilot's own clones have claimed are not counted here: the AUTOPILOT row in `/hud details` shows `working 1, claimed 7`. Narrow: it shrinks to `📋30/44` (ready/total). `/hud details` shows `📋 44 @main = 🟢30 🔗6 📚3`. Read from the default branch on origin (no checkout), or from the working tree with `queue.source`. No `queue.md`, no cell. Switch: `queue`.

## hub

The hub repo at a glance: `hub 12 open · 3 pins · top alpha:T20261203-000001` = open tasks across the hub's members, how many pins name an open task, and the first pin. Narrow: `hub 12 open · 3 pins`, `hub 12 · 3 pins`, `hub 12`. Drawn only when a hub is configured: env `CCXP_HUB_REPO`, `git config ccxp.hubRepo` (`owner/repo`), or this repo itself when its default branch carries `dev/HUB.md`; the hub's clone must be registered (`/repo scan`). Numbers come from a cache refreshed in the background (about every 5 minutes), so the first render after a start shows no cell and the render never waits. No hub, no clone or no data: no cell. `/hud details` adds a HUB row with the top pin's title. Change pins with `/pin`. Switch: `hub`.

## nightly

The nightly build at a glance: `nightly +-++.-+ · 30d: ✓ 16 ✗ 14`. One character per UTC day, oldest to newest, last = today: `+` every nightly that day succeeded, `-` at least one failed or timed out, `.` no finished run. `30d` counts green and red days over 30 days. Source: `gh run list` for the `Nightly Orchestrator` workflow (scheduled runs), cached 30 minutes. No access or no data: no cell. Switch: `nightly`.

## kpi

Standing ops KPIs from a file a routine writes: `CI 6/7 · SUP 4 open · TTFR 1.2d · TTR 5d` = green nightly days of the last 7, open support issues, time to first response (p90) and time to resolution (median). Durations read in days from 24 hours up, in hours below.

- A value that misses its target is yellow with a `!`: CI below 6 of 7 (interim target), TTFR over 24 hours (confirmed target). TTR has no target. A value the file lacks is left out; narrow rows drop `TTR`, then `TTFR`, then `SUP`.
- Source: `${CLAUDE_CONFIG_DIR:-~/.claude}/ccxp-kpi/<repo>.json` (`<repo>` = this repo's name), fields `ci.green_of_7`, `support.backlog`, `support.ttfr.p90_hours`, `support.ttr.median_hours`, `generated_at`. A local file read only.
- No cell when the file is missing, unreadable, has no usable value or `generated_at` is older than 2 days (`HUD_KPI_MAX_AGE`, seconds). Never an error. `HUD_KPI_OFF=1` turns it off, `HUD_KPI_DIR` moves the folder. Switch: `kpi`.

## rca

The RCA progress of the Slack failure alerts of the last 7 days: `RCA 3/5` = 3 of 5 alerts have an RCA done. Red (with `(2 unhandled)` at full width) when an alert has been reported or unhandled for longer than the grace period (`rcaGraceMinutes`, default 30). Narrow: `RCA 3/5`, then `3/5`. Source: the local alert-state file the ccxp-agent writes; no Slack, no network. No alerts or no state file: no cell. `/hud details` adds one RCA row per alert (run id, workflow, state, age; newest first, at most 10), red by the same rule. Switch: `rca`.

## mode | usage mode, throttling

`mode 🟢 G`, `mode 🟡 A` or `mode 🔴 R`: how hard the token throttle holds background jobs, from how fast the DAY (5-hour) and WEEK (7-day) limits are being used. GREEN no new cap, AMBER 1 job at a time, RED no new jobs (an owner cap `dop-gate.sh cap` lowers GREEN); it never changes the model. It is the worse of the two window colours, with a little hysteresis so it does not flicker. It is on the main row after the queue cell whenever there is usage data, with no `fields` entry and whether or not `rate` is on; with no usage data (an API-key login with no logged window) there is no cell. It is the last cell a narrow terminal gives up. Source: `agent-pairing/scripts/usage-mode.sh`, the one implementation of the formula, from local files.

## local | ollama, llama

Read-only jobs on a model that runs on this machine (`agent-pairing/local-lane.md`). In the band, right after the mode: `🦙 2` (green) = 2 local jobs running, `🦙` alone (dim) = no job, a model sits in memory, `!` (red) after it = a local job failed in the last hour. Ollama down or without a model in memory, and no failure: no cell. It is one of the first cells a narrow terminal gives up. Local jobs are not in `WORKING (N)`: the usage-mode cap does not count them. `/hud details` adds a LOCAL row, `qwen4 24G | ▶ r9 <title> 3m | ⏳ 2 r10 <title> | ✓ 9 ✗ 1 | 520k tok`: the model (name up to the `:`) and the memory it really uses, or `idle` with none loaded; `Ollama down` only when it is down; `! memory pressure` (red) when macOS reports more than normal; `▶` the first running job (number, title, minutes; `+n` for more); `⏳` how many are queued and the first of them; `✓` jobs done today, `✗` failed today (red, only above 0); `tok` = tokens handled locally. That number comes from the local jobs' own counts; it is not a count of Claude tokens saved. Sources: `GET /api/version` and `/api/ps` on the loopback address of the local-lane config (they load no model and do not keep one in memory; asked in the background, about every 10 seconds) and the launcher's job records. No question or answer text is read. Switch: `local`. `local N%` is the share of today's jobs done on the local model, counted by jobs, not tokens: local jobs done, against those plus Claude jobs started (a failed local job and a Claude job still waiting in the queue do not count). The row does not say why Claude jobs went to a Claude model: `ledger.sh checks score` prints that, as jobs per cause over the last 14 days of the route log; what each cause means: `agent-pairing/local-lane.md`, "Counted".

## trend | weekly, sparkline

Where the queue, the support issues and the autopilot are heading, as a sparkline inside the cell it describes: `📋44 🟢30 🔗6 📚3 ▇▇▆▆▅▅* -9` in the queue cell and `issues 12 open ... ▃▅▆▄▃▂* -1` in the issues cell = a block per week (the last 5 full weeks, Monday to Sunday UTC, then this week so far, marked `*`), and the change since the end of last week. With autopilot on, `▂▃▅▆▇▅* 32/wk` after the 24h cell = merges per week, 32 this week. A narrow terminal drops the sparklines before any cell (autopilot, then support, then queue). `/hud details` puts each sparkline and its change at the end of its section (QUEUE as `| 172 ▇▇▆▆▅▅* -9`, SUPPORT, and the second AUTOPILOT line as `| AP 32 ▂▃▅▆▇▅* /wk`). `hud/scripts/hud-trend.sh --line` spells the rest out: `(in 14 / out 23)` = tasks added and closed this week, `(opened 2 / delivered 3)` for support issues. Each line is scaled to its own highest week. Computed from git history, `gh issue list` (the `issues.repo` in your config) and the autopilot's `history.jsonl`, cached 10 minutes, never waiting on the network; a source it cannot read leaves its sparkline out. Run `hud/scripts/hud-trend.sh --table` or `--hist` for the numbers or a histogram. Switch: `"trend": false`.

## issues

Customer issues, opt-in: `issues 12 open / 7 undelivered · max 18 180d / 15 30d / 12 7d` = open issues, open ones without the `status:delivered` label (yellow while above 0), and the highest open count in the last 180 / 30 / 7 days. Needs `issues.repo` in the config. Source: one cached `gh issue list`, refreshed every 15 minutes. Switch: `issues`.

## ci | red-ci, unhandled, unhandled-ci

The one CI the HUD shows: the newest run of the configured workflow (normally the Nightly Orchestrator), on a top row, with the nightly cell right after it when both fit: `CI (Nightly Orchestrator) ✗ failing 10-28 (2h ago) │ nightly ++-++-+ · 30d: ✓ 16 ✗ 14`. No other workflow is shown (owner decision d143: "we only need one CI"; drill down manually for more).

- `✓ passing`, `◐ running` (with `ETA 18:40` when enough history exists, or `over usual (4h)` when it runs long), `? unknown` (cancelled, skipped), `✗ failing` (also timed out): a failing row is bold and underlined amber text (in colour; see `colors`) and ends with the address of the failed run. Green is fine, amber needs a look.
- A failing row means the configured workflow's newest run failed, whichever stage or job inside it broke.
- Date = the run's day (`MM-DD`), then its age.
- The old cell `✗ N unhandled CI (names)` is gone. It counted failed runs of any workflow on the default branch or a schedule whose run id was in no open task, no job context file and no ledger entry (so nobody was investigating it). Its list is still available by hand: `bash hud/scripts/hud-redci.sh list [owner/name ...]`.
- Set it with `/hud config edit` (a workflow URL) or the `ci` key; no `ci`, no row and no `gh` call. Source: one cached `gh run list --workflow` (refreshed about every 2 minutes). The first result can take a couple of minutes. Switch: `ci`.

## bus | notes

The cross-account bus (notes between Claude Code sessions on other accounts or profiles on this machine), always visible once it is set up. `BUS ↑3 ↓5` = 3 notes sent and 5 received in the last 14 days, the arrows are up for sent and down for received (`↑~3` = the count may be low). Notes you sent that the receiving session has not been handed yet add `⏳2` (yellow once one has waited more than 4 hours); a note shows as delivered once the receiver's hook picked it up (delivery receipts; `/bus read` shows `queued` or `delivered HH:MM` per note). With unread notes (yellow): `BUS ✉2 "home" ↑3 ↓5` = 2 unread, the newest from `home`. When the row is narrow it shrinks to `BUS ⏳2` or `BUS ✉2` (`BUS "work" ⚠` for the name clash below), then goes. `BUS "work" ⚠ name shared` (yellow) = another profile is registered under the same name, so `send --to work` is ambiguous (counts are left out, they would mix both profiles). Nothing shows when no bus is set up for this profile (no config, or this profile never registered) or the bus folder is unsafe. `/hud details` (SESSION) is one short row: `BUS "home/pointer" · ↑9 ↓14 · ⏳1 ⏰1 · "work" ♥ 3m, "ops" ✗ 2h` = this session's address, the counts, the queue, and the other agents: `♥` = a live session, `✗` = none, then the age of its last activity (`now`, `3m`; green under 15 minutes, amber after 6 hours). Liveness comes from the cached bus info (no extra ping). The queue is two glyphs: `⏳1` = 1 note still waiting to be handed to its receiver (the same `⏳` as in the band), `⏰1` (yellow) = 1 of them has waited too long (more than 4 hours); `⏰` is left out when none is late. Both glyphs are two columns wide in the terminal. The session address, the other agents, the sender of unread notes and the name in a clash are the names in the row; they used to be cyan to stand out from the counts, but the retro look has only green and amber, so they now take the row's colour. The row leaves out the owner state (whether this session is the live receiver: after `/clear`, or with a second session on the profile, the bus cannot tell them apart; another profile holding the name is the `name shared` case above), the delivered count and the retention window (14 days by default). Counts only: note text is never read into the HUD. Source: local files only (`_bus/bus.sh info --json` and `status --json`). Read notes with `/bus`. Switch: `bus`.

## version | ver

The installed ccxp-skills version against the latest public release. `ccxp 6.4.0 (latest)` = up to date (green). `ccxp 6.4.0 (6.5.0 available)` = a newer release exists; update with `/plugin`. Plain `ccxp 6.4.0` (dim) = latest unknown (offline, not looked up yet). The cell never claims "latest" without a successful comparison. Source: the plugin's `plugin.json` and `git ls-remote --tags` of the public repo (no credentials), cached 6 hours. Hide with `"version": false`.

In `/hud details` the RELEASE row shows the plugin's GitHub address first (clickable), then the version label, then how many commits `main` has after the release you run: `5 unreleased` (a number only, never the commit titles). Nothing shows when there are none, the release tag is unknown, or you are offline. Source: one anonymous GitHub request, cached 1 hour.

## lastat

`you 09:05`: when you last submitted a prompt in this session (the date is added when not today). Needs the small UserPromptSubmit hook `hud/scripts/last-input-hook.sh`; without it the cell stays hidden. Switch: `lastat`.

## rate

Opt-in: how your Claude subscription's two usage windows are going, on one row under the band: `DAY` = the 5-hour window, `WEEK` = the 7-day one, joined by `||`. Switch: `rate` in `fields` (not on by default).

Both rows stay on screen. Bar and percent count what is USED, the same way as the strip:

```
DAY ▁▂▃▄▅ ████░$░░░░ 42% ↻18:20 || WEEK ▁▂▃▄▅▆▇ █████$░░░░ 58% ↻12-18 16:00 CST
```

Just after the 5-hour window rolled over (nothing known about the new one yet, so every strip cell is the last round):

```
DAY ▂▅▆▇▇ -- || WEEK ▁▂▃▄▅▆▇ █████░░░░$ 58% ↻12-18 16:00 CST
```

- Strip (left): how much you had USED over the window (`▁` low to `█` full), left edge = last refill, right edge = next refill. `DAY` is 5 cells of 1 hour, `WEEK` 7 cells of 1 day.
- Cells this round has reached are bright. Cells still to come show the LAST round's value at the same hour or day in dim gray, so you can see whether you are doing better or worse. `·` = no sample (this round's past) or no last round yet. History starts when logging starts, and a last week needs two weeks of log.
- Bar (middle): how much is USED (full = 100%), with a `$` marker at the PROJECTED RUNOUT TIME at your current rate, on the same 10-cell axis (cell k = k tenths of the window: `DAY` 30 minutes a cell, `WEEK` about 16.8 hours). The rate is the use over the last cell of time or more (never a shorter span, so a short burst does not move the marker far). `$` on the last cell = no runout before the reset (or one in the last half cell: the mode still turns AMBER then), or nothing used; it moves left as you burn faster and back right as you calm down. Fill reaching the marker means running out.
- Right: `↻` is "resets at" (`WEEK` always with the date as `MM-DD`, `DAY` only when not today); the timezone is named once, at the end of the row. `DAY --` = there is no reading of that window: it rolled over and nothing is known about the new one, or Claude did not report it. It is never drawn as `0%`; the strip before `--` is the last round. `DAY unlimited` = Ultra plan and no five-hour reading: a verified Ultra account has no five-hour limit (one not verified yet has a temporary limit, shown as usual as soon as Claude Code sends it); the weekly limit stays.
- Colour, one rule for the bar, the percent and `runs out in` (tones: in the retro look green draws green, amber and red draw amber, see `colors`): with the fill `f` and the marker `p` in cells, red = `f >= p` (the fill has reached the marker; a window that is used slowly is red at 100% only), amber = the window would run out before its reset (exact, no rounding: the `$` is drawn on the rounded cell, so a window can be amber with the `$` on the last cell), green = no run-out before the reset, and an empty window or one with no reset known yet (no amber in the first 15 minutes of a window, and amber goes back to green only after no run-out before the reset has been projected for 10 minutes). With `NO_COLOR` the fill is the same `█` and the zone is not shown; last-round cells are then drawn dim, not bold. The VS Code status line draws them as `·`.
- The worse of the two window colours is the throttling mode, shown in the main row (see `mode`) and as `MODE` in `/hud details`.
- `/hud details` shows one row per window, with the word `reset` (`-- | no reading yet` for a window without one) and `runs out in 1.5h` (the projected runout) for each window that has one; a `MODE` line follows with the mode and its job limit.
- A window with no reset time is the short text `42% used`. With no reading of either window (API-key use) there is no row.
- A limit can be set back inside one window: the lower number is shown as soon as a response brings it, the strip shows the drop, and the rate is counted from it. A session that sits idle cannot bring the old number back.
- When the terminal is narrow the row shrinks (strips, then bars, then one glyph, then just the percents) and stays one row, keeping the labels. With usage-mode data it is drawn in full or not at all (the `mode 🟢 G` cell stays on the main row; `/hud details` keeps DAY and WEEK). It needs about 81 columns in full. The HUD also saves the latest numbers and the usage history to small files in the HUD cache folder (`rate-limits.json`, `rate-history.jsonl`, `rate-history-week.jsonl`).

## colors | colours, markers

- The HUD has two colours, like an old phosphor monitor: green (`#33ff33`) and amber/brown (`#c08030`). The text is bold ("glow"); quiet background cells such as the separators are normal weight. No red text, no yellow, no reverse video, no background, anywhere. The one exception is not text: the cross mark `✗` is red, as the tick `✓` is green.
- One-row band: everything is green; a cell that needs a look (a warning, a failure) is amber. `/hud details`: the CI, RCA, SUPPORT group (top) and the SESSION, WORK, RELEASE, LEDGER group (lower) are amber, the CLONE, HUB, QUEUE, AUTOPILOT group (middle) is green; the colour belongs to the position, and cells inside a group take the group colour.
- A failing CI (`ci`) is a bold, underlined cell with its `✗`: its text in the row's colour (amber), the cross red. The one thing meant to catch your eye. Its text is never red and it never blinks (the HUD cannot blink).
- Marks carry the meaning: `✓` success or done (green), `✗` failed (red), told apart by shape alone with `NO_COLOR`; `▲` above / `▼` below your own average, `~` before a number = an estimate, `*` after a branch = uncommitted changes, `⏸` = paused, `⚠N` = N stuck loops, `!` = a value that misses its target.
- Where a cell text below says "green", "yellow" or "red" it names the tone (fine, needs a look, broken), not a colour you will see.
- `NO_COLOR` (set and not empty): the same rows and text, minus every colour (no foreground colour, no background, no reverse video). Bold and underline stay, so a failure still reads as a bold, underlined `✗`, and the state word is not shouted. It is the one switch for colour; there is no setting for the look, and the old `fillColor` key is ignored.
- A terminal under 40 columns, or one whose width is unknown, draws the same look: only the layout differs (cells shrink and a row is cut with `…` to the width; an unknown width is laid out as 80 columns). There are no dividers and no other fallback.
- `/hud help legend` lists every glyph by row.

## legend | glyphs, emoji, symbols

Every glyph the HUD draws, grouped by row (WORK, QUEUE, AUTOPILOT, BUS, USAGE, CONTEXT, CI AND NIGHTLY, FAILURE, REPO, LAYOUT AND TREND), one line each: the glyph, its meaning and an example. The list is built from one table in the mod (`hud/legend.ts`), and a test fails when the HUD draws a glyph that is not in it.

## details

`/hud details` toggles an expanded view: one labeled row per section, spelling the cells out in full (never abbreviated). Run it again to collapse. It updates live like the band.

Three groups, told apart by the colour of their text (see `colors`). There are no dividers: the colour is the grouping (with `NO_COLOR` the groups are told apart by their labels and order). First, the top group (amber):

- `CI` the repository it reports, the state (red when failing), the workflow and age, then the nightly; one `RCA` row per failure alert below
- `SUPPORT` customer issues (when configured), then their weekly trend

The middle group (repo, green):

- `CLONE` the clone you work in: repo, branch, claimed task
- `HUB` the hub overview (when configured)
- `QUEUE` the task queue breakdown (`📋 44 @main = 🟢30 🔗6 📚3`), then its weekly trend
- `AUTOPILOT` two lines: status (on / paused / off, `max_dop` use with running cycles, red `stalled 2d` when the loop is overdue), then progress on one row (`✓ 8/24h ▲ 🔁26 AVG = 5.2/day`, then `working N, claimed M` = the autopilot's running cycles and the tasks its clones have claimed, shown while something is claimed, as a warning (amber in the band, the group colour in details) when more are claimed than worked on, then `AP 32 ▂▃▅▆▇▅* /wk` = merges per week; without the `working N, claimed M` cell the row is 48 columns, so the trend stays on it from 60 terminal columns up, and with it (when shown) from 84)

The lower group (session, amber), last:

- `SESSION` `CONTEXT` (bar and percent LEFT), the bus (name, sent and received counts, unread), your last prompt time, then the subscription limits (the `DAY` and `WEEK` lines)
- `WORK` everything the autopilot does not run: READY / WORKING counts only jobs without the `autopilot` flag, then `🅿️ N` parked jobs, `threads 🙋 📂 🅿️` thread counts (waiting on you, open, parked; hidden without threads) and the finished cell `✓ n/24h AVG(28d) = m/day` (tasks finished in the last 24 hours, with the 28-day average per day, from the journal), groups joined by `|`. The one-row band's READY / WORKING still counts every running job
- `RELEASE` the plugin's GitHub address, the version, and the count of unreleased commits
- `LEDGER` this session's ledger.md as a full absolute path (clickable); each session has its own, so replies no longer end with a `Ledger:` line

There is no separate trend section: each weekly sparkline with its change ends its section's line, and a section with only a trend shows just that.

A row too long for the terminal wraps onto an indented line; nothing is cut. A section with nothing to say is left out.

## web | dashboard, browser

A live web page with what `/hud details` shows, one column per live session of this profile, for a browser on this machine only.

- `/hud web on [--port N]` starts it and prints `http://127.0.0.1:47615/` (the default port; another profile's server moves it to the next free one, `--port` picks one). From any session of the profile it is idempotent: already running, it says so and prints the URL. `/hud web off` stops it, `/hud web status` says whether it runs, `/hud web open` opens it in your browser.
- The page refreshes every 2 seconds: clone and task, CI, queue, autopilot, usage, that session's ledger (WORKING, Next, Parked) and the version. New sessions appear and ended ones disappear on their own. It is read-only and shows only an allowlist of fields; tokens and file contents never appear.
- It listens on 127.0.0.1 only. It belongs to the profile: it stops by itself only when no live session of the profile is left (checked every 30 seconds, two misses in a row), not when the session that started it ends. Work and home profiles keep separate servers and ports.
- Source: `hud-data.sh --json`, cached for 2 seconds. State folder: `<profile>/state/ccxp-hud-web/`.

## config

`/hud config` prints the effective configuration (read-only): the files read, each setting with its value, default and source, what is switched on or off, watched repos, refresh intervals and the cache and state folders. `/hud config edit` (or `/hud config <workflow url>`) opens the dialog that writes the `ci`, `version` and `queue` keys. Settings live in `~/.claude/ccxp-hud.json` (honours `CLAUDE_CONFIG_DIR`) with an optional `<project>/.claude/ccxp-hud.json` on top; a missing or malformed file means defaults.
