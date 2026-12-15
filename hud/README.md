# ccxp-hud

A Claude Code **mod** that ships inside the `ccxp-skills` plugin, **on by default**.

- **Prompt rows**: your own prompts get a colored left bar (`quote` border) and yellow text (`USER_TEXT_COLOR` in `config.ts`; the renderer honours `NO_COLOR`); the agent's replies, task notifications and peer messages are left alone.
- **Status band** above the prompt: a main row, plus a top row for CI when `ci` is set (red and highlighted when failing), the `DAY` and `WEEK` usage rows with `rate` on, and the trend row; in one of two modes (autopilot on / off). It names the repo you are working in (following `/cd`), colours context left, and shows a READY / WORKING jobs indicator. The HUD replaces the retired `statusline-setup` skill and its `statusLine.command`; the band is the only status line.
- **`/hud`**: `on | off | status | details | config [edit] | help [topic]`. A bare `/hud` (no argument) or an unknown one only prints the status line and usage; it never opens a dialog or writes. `/hud help` explains every cell (colours, markers, where its data comes from); `/hud help <topic>` explains one, e.g. `/hud help bus` or `/hud help ci`. The text lives in one file, [`hud/HELP.md`](HELP.md) (`tests/hud_help.bats` fails when a cell has no section there), so this README holds the detail and HELP.md the plain-words meaning. `/hud config` prints the effective configuration, read-only (files read and whether they exist, each setting with value, default and source, cells on and off, watched repos, refresh intervals, cache and state folders); `/hud config edit` (or `/hud config <url>`, quoted or not) opens the dialog that asks for a workflow URL, the fill colour, whether to show the version cell and where the queue is read from, and writes them (see below). `details` is a toggle: it expands the band into labeled sections (CI and SUPPORT, then a session group and a repo group, see "`/hud details`"), one row each (run it again to collapse). `/hud pane` was retired: it was a static side pane, `details` updates with the band.

## Turn it off (without uninstalling ccxp-skills)

- `/hud off` (writes `"enabled": false` to the file below), or edit it yourself.
- Takes effect within `pollSeconds` (default 15) with no reload; `/hud off` is immediate.
- Whole mods off: `disableAllHooks`, `--safe-mode`, or an org's `allowManagedModsOnly`.

## Config

User file `~/.claude/ccxp-hud.json` (honours `CLAUDE_CONFIG_DIR`), optional per-project `<project>/.claude/ccxp-hud.json` on top. Missing or malformed means defaults (on).

| Key | Default | Notes |
|---|---|---|
| `enabled` | `true` | master switch; `false` makes every hook a pass-through |
| `userMessage` | `true` | prompt-row styling |
| `band` | `true` | status band |
| `userBorder` | `quote` | `single`, `double`, `round`, `bold`, `singleDouble`, `doubleSingle`, `classic`, `quote`; else no border |
| `userColor` | `suggestion` | a theme key or a hex colour |
| `fields` | `repo,branch,task,ap,ctx,jobs,queue,nightly,rca,hub,issues,kpi,bus,ci,lastat` | switches cells on or off; the mode decides which can appear (see below). `repo` carries the branch, so `branch` only shows when `repo` is not listed. `jobs` is the READY / WORKING cell (below), not the old `jobs run N · park · tot` line. `lastat` shows `you HH:MM` (date added when not today) from the last prompt this session submitted; it needs the timestamp-only UserPromptSubmit hook `hud/scripts/last-input-hook.sh` registered (see "Last-input hook" below), otherwise it stays hidden. `queue` is the queue cell (below). `hub` is the hub cell ("Hub cell"), drawn only when a hub is configured. `rca` is the RCA done/total cell for Slack failure alerts (red when one is unhandled past `rcaGraceMinutes`; hidden without alert data). `nightly` is the nightly last-7-days strip and 30-day green and red day counts cell ("Nightly cell"). `issues` is the customer-issues cell ("Customer issues cell"), drawn only once the `issues` key below is set. Also `rate` (your subscription limits left and when they reset, on two lines of their own, see "Subscription limits lines"; an opt-in extra). The retired `last` and `cost` are ignored (the owner retired the API-equivalent cost cell on 2026-11-24). An old explicit `fields` list without `repo`/`jobs`/`queue`/`nightly`/`ci` hides those cells until you add them (and one that still names `jobs` now gets the new indicator) |
| `ci` | unset (no CI cell) | `{ "workflow": "<file or id>", "branch": "<ref>", "repo": "<owner/name>", "eta": false }`; only `workflow` is required. `eta` (default on) shows the finish estimate on a running run, see "CI ETA" below; only an explicit `false` turns it off. `branch` defaults to the repo's default branch, `repo` to the current repo. A bare string is a workflow. Invalid values (spaces, shell characters, bad `owner/name`) mean no CI cell. A project file's `"ci": null` switches a user-level `ci` off for that project. `/hud config` writes it for you from one workflow URL (repo and workflow derived; `branch` only when the URL carries one) |
| `fillColor` | `gray` | colour of the always-on fill bar (see "Fill" below): `gray`, `blue`, `green`, `yellow`, `purple` or a `#rrggbb` hex; `/hud config` writes it. An old `fill` key is ignored |
| `version` | `true` | shows the ccxp-skills version cell (see "Version cell" below); `false` hides it and stops the lookup. It is its own key, not a `fields` entry, so an old explicit `fields` list still shows it. `/hud config` writes it |
| `trend` | `true` | the weekly trend row (queue, support, autopilot), see "Trend band"; `false` hides it and stops its lookups. Its own key, not a `fields` entry, so an old explicit `fields` list still shows it |
| `queue` | unset (= `default-branch`) | `{ "source": "default-branch" \| "working-tree" }` (a bare string works too): where the queue cell and its counts read `dev/TODO` from, see "Queue cell". `default-branch` (the default) reads the repo's default branch on origin (git object reads only, after a detached fetch of that one branch), so a clone that is behind still shows what GitHub has; `working-tree` is the explicit opt-in for this clone as it is on disk (the old default). A project file's `queue` replaces the user file's; a project `"queue": null`, or an invalid value, drops the setting and means the default (`default-branch`), so the only way to force `working-tree` is to write it. An unknown value means `default-branch`. `/hud config` writes it |
| `issues` | unset (no cell, no lookup) | `{ "repo": "<owner/name>", "ghConfigDir": "<dir>" }`; only `repo` is required (a bare `"owner/name"` string works too). Turns on the customer-issues cell for that GitHub repo (the support repo, e.g. `Synx-Data-Labs/synxdb-support`), see "Customer issues cell". `ghConfigDir` (optional, an absolute path or `~/...`) is the `gh` config dir, i.e. the GitHub account, the lookup runs under; unset = `gh`'s default. Invalid values mean no cell. A project file's `issues` replaces the user file's; `"issues": null` switches it off. Hand-edited (`/hud config` does not ask for it) |
| `ciJobCap` | `6` | not a HUD setting: the ccxp-agent's "CI failure response" cap on investigation jobs per turn, read by `agent-pairing/scripts/ci-job-cap.sh` from the user file only. A positive integer; env `CCXP_CI_JOB_CAP` wins over it; an invalid value means the default. Sibling, separate setting: `CCXP_ALERTS_CAP` (Slack alerts, default 3) |
| `rcaGraceMinutes` | `30` | minutes a Slack failure alert may stay `reported` or `unhandled` before the helper's `rca` data counts it as unhandled; a whole number from 0 to 1440 (rounded and clamped; a non-number is ignored). The helper reads only the local alert-state file the ccxp-agent writes (`alerts-due.sh record`, see `agent-pairing/alerts.md`): no Slack, no network. The `rca` cell draws it (`RCA 3/5`, red while any alert is unhandled past the grace) |
| `pollSeconds` | `15` | minimum 5 |
| `ctxWarn` / `ctxCrit` | `75` / `50` | context-LEFT colour thresholds, see "Colours" below. Defaults were `40` / `15`; a value you set yourself is kept, but the red boundary is now strict (red AT `ctxCrit` and below, was below) |

Example, in a repo whose nightly orchestrator workflow is `nightly-orchestrator.yml` (`<project>/.claude/ccxp-hud.json`):

```json
{ "ci": { "workflow": "nightly-orchestrator.yml" } }
```

## Modes and layout

The mode is picked automatically: **AP on** while autopilot is on (working, backing off, idle or capped all count; paused counts and is marked), **AP off** otherwise (`/autopilot off`, an old-format state file, or none). The band has one main row at every width. Around it, each on its own row and only when there is something to show: CI on top (`ci` configured and answered, see "CI cell"), the `DAY` and `WEEK` usage rows below (`rate`, see "Subscription limits lines"), then the trend row (see "Trend band"). Cells with nothing to say are dropped, never padded.

| Mode | Row |
|---|---|
| AP off | `acme/widgets @ main* \| T<id> <task slug> \| WORKING (2) \| queue 44 = 30r 6w 3x \| you 09:05` (no AP cell, no ctx) |
| AP on | `AP 2/6h 3 loops ✓2 merged \| last 24h: 8 merged ▲ / 26 loops · average 5.2/day \| queue 44 = 30r 6w 3x \| ctx 64% ▓▓▓▓▓▓░░░░ \| WORKING (2) \| you 09:05` (no repo or task); paused reads `AP ⏸ paused 2/6h ...` |

With `ci` set, CI is alone on a row above the main row (AP on, red CI shown; the mock is drawn with `[ ]` where the row is reverse video):

```text
[ CI (nightly.yml) ✗ failing 10-28 (2h ago)                                                    ]
 AP 2/6h 3 loops ✓2 merged │ last 24h: 8 merged ▲ / 26 loops · average 5.2/day │ queue 30/44 │ ctx 64% │ WORKING (2)
```

- Main row order: AP, the max_dop cell (when the config is known), the 24h cell, then queue (so AP and queue always share a row), then nightly, then issues (when configured), then ctx, jobs, last input, version. Queue is never on the CI row.
- No `ci` (or no answer yet): the main row and the rows under it, no CI row.

| Width | Tier | AP | ctx |
|---|---|---|---|
| < 70 | tiny | `AP 2/6h 3L ✓2` | `ctx 64%` |
| 70-99 | compact | `AP 2/6h 3 loops ✓2` | `ctx 64%` |
| >= 100 | wide | `AP 2/6h 3 loops ✓2 merged` | `ctx 64% ▓▓▓▓▓▓░░░░` |

- Tiers only set how detailed the AP and ctx cells start (the CI row always starts full). When the row is still wider than the terminal, cells shrink or go in this order: last input (`you`), `WORKING (N)` loses its count, task slug (the task ID stays), repo cell detail (worktree, account, then owner and long names), task ID, then the repo cell loses its branch. AP on: last input, ctx meter, jobs count, the 24h cell (spelled out, then shorter, `avg` only in the last two forms), AP words, the max_dop cell (dropped whole), then ctx, then the 24h cell, then the version, and last the stalled cell (below), which only exists while the loop is overdue. Repo (or AP) and jobs stay longest.
- The subscription usage (`rate`) is not a cell of that row: it has its own lines below it, see "Subscription limits lines".
- `READY` has one form; `WORKING (N)` becomes `WORKING` when narrow.
- The AP elapsed/requested pair keeps its `h` so `2/6h` cannot read as loops.
- **max_dop cell** (AP on, right after the AP cell, switched by the `ap` field): the autopilot's effective parallelism so the current config is visible. Band: `dop 8/16` = running cycles (the state file's fresh `slots`, helper field `busy_slots`) out of `max_dop`. Neutral colour; warning colour when the running ROUTINE cycles are at the routine limit (`max_dop` less the reserved slots, all of `max_dop` when the autopilot has no `reserved_slots` key; cycles marked urgent run in the reserved slots and are left out of that count, helper field `busy_routine`; also warning-coloured when every slot is taken, running at or above `max_dop`, so both cases where `autopilot-state.sh routine-free` is 0 show; nothing running is never capped; the number shown, `8` in `dop 8/16`, counts all running cycles); `dop 8/6` (max_dop lowered under 8 live cycles) is warning-coloured too. One form only: on a narrow row it is dropped whole, after the AP cell reached its shortest form (`step:ap` twice) and before the ctx cell (`drop:dop`). Details spells it out on the first AUTOPILOT line: `max_dop 16 (14 routine + 2 reserved) · 8 running` (`max_dop 16 · 8 running` while there is no reserved key; `(limit lowered)` after the running count when it exceeds `max_dop`; with the autopilot off but the autopilot's `config.json` present it is the dim `max_dop 16`). With the opt-in quota steering on (`quota_steer`, see `autopilot/parallel.md`) and lowering the value, the band shows `dop 1/3` (running over the effective value, warning colour) and details adds `· quota reduced: effective 8` or `· quota floor, new dispatch paused: effective 3` (`quota` in `ap_config`, read live from `autopilot-state.sh effective-dop --json`, not cached). Silent when the autopilot is off and no config file exists. Data: helper field `ap_config` `{max_dop, reserved_slots, source, file}` from `autopilot-state.sh config-show --json` (`sl-autopilot-config` in `hud/scripts/hud-lib.sh`; effective value, default or override, nothing re-derived; `reserved_slots` is null when the autopilot script does not report the key (an older plugin copy), and then `max_dop` is shown alone; read only when the autopilot is on/paused or the config file exists, no network; the call costs about 150 ms, so the answer is cached per repo under `CCXP_HUD_CACHE_DIR` and reused while the config file and the autopilot script are unchanged (compared by `cksum`, so a same-second rewrite or a plugin upgrade is seen), for up to `CCXP_HUD_CACHE_TTL` x 10 seconds, default 600; `0` disables the cache).
- **24h progress cell** (AP on, next to the AP cell, switched by the `ap` field): the last 24 hours as a rolling window (not a calendar day) against the lifetime average per 24 h, so you can see whether productivity trends up. `last 24h: 8 merged ▲ / 26 loops · average 5.2/day` shrinks to `24h: 8 merged ▲/26 loops · average 5.2/day`, `24h: ✓8▲/26L average 5.2/d`, then (the last two forms, also where the terminal is under 70 columns) `24h ✓8▲/26L avg 5.2/d` and `24h ✓8▲`, and drops after the ctx cell; the ctx bar, CI and jobs cells shrink first, so the 24h merged count and the average stay visible from about 80 columns up. The arrow sits right after the 24h merged count: green `▲` = above the average, red `▼` = below, **no arrow** = the same. "Same" = equal when both are compared at one decimal (the average is shown with one decimal, so a whole-number count is the same only as an average that rounds to it, e.g. 5 vs 5.0). No average (no counters and no history) = no cell, so no arrow. The arrow uses the theme tokens `success` / `error`; with `NO_COLOR` the glyph stays and only the colour drops. Data: `autopilot-state.sh stats --json` over the autopilot's `history.jsonl` and the state file's counters (one jq pass, no network). With a stats object the 24 h number always shows. It is exact when the log reaches back over the whole window, or when the state shows no cycle inside it (an exact `0`). While the log is missing or starts inside the window (a repo whose autopilot ran before the log existed, e.g. before 5.6.0, has no log until its first cycle on the new version) and a cycle ran inside the window, it falls back to the state's calendar-day counters (`merges_today` / `cycles_today`, the day of the last cycle) and shows `~8`: an estimate, not a bound (a calendar day can hold work older than the window, miss the earlier-day part of it, or have just rolled to zero), so an estimate carries no arrow until the log covers 24 h. `off`/`start` keeps the baseline. The details view repeats the cell on the second AUTOPILOT line in full (never abbreviated; a narrow terminal cuts the line with an ellipsis).
- **Stalled cell** (AP on, on the band's main row, right after the AP and 24h cells): when the autopilot's `next_wake_at` passed more than 10 minutes ago and it is neither paused nor mid-cycle, the band shows a red (error colour, bold) `stalled 2d` (largest unit only: `stalled 25m`, `stalled 3h`, `stalled 2d`). Within the 10-minute grace nothing shows. It is dropped last, after the version. Details spells the same state out on the AP line (`stalled 2d 16h`, see "`/hud details`"). The grace is `STALL_GRACE_SEC` in `hud/model.ts`.
- `stale` (the helper failed) is a dim tail cell that goes first.

## Repo cell (AP off)

- Shape: `[→ ][⇄ ]owner/name[ (switched)] @ branch[ ↑M][ ↓N]* (wt X) (account) (root: X)`, following the CURRENT session cwd, not the directory Claude was launched in. Outside git it is just the folder name.
  - `owner/name` comes from `origin` (a repo with no remote shows its folder name); `branch` is `detached <sha>` on a detached HEAD.
  - `*` (yellow) = changed tracked files; untracked files are not scanned (slow on big trees). The helper reports the count (capped at 99); the band only shows the mark.
  - `↓N` / `↑M` = commits the branch is behind / ahead of its remote; each shows only above 0, nothing when level, detached, or no reference. Behind is dim under 20 commits (`BEHIND_WARN` in `model.ts`) and yellow from 20; ahead is dim. Narrow bands drop `↑M` first, then both; `/hud details` uses the same cell, so it is the place to read it when the band is cut.
  - `(wt X)` = a linked git worktree; `(account)` = the `gh` account of that directory.
  - Switched clone (`/repo switch`, T20261210-234811): with a valid working-repo pointer naming a clone other than the cwd one, the repo, branch, worktree, dirty, behind/ahead, account and task cells describe THAT clone and the cell leads with a suggestion-coloured `⇄` (the two widest forms add `(switched)` after the name; narrower forms keep the `⇄`). No pointer, or a pointer whose folder is gone or is no longer a repo with `dev/TODO`, means the cwd clone exactly as before. Read-only toward the pointed clone: `git -C`, plain file reads and the same cached behind/ahead and rate-limited detached `git fetch origin` as for any repo, never a checkout; no extra cost beyond the lookups for the other clone. The autopilot, ledger, CI, trend and bus cells stay with the session's own clone. The queue cell follows the same pointer (`queue.active_repo`). A pointer that git cannot read counts as stale. Switching also lights the transient `→` for a couple of refreshes (the working tree changed). Helper JSON: `active_repo` = the clone's name, else null; `repo_root` is the pointed clone then, `cwd` stays the session's.
  - `→` leads for about two refreshes after the working tree changed; `(root: X)` (yellow) shows when a shell `cd` left the session root.
- Behind / ahead (`hud/scripts/hud-behind.sh`, tests `tests/hud_behind.bats`): `git rev-list --left-right --count HEAD...<ref>` against the branch's upstream (`@{u}`, `"base":"upstream"`), else `origin/<default branch>` (origin/HEAD, else origin/main or origin/master, `"base":"origin"`). That reads refs on disk, no network per render.
  - Freshness: at most once per 5 minutes per repo (`HUD_BEHIND_TTL`), one detached `git fetch --quiet --no-tags --no-prune origin` (15 s timeout, `GIT_TERMINAL_PROMPT=0`, lock dir, never blocks a render, skipped without an `origin` remote; a user's own `GIT_SSH_COMMAND`, `core.sshCommand` or `GIT_SSH` is kept, only BatchMode is added to the first two). Opt out with `HUD_BEHIND_FETCH=0` in the environment: the count then moves only when you fetch yourself (the fetch runs git with the repo's own config, like every other git call the HUD makes). It writes remote-tracking refs inside `.git` only (not FETCH_HEAD, no submodule fetch): no pull, checkout, merge, rebase or stash. Only `origin` is fetched: a branch whose upstream is on another remote is counted from that remote's refs as they are on disk.
  - Cache: `${CLAUDE_CONFIG_DIR:-~/.claude}/state/hud-behind/<repo key>.json` (`{tried, ok}`, the attempt time, like the version cache; `HUD_BEHIND_STATE_DIR` relocates it). A failed fetch leaves the refs, so the last answer stays; retry after the TTL.
- gh account: from the session cwd, never the helper's inherited environment. `direnv exec <root> printenv GH_CONFIG_DIR`, else the nearest `.envrc` (`export GH_CONFIG_DIR=...` with `~`, `$HOME`, quotes, `source_up`), else the default gh config; then the `user:` line of `hosts.yml`. The token is never read. Cached 60 s per repo in `${CLAUDE_CONFIG_DIR:-~/.claude}/state/hud-cache/` (the helper's only write besides the CI, version and behind caches); no network. It is what direnv says, not necessarily what a Bash tool call will use.
- Following `/cd`: the mod reads `$.session.cwd()` on every refresh (falling back to the session root), and a 5 s tick refreshes at once when cwd or root changed. A `command.run` hook for `cd` refreshes right after `/cd`; the 15 s poll is the backstop.
- Unverified in a real session: that `session.cwd()` moves on `/cd`, and that `command.run` fires for the built-in `/cd` (the tick covers latency, but not a `cwd()` that never moves; then use `root()`).
- Helper JSON (`hud-data.sh --json`): `repo` is unchanged (name only, always present); `cwd`, `repo_slug`, `repo_root`, `head`, `dirty`, `gh_account` (null outside a repo); `behind` = `{behind, ahead, base}` or null when level, detached or unknown; `plugin` = `{installed, latest}` plus `url` when the manifest names a plain `https://github.com/<owner>/<repo>`, plus `unreleased` (`{count}`, see "Version cell") when commits follow the installed release (null when `version` is off; `latest` = highest known release or null when unknown; the mod compares).
- AP-on rows have no repo cell, same as before.

## Colours

- ctx is context LEFT (100 minus the engine's percent used). Green above 75, yellow above 50 up to 75, red at 50 or less; the boundaries are strict (75 is yellow, 50 is red) and compare the rounded number shown.
- Jobs cell: green `READY` when the job ledger (`hud/scripts/ledger.md`) has no running job, yellow `WORKING (N)` while N run. No ledger, no cell. It reads the ledger, not the engine's agent list.
- Anchor chip (T20261212-121402): when this session has a registry record, the jobs cell starts with its anchor, plus the active repo after a `/repo switch` when it differs: `pointer · lsc-pa · WORKING (2)`; the anchor alone otherwise, and `unanchored` for a record whose anchor was refused. The helper emits `anchor_chip` from one read of the record file (`sl-anchor-chip`, no `session.sh` spawn); no record, no chip.
- Session view (two or more live sessions in the profile registry, `_session/session.sh`): the jobs cell shows only this session's rows and gets the session label chip and `+N other sessions`: `ccxp-skills · WORKING (2) · +1 other session`; it shrinks to `ccxp-skills · WORKING (2) · +1`, `ccxp-skills · WORKING`, then today's plain cell. `/hud details` adds a `session <label> · +N other sessions (labels)` line and `profile total: M running` beside the WORKING count. Rows kept: this session's, legacy rows with no session, and rows of a dead session on this repo; rows of another live session are hidden. With one live session, no registry, or an unknown caller the output is exactly as before. The helper (`hud-data.sh`) adds `session` and `ledger.running_total` only in the two-session case; the registry read is one `session.sh list` call limited to 2 s.

- Theme tokens only (`success`, `warning`, `error`), no escape codes: themes and `NO_COLOR` keep working.

### Finished tasks cell (jobs line)

- Where: the jobs line of `/hud details` (the one-row band keeps `READY` / `WORKING (N)`): `READY │ parked 2 │ last 24h: 8 tasks finished ▲ / 28d average 9.3/day`. Only these two figures show: no lifetime average, total, jobs-started count or first-entry date.
- Unit: tasks FINISHED, counted from the journal of the repo the HUD describes (the active repo after `/repo switch`, else the cwd clone), read from `origin/<default branch>` with git object reads (no checkout, no network; no remote ref reads the working tree). A task entry is `dev/JOURNAL/YYYY-MM-DD-T<id>-<slug>.md`, or the same under `dev/JOURNAL/archive/YYYY-MM/` (a month `/journal-compact` moved); a digest (`YYYY-MM-digest.md`) and a note without `T<id>` never count, and a name counts once.
- `n` = tasks whose journal entry reached `origin/<default>` in the rolling last 24 hours (the add-commit time, earliest per name, so a compacted entry keeps its original time). A shallow clone has no usable commit times: it counts entries dated today instead. An entry dated more than three days ago but merged in the last 24 h is not seen.
- `m` = entries dated in the last 28 local days (today and the 27 before) divided by 28. A journal younger than 28 days divides by its own span in days and the label says so (`9d average`), so the numerator and the divisor always cover the same days. The average counts by the entry's date, the 24 h figure by merge time, so an entry dated yesterday and merged today is in today's 24 h figure.
- Same conventions as the AP 24h cell: green `▲` above the average, red `▼` below, no arrow when equal at one decimal. No journal task entry, no cell.
- Data: `hud/scripts/journal-stats.sh [--json] [--repo <dir>]` (read-only; `LEDGER_NOW` is the test clock; tests `tests/journal_stats.bats`); `ledger.sh stats` delegates to it; `hud-data.sh` adds it as `ledger.stats` = `{finished_24h, avg_finished_day, window_days, trend}` (`hud-lib.sh` `sl-ledger-json`). The start log `ccxp-ledger-starts.log` is still written by `ledger.sh start` but `stats` no longer reads it.

### Queue high watermark (removed)

- The old `max 61/74/83 ▲` block (the queue's largest length in last month / last week / this week, spelled `max 61 last month / 74 last week / 83 this week ▲` in details) is gone from the band and from `/hud details`, and so is `queue.hwm` in the helper JSON: the weekly TREND one-liner (see "Trend band") shows where the queue is heading (owner decision d190, 2026-11-27: "I don't need the max ... last month / last week / this week ... in hud, since we already have the TREND").
- `hud/scripts/hud-queue-hwm.sh` stays as a shared library: the TREND helper and the customer issues cell source it (`sl-hwm-windows`, `sl-hwm-sample`, `_hw-ref`, `sl-run-timeout`). The queue-specific `sl-queue-hwm` is no longer called by `hud-data.sh`, so the queue samples and git backfill are no longer written.

## Trend band

One consistent way to see where the queue, the support issues and the autopilot are heading: one line per domain, weekly buckets, a block sparkline. The band shows a bottom row `trend Queue 172 ▇▇▆▆▅▅* -9 │ Support 5 ▃▅▆▄▃▂* -1 │ AP 32 ▂▃▅▆▇▅* merged/wk` (rows that do not fit are dropped from the right, AP first); `/hud details` has no trend section: each sparkline with its change ends its section's line, after ` │ ` (`▇▇▆▆▅▅* -9` on QUEUE, `▃▅▆▄▃▂* -1` on SUPPORT, `▂▃▅▆▇▅* 32 merged/wk` on the second AUTOPILOT line). `hud/scripts/hud-trend.sh --line` prints the full lines with the flows and the holds series:

```text
Queue   172 ▇▇▆▆▅▅*  -9 vs last wk   (in 14 / out 23)
Support   5 ▃▅▆▄▃▂*  -1 vs last wk   (opened 2 / delivered 3)
AP       32 ▂▃▅▆▇▅*  merged/wk       (holds 52 ▅▆▆▇▇▇* up)
```

- Buckets: Monday-aligned UTC weeks, the last 5 full weeks plus the current partial week (the sparkline's last block, marked `*`). Each sparkline is scaled 0..max of its own series; a week with no data is a `·`.
- Stock and flow: the number is the stock now, the delta compares it with the end of last week, and the parentheses are this week's flow (in 14 / out 23 = -9). AP's number and sparkline are merges per week; the holds series is the autopilot's held tasks per week, with `up`, `down` or `flat` against the last known week.
- Sources, recomputed from history on every refresh:
  - Queue: `git log -p` of `dev/TODO/queue.md` on the default branch (the queue high watermark's ref rule): task lines at each Monday, ids added and closed per commit (a reorder nets to zero).
  - Support: `gh issue list --state all` (`createdAt`, `closedAt`; closed counts as delivered) of the repo in `issues.repo` (project file, then user file); `HUD_TREND_SUPPORT_REPO` overrides it. No repo, no line.
  - AP: the autopilot's `history.jsonl` (merged and cycles per week; `capped` ticks and retired `visit|advance|park` lines are not cycles). Holds cannot be recomputed, so the one stored series is a snapshot line per week in `<state>/hud-trend/holds-<key>.jsonl`, appended only when that week has none (`HUD_TREND_SNAPSHOT=0` skips it).
- Cheap by construction: the helper answers from a cache in `<profile>/state/hud-trend/` (default 10 minutes, `HUD_TREND_TTL`) and starts ONE detached refresh when it is stale (lock dir, git 60 s and gh 20 s timeouts); no network call on a render, and the HUD never waits on gh. The first render of a new repo shows no row until the first refresh lands. A source that is missing or fails leaves its line out of the band (the CLI prints a dash). `HUD_TREND_OFF=1` or `"trend": false` stops all of it.
- Helper JSON (`hud-data.sh`): `trend` = `{"rows": [{"key","label","short","full"}]}` or null; stdin `show_trend` (the mod sends `cfg.trend !== false`). The mod accepts at most three rows with known keys and plain text only.
- CLI, read-only for the repo (`hud/scripts/hud-trend.sh`, tests `tests/hud_trend.bats`): `hud-trend.sh [--line|--table|--hist|--json] [--root DIR] [--support OWNER/NAME] [--gh-config-dir DIR] [--weeks N]`.
  - `--line` (default): the three lines above, a dash for a missing source. `--table`: the weekly numbers, one row per week. `--hist`: a horizontal histogram per series. `--json`: the raw series.

## Hub cell

- What: one view of the hub repo (`dev/HUB.md`, see `repo-conventions`): the open tasks across its members, the pins, and the top pin. Band: `hub 12 open · 3 pins · top alpha:T20261203-000001`. Plain colour (a pin is a ranking, not an alarm). Narrow: `hub 12 open · 3 pins`, then `hub 12 · 3 pins`, then `hub 12`; the top pin is left out when there is none. It sits right after the queue cell and is dropped before the queue cell when the row is too wide.
- Which hub, first hit wins (the same order as `/pin`): env `CCXP_HUB_REPO`, `git config ccxp.hubRepo` of the repo (`owner/repo`), else the repo itself when its `origin/<default>` carries `dev/HUB.md`. None of these: no cell, no state written, never an error. A malformed value is ignored the same way.
- Numbers: `todo-hub.sh --json` of the hub (open tasks of every readable member, pins that name an open task, the first of them as top). The hub clone is the repo itself when it is the hub, else the registry entry for the slug (`/repo scan`); a hub with no local clone gives no cell.
- Never slows the render: `hud/scripts/hud-hub.sh` only reads a cache in `<profile>/state/hud-hub/` (`HUD_HUB_STATE_DIR`) and starts ONE detached refresh when it is older than `HUD_HUB_TTL` (default 300 s, 40 s time limit `HUD_HUB_TIMEOUT`; stamped before the attempt, so a slow or failing pass is not retried every poll). The first render after a fresh start has no cache and draws no cell; a failing refresh keeps the last good cache, but a cache older than `HUD_HUB_MAX_AGE` (default 3600 s) is not shown. Each clone or worktree of a repo keeps its own cache. Read-only for every repo; no fetch, no network.
- Details: `/hud details` adds a HUB row: `hub <name> · 12 open tasks · 3 pins · top <repo>:<id> <title>`.
- Helper JSON (`hud-data.sh`): `hub` = `{"hub","open","pins","top"}` with `top` = `{"repo","id","title"}` or null; the whole key is null without a hub. Tests: `tests/hud_hub.bats` (helper, fixture hub), `hud/pure.test.ts` (cell). Switch: `hub` in `fields` (on by default).

## RCA cell

- What: the RCA progress of the Slack failure alerts of the last 7 days. Band: `RCA 3/5` = 3 of 5 alerts have an RCA done; with `(2 unhandled)` at full width while red. Narrow: `RCA 3/5`, then `3/5`.
- Window: the last 7 days (alerts older than that are not counted).
- Red rule: the cell is red (error colour, bold) while at least one alert is `reported` or `unhandled` for longer than `rcaGraceMinutes` (default 30, see the config table). A `running` alert never counts as unhandled; a `done` one is finished.
- Details: `/hud details` adds an RCA row per alert (run id, workflow, state, age), newest first, at most 10 and then `+N more`; the same red rule colours the state. The CI row keeps the one-line `RCA n/m` summary.
- Source: the local alert-state file the ccxp-agent writes (`alerts-due.sh record`, see `agent-pairing/alerts.md`), read by `hud/scripts/hud-rca.sh`. No Slack, no network on the render path. Helper JSON: `rca` = `{"total","done","unhandled","items":[{"ts","run","workflow","state","age"}]}` (`age` in minutes, at most 20 items).
- No alerts or no state file: no cell and no rows. Switch: `rca` in `fields`.

## KPI cell

- What: the standing ops KPIs, `CI 6/7 · SUP 4 open · TTFR 1.2d · TTR 5d` (details: a line in the SUPPORT section). Misses (CI below 6 of 7, TTFR p90 over 24 h) are yellow with `!`; narrow rows shrink it (`CI 6/7 · SUP 4 · TTFR 1.2d`, `CI 6/7 · SUP 4`, `CI 6/7`), then drop it, after the issues cell and before the bus cell.
- Source: `${CLAUDE_CONFIG_DIR:-~/.claude}/ccxp-kpi/<repo>.json`, read by `hud/scripts/hud-kpi.sh` (no network, no cache, no writes). Fields: `ci.green_of_7`, `support.backlog`, `support.ttfr.p90_hours`, `support.ttr.median_hours`, `generated_at` (ISO 8601 UTC or epoch seconds). Every value is optional (a missing or non-numeric one is skipped); producer definitions live with the producing repo.
- Absent, never an error: file missing or unreadable, not JSON, no usable value, `generated_at` missing, in the future or older than 2 days. Helper JSON: `kpi` = `{"at","ci_green"?,"backlog"?,"ttfr_h"?,"ttr_h"?}` or `null`.
- Overrides and test hooks: `HUD_KPI_DIR`, `HUD_KPI_OFF=1`, `HUD_KPI_MAX_AGE`, `HUD_KPI_NOW`. Switch: `kpi` in `fields` (on by default).

## Nightly cell

- What: the SynxDB nightly at a glance. Band: `nightly +-++.-+ · 30d: 16✓ 14✗`. The strip is the last 7 UTC days, oldest to newest, one character per day (the last one is today): `+` green day (green), `-` red day (red), `.` a day with no completed nightly run (dim). `30d: 16✓ 14✗` counts the last 30 days (today and the 29 before): `16✓` green days (success colour), `14✗` red days (error colour); a zero count is dim. The glyphs `✓` `✗` stay with `NO_COLOR` (only the colour drops). A cache written before the green count existed has no green number and shows `30d: 14✗` until its next refresh (30 minutes). When the row is tight it shrinks, in this order, after the queue cell has shrunk: `nightly +-++.-+ 16✓ 14✗`, then `nightly +-++.-+`, and the cell is dropped only after the queue cell is dropped (the strip and the counts outlast the queue cell). It sits right after the queue cell. Add or remove it with `fields` (`nightly`). `/hud details` repeats it on its own line in full, right after the CI line: `nightly +-++.-+ (last 7 days) · last 30 days: 16 green ✓ / 14 red ✗`.
- Source: `gh run list` for the nightly orchestrator workflow, `Nightly Orchestrator` in `Synx-Data-Labs/synxdb-build-pipeline` (scheduled runs only, `--event schedule`, the latest 100), in `hud/scripts/hud-nightly.sh`. The repo and workflow can be overridden with `HUD_NIGHTLY_REPO` and `HUD_NIGHTLY_WORKFLOW`; `HUD_NIGHTLY_OFF=1` turns the lookup off. Without access to that repo `gh` fails and the cell is simply absent.
- Counting, per UTC day: a day is GREEN when every nightly run of that day concluded success (the whole 24 hours were green); a day is RED when at least one run of that day concluded `failure` or `timed_out`, even if a later run that day succeeded. Cancelled, skipped and still-running runs are ignored; a day with no counted run is neither (a `.` in the strip, in neither count). The counting is the pure function `sl-nightly-count` (a JSON list of runs in, `{red, green, strip}` out; no clock, no network).
- No data (no day of the last 30 has a counted run, `gh` missing, signed out, offline, no access): no cell, and nothing is ever shown as an error.
- Never blocks the band: like the CI cell, the helper answers from an on-disk cache (`${CLAUDE_CONFIG_DIR:-~/.claude}/state/hud-nightly/`) and starts one detached refresh when it is older than 30 minutes (`HUD_NIGHTLY_TTL`, seconds), 10 s timeout, lock dir. The strip is computed when the cache is filled, so after UTC midnight it is up to one refresh (30 minutes) behind. A failed refresh keeps the older answer and is not retried before the next 30 minutes. The JSON from `gh` is untrusted: only two counts and a 7-character `+-.` strip survive.
- Test hooks: `HUD_NIGHTLY_SYNC=1` (refresh in the foreground), `HUD_NIGHTLY_STATE_DIR`, `HUD_NIGHTLY_NOW` (fake epoch). Helper JSON: `nightly` = `{"red","green","strip"}` (`green` absent in an older cache), `null` when unknown.
- Cell missing? Check, in order: (1) an explicit `fields` list in `ccxp-hud.json` (user or project file) that does not name `nightly` hides it (the default list has it; no `fields` key = shown); add `nightly` to the list. (2) The helper has no data: `gh` cannot read `Synx-Data-Labs/synxdb-build-pipeline` or has no scheduled run in the last 30 days (`gh run list --repo Synx-Data-Labs/synxdb-build-pipeline --workflow "Nightly Orchestrator" --event schedule`), or `HUD_NIGHTLY_OFF=1` is set. (3) Width: the cell is dropped only after the queue cell, but on a very narrow terminal both are gone. (4) A plugin update needs `/reload-plugins` (or a restart of the session) before the new cell code runs; the cache file under `${CLAUDE_CONFIG_DIR:-~/.claude}/state/hud-nightly/` shows what the helper last saw.

## Customer issues cell

- What: the customer-issue backlog at a glance, opt-in. Band: `issues 12 open / 7 undelivered · max 18 180d / 15 30d / 12 7d`.
  - `12 open`: open GitHub issues of the configured repo.
  - `7 undelivered`: the open ones WITHOUT the delivered status label (warning colour while above 0, dim at 0). The label is `status:delivered`, read from the customer-support skill's `scripts/label_names.sh` (`CS_L_DELIVERED`); `HUD_ISSUES_DELIVERED_LABEL` overrides it. The customer-support lifecycle keeps exactly one `status:*` label per issue, so "not delivered" is simply "no `status:delivered`".
  - `max 18 180d / 15 30d / 12 7d`: the largest open total over the last 180, 30 and 7 days, nested, overlapping windows (`sl-hwm-windows`; the value in force at the window start counts, the current total counts; warning colour when the total is at its 180-day high).
- Shrinks, in this order, before the queue cell is dropped: `issues 12 open / 7 undeliv. · max 18/15/12` (180d/30d/7d), `issues 12/7`, `issues 12`, then the cell is dropped. `/hud details` repeats it in full on its own line after the nightly: `issues 12 open | 7 not delivered | max open 18 in 180 days / 15 in 30 days / 12 in 7 days`.
- Turn it on: add to `ccxp-hud.json` (user or project file); `issues` is in the default `fields`, an explicit `fields` list must name it:

```json
{ "issues": { "repo": "Synx-Data-Labs/synxdb-support", "ghConfigDir": "~/.config/gh-<account>" } }
```

- Source: ONE read-only `gh issue list --repo <repo> --state all --limit 3000 --json state,createdAt,closedAt,labels` in `hud/scripts/hud-issues.sh`; nothing is written to the repo. Never blocks the band: the helper answers from `${CLAUDE_CONFIG_DIR:-~/.claude}/state/hud-issues/` and starts one detached refresh when that cache is older than 15 minutes (`HUD_ISSUES_TTL`), 20 s timeout, lock dir. The first poll after turning it on shows nothing until the refresh lands. `gh` missing, signed out, offline or without access: the cell is absent (or keeps its older numbers); `gh` output is never shown and only counts survive.
- Watermark: uses the nested 180/30/7-day window logic (`sl-hwm-windows` in `hud/scripts/hud-queue-hwm.sh`, kept for this cell only) with two series in the queue's state dir, keyed by `issues:<repo>`: a history rebuilt on every refresh from each issue's `createdAt` (+1) and `closedAt` (-1), so all three windows are known from the first refresh, and local samples of the open total the HUD saw (append-only, same rotation). Limits: an issue reopened later counts as open since its creation; a repo with more than 3000 issues understates the oldest history.
- Test hooks: `HUD_ISSUES_SYNC=1` (refresh in the foreground), `HUD_ISSUES_STATE_DIR`, `HUD_ISSUES_NOW` (fake epoch, else `HUD_HWM_NOW`). Helper JSON: `issues` = `{"open","undelivered","hwm"?:{"d180","d30","d7"}}`, `null` when off or unknown.
- Cell missing? (1) no `issues.repo` in the config, or an explicit `fields` list without `issues`; (2) `gh` cannot read the repo under that account (`GH_CONFIG_DIR=<dir> gh issue list --repo <repo> --limit 1`); (3) the first refresh has not landed yet (up to a poll); (4) a plugin update needs `/reload-plugins`.

## Bus cell

- What it says: the cross-account bus for this profile, from setup to unread. `bus work · ↑3 ↓5` = this session is agent `work`; 3 notes sent and 5 received in the retention window (the bus's `retention_days`, default 14; `↑~3` when a mailbox file hit the read cap, so the count may be low). With unread notes (warning colour) `bus work · 2 from home · ↑3 ↓5`, then `bus 2 · home`, then `bus 2` (the former cell, now the narrow form). Name clash (two profiles registered under one name, e.g. a renamed `.claude-personal` next to `.claude-work`, both `work`): `bus work · name shared`, then `bus work ⚠`, warning colour, counts left out (they mix both profiles). Hidden when the bus is not set up (no `config.json`, or this profile never registered), unsafe, or `jq` is missing. Details (SESSION): `bus work (home-box) · live receiver · sent 3 · received 5, 2 unread from home, last 14 days · others: home seen 3h ago`; the owner word is `live receiver` (the registered session id is this one), `a registered session is live (id differs)` (this session after `/clear`, or a second session on the profile; the bus cannot tell them apart), `another profile holds this name`, `no live session`, or `session id unknown`.
- Source: local files only, counts and names, never note text. `hud/scripts/hud-bus.sh` runs `_bus/bus.sh status --json` live (inbox size against the saved cursor: unread clears at once after a read) and `_bus/bus.sh info --json` (setup, name, owner, clash, counts, other agents; no lock, no write beyond the bus's one-time `fs.ok` stamp), the `info` part cached for `CCXP_HUD_BUS_TTL` seconds (default 15, `0` disables) under `CCXP_HUD_CACHE_DIR`, keyed by profile folder and session id. `info` reads every inbox plus at most 20 archives of the window, regular files only, each through a byte cap (`BUS_INFO_MAX_BYTES`, default 1.5 MiB); `sent` = notes from this name, `received` = notes to it, both parsed for `from`/`to`/`time`/`id` only. A name clash is the registry entry for the name recording a different profile (`profile_id`, a checksum of the profile path written by the hook that registers the session); an entry from before that field reads as unknown, not as a clash. Only plain names (a-z, 0-9, dash), whole counts, an owner word and ISO times survive. Helper JSON: `bus` = `{"setup","name","label","profile","owner","clash","unread","from","sent","received","window_days","truncated","others"}`, `null` when off or not set up. An older helper that only sends `{"unread","from"}` still draws the old unread cell.
- Off: `bus` out of `fields` (the mod then sends `show_bus: false`). A profile without `<profile>/ccxp-bus/config.json` shows no cell. Spec: `dev/docs/cross-account-bus-spec.md`; the terminal notice per delivery is the hook's `systemMessage` (`ccxp bus: 1 note from home`).

## Version cell

- Shows the installed ccxp-skills version, last in the band, compared with the latest public release:
  - same version: `ccxp 5.1.1 (latest)`, "(latest)" in the `success` colour; narrow: `ccxp 5.1.1 ✓`, then dropped (like the plain form).
  - a newer release: `ccxp 5.1.1 (5.2.0 available)`, the new number in the `suggestion` theme colour (stands out, not loud); narrow: `ccxp ↑5.2.0`, then `↑5.2.0`. The update form is kept almost to the end.
  - latest unknown (lookup not done yet, offline, no tag) or installed newer than latest (dev/prerelease): plain `ccxp 5.1.1` (dim), dropped first when the row is tight. "latest" is never claimed without a successful comparison.
  - `/hud details` shows the plugin's GitHub location as a bare URL first, then the same version text (the full form), on the RELEASE row, (`https://github.com/xinzweb/ccxp-skills`) so a terminal can cmd/ctrl-click it. The URL is the `repository` (else `homepage`) of the plugin's own `plugin.json`, read by the helper; the public URL above is the fallback. It is plain text, not an OSC 8 hyperlink (the renderer draws text only). The one-row band never shows it.
- **Unreleased commits** (`/hud details` only, last on the RELEASE row, same `version` switch): `5 unreleased` = how many commits the default branch (`main`) has after the release tag `ccxp-skills--v<installed>`, as a count in the `suggestion` colour. Only the number: the commit subjects are neither fetched nor shown anywhere (owner decision). Every commit counts (no filtering of `docs(tasks)` or chore commits). Nothing shows (no cell, no placeholder) when the count is zero, the tag or the lookup is unknown, or the machine is offline. Source: the GitHub compare API (`GET /repos/<owner>/<repo>/compare/ccxp-skills--v<installed>...main`, field `ahead_by`) through anonymous `curl` in `hud/scripts/hud-version.sh` (`hvu-json`): no credentials, no `gh`, no git checkout, so it works from the installed plugin cache. The repo is the one from `plugin.json` (the public one by default). Cached in `<state>/hud-version/unreleased.json` for 1 hour with one detached refresh at a time (8 s timeout, lock dir); a failed refresh keeps the last answer for the same version and repo and retries in about 15 minutes; a different installed version or repo never shows the old answer. The band and every render read only the cache, so nothing blocks. Anonymous API calls are limited to 60 an hour per IP; one call an hour is far below that. Helper JSON: `plugin.unreleased` = `{count}`, absent when nothing shows. Test hook: `HUD_UNRELEASED_URL` replaces the request URL (and with `HUD_VERSION_REMOTE` set it is the only way the lookup runs).
- Installed: the running plugin's own `.claude-plugin/plugin.json` (the helper's install dir), a local read.
- Latest: the highest plain `ccxp-skills--vX.Y.Z` tag of the public xinzweb/ccxp-skills repo, via `git ls-remote --tags` in `hud/scripts/hud-version.sh` (no credentials, no `gh`). Prereleases are ignored. Newer/same/older is decided by numeric semver (5.10.0 > 5.9.0), never by string compare. The helper reports the highest known tag as `latest` whatever its relation to installed; the mod picks the wording.
- Same pattern as the CI cell: answers from a cache (`${CLAUDE_CONFIG_DIR:-~/.claude}/state/hud-version/`), at most one detached refresh per 6 hours (8 s timeout, no credential prompt), plus ONE early re-check when the running plugin's `plugin.json` mtime differs from the one the cache was written for (an update or reinstall; the cache stores it as `pm`, an old cache without it re-checks once; at most once a minute, so two live plugin roots sharing the cache cannot ping-pong it), so a release shows right after the update instead of up to 6 hours later. Offline or git missing: the cached answer is kept, the next try is about 15 minutes later, and the cell shows the last known answer (or the installed version alone when there never was one). Only strings matching the tag pattern are ever drawn.
- Squeezing: the plain `ccxp X` goes right after the last-input cell; the update marker is kept almost to the end. `/hud details` shows it on the RELEASE row and never abbreviates it: on a narrow terminal the row wraps onto an indented line (the URL is never dropped, no `✓`/`↑` short label). A terminal too short for all rows says how many rows are hidden on its last row.
- Turn it off: `"version": false` or `/hud config`.
- An update is picked up by `/plugin` (reinstall or update); the cell is information only and changes nothing.

## `/hud config`

- A bare `/hud config` (or `/hud config show`) is read-only and prints the effective configuration. The dialog below is `/hud config edit`, or `/hud config <url>` which supplies the CI answer up front.
- Renamed from `/hud setup` (breaking: `/hud setup` no longer exists and there is no alias). `/hud fill on|off` was removed too: the fill is always on.
- Asks (through the engine's question dialog; type values under "Other"):
  - one CI answer: "Paste a GitHub Actions workflow URL (repo and workflow are derived from it), or none to hide CI." Accepted: `https://github.com/<org>/<repo>/actions/workflows/<file>.yml` (optionally `?query=branch%3A<b>`, which then pins that branch), `https://github.com/<org>/<repo>/blob/<branch>/.github/workflows/<file>.yml`, or a bare workflow file name (repo = the session's repo). Also accepted: `tree/` and `raw/` forms of the file URL, a scheme-less `github.com/...`, and the answer wrapped in quotes, backticks or angle brackets or padded with spaces/newlines. `/hud config <url>` supplies this answer up front and skips the question (the dialog headers stay within the engine's 12-character limit). `none`, `no`, `-` or blank hides CI. A run URL (`.../actions/runs/<id>`) is refused because it does not name the workflow. No branch or repo question: the branch is the repo's default unless the URL names one
  - fill colour: gray (default), blue or green as options; yellow, purple or a `#rrggbb` hex typed under Other (the engine's dialog takes at most 4 options per question)
  - ccxp-skills version cell: show (default) or hide
  - queue source: "Queue source: default branch (the default and recommended) or working tree (opt-in)" (see "Queue cell"; header `Queue source`, 12 characters). `default branch (recommended)` writes `"queue": {"source": "default-branch"}`, `working tree` writes `"working-tree"`; any other answer leaves the key as it is
  - scope: user file or this project's `.claude/ccxp-hud.json`
- An invalid CI or colour answer never aborts the dialog: it is asked again once (naming the rejected value, with an example URL for CI); after a second invalid answer that setting is left unchanged and the dialog carries on, so the colour and scope questions are always reached.
- Shows the resulting `"ci"`, `"fillColor"`, `"version"` and `"queue"` values and the file, and writes only after you pick `write`. Only those four keys are merged in (a skipped one is not touched); other keys are kept. Nothing is written on an explicit cancel or a dismissed dialog ("ccxp-hud config cancelled; nothing written.", with the dialog's reason when it gave one); any other exception reports "ccxp-hud config failed: <reason>; nothing written."

## Subscription limits lines (`rate`)

- Opt-in: add `rate` to `fields`. It shows how your subscription's two usage windows are going, so you can judge whether the current pace will outlast a window before it refills (and how wide to run the autopilot's `max_dop`).
  - `DAY` is the 5-hour window, `WEEK` the 7-day one (the owner's labels, T20261214-821921; for these two lines they replace the "no `5h` label" wording of d166 and d167).
  - The reset time carries its timezone abbreviation (d166); there is no API-equivalent cost (retired).
- Source: the engine's `rate_limits` (the status-line fields `rate_limits.five_hour` and `rate_limits.seven_day`, each `used_percentage` 0-100 and `resets_at` as Unix epoch seconds; the mod reads them as `rateLimits[]` `kind`, `percentUsed`, `resetsAt`). They exist only for claude.ai Pro, Max and Ultra logins and only after the first API response; each window may be absent on its own.
- Where: their own lines in the band, one per window, under the main row and above the trend row. The same two lines are in `/hud details`, on rows of their own in SESSION.

Both windows at 0%, 30% and 100% used (the `%` on screen is what is LEFT; a session with a sample in every past cell):

```
DAY  ▁▁▁▁·   │ ███┃██████ 100% │ reset 22:59 CST
WEEK ▁▁▁▁··· │ ████┃█████ 100% │ reset 2026-12-18 13:55 CST
```

```
DAY  ▁▂▃··   │ █████┃█░░░  70% │ reset 22:59 CST
WEEK ▁▂▃▃··· │ ████┃██░░░  70% │ reset 2026-12-18 13:55 CST
```

```
DAY  ▁▄▇█·   │ ░░░┃░░░░░░   0% │ reset 22:59 CST
WEEK ▁▄▇█··· │ ░░░░┃░░░░░   0% │ reset 2026-12-18 13:55 CST
```

- Layout: `<label> <strip> │ <bar> <pct>% │ reset <clock> <tz>`. The strip start, the `│`, the bar, the percent and `reset` are in the same columns on both lines: the label is padded to 5, the 5-cell DAY strip to the 7 cells of the WEEK strip and the percent is right-aligned in 4.
  - Strip: the %USED level over the window, left edge = last refill, right edge = next refill. 5-hour: 5 cells of 1 hour; 7-day: 7 cells of 1 day (a cell shows the last logged sample inside it, so it can lag the end of that hour or day by up to one log slot; the logs below are finer than the strips). `▁▂▃▄▅▆▇█` on a fixed 0-100 scale (`min(7, floor(used / 12.5))`), dim. A future cell or a cell with no sample is `·` (a gap, never zero); the current cell is drawn from the live reading.
  - Bar: 10 cells, `round(left / 10)` filled, with the pace tick `┃` over cell `clamp(round(timeLeftPct / 10), 1, 10)`, where `timeLeftPct` is the share of the window's TIME still left. Fill shorter than the tick means you are using it faster than the clock. The percent is the share LEFT.
  - Reset: clock time with the timezone abbreviation. `DAY` adds the ISO date when the reset is not today; `WEEK` always has it.
- Narrowing: both lines take the same form, the widest one in which both fit, and keep their labels. The lines are never dropped.

| Form | Example | Needs about |
|---|---|---|
| strip, bar, percent, reset | the examples above | 61 columns |
| bar, percent, reset | `WEEK ████┃██░░░  70% │ reset 2026-12-18 13:55 CST` | 51 columns |
| one fill glyph, percent, reset | `WEEK █  70% · reset 2026-12-18 13:55 CST` | 42 columns |
| percent | `WEEK  70%` | the rest |

- In `/hud details` the lines sit beside the section label, so they need 10 columns more and can be one form narrower than the band. Details never drops to the percent alone: a line that does not fit wraps.
- Tone, one rule everywhere (`usageTone` in `hud/model.ts`, owner: "keep consistent, e.g. red, amber, green"). Each window's bar fill, percent and `runs out in` text take their colour from it; the strip is dim, the label and the reset time use the default text colour:
  - Red (`error`): nothing left, or the burn rate so far would reach 100% before the reset (`rateRunoutSec`: percent used / time elapsed, needs 1% used and 2 minutes elapsed). On the bar: the fill is usually shorter than the tick (both round to whole cells).
  - Amber (`warning`, the existing yellow): not red, and the projected use at the reset (`used / share of the window elapsed`) is above `RATE_AMBER_PROJECTED_PCT` = 80 percent of the limit. A relative margin (red has no such damping beyond the 1% and 2-minute guards above, so a very early burst can read red): no amber noise early in the window (1% used 5 minutes into the 5-hour window projects 60%, green) and it grows with the window (0 points at the start, 10 half way). Exactly 100 projected is amber, exactly 80 is green. To tune the amber zone, change that one constant.
  - Green (`success`): everything else, including no reset time and too little data to project.
- Colour off (`NO_COLOR`): the fill glyph tells the zone, `▓` red, `▒` amber, `█` green (colour on is `█` in all three). Empty cells stay `░`, the tick `┃`. The model gives the fill segment a `plain` text and the renderer swaps it when `NO_COLOR` is set (`plainSegs` in `hud/render.tsx`). Example, red one hour into the 5-hour window: `DAY  ▁▃···   │ ▓▓▓▓▓▓▓┃░░  70% │ reset 22:59 CST`.
- `runs out in 28m` (`1.5h` from an hour) shows exactly when the tone is red and something is left, in `/hud details` only, after the reset time of that line. In the band the red bar and percent carry the warning.
- A window with no reset time is the short text `DAY  58% left` (or `WEEK 66% left`): nothing to place a strip or tick on.
- Timezone: the abbreviation comes from the system timezone (`Intl`), e.g. `CST`, `PST`, `CET`; Asia/Shanghai, Tokyo, Hong Kong, Seoul, Singapore and Kolkata map to `CST`, `JST`, `HKT`, `KST`, `SGT`, `IST`; any other zone with no abbreviation shows its offset (`GMT+5:30`).
- A window the engine does not report has no line; neither window means no lines; a window whose reset time has passed is dropped (the engine drops it too). Never an error.
- The strips come from the logs below, which start when logging starts: there is no backfill, so after an upgrade the `WEEK` strip is mostly `·` and fills over the following week.

### Rate-limit cache file (for the autopilot)

- Only the HUD sees the engine's rate limits, so after each refresh the mod pipes them to `hud/scripts/hud-rate-cache.sh write`, which keeps the latest snapshot in `<profile>/state/hud-cache/rate-limits.json` (`$CCXP_HUD_CACHE_DIR` overrides the folder). It is written whether or not the `rate` cell is on, but not when the engine reports no limits; an unchanged reading is rewritten once a minute to keep `written_at` fresh. The quota is shared by every session of the account and the file is shared too: a write never rolls a window back (within one reset time the higher percentage stays; a later reset time is a newer window), so an idle session cannot overwrite a busy one's numbers. Writes read then rename without a lock, so two sessions writing in the same instant can lose one update (the next write, at most a minute later, repairs it).
- Format (mode 600, replaced atomically through a temp file and rename, no secrets):

```json
{"version":1,"written_at":1738420000,"five_hour":{"used_percentage":23.5,"resets_at":1738425600},"seven_day":{"used_percentage":41.2,"resets_at":1738857600}}
```

- `written_at` is epoch seconds when the HUD wrote it. `used_percentage` is 0-100; `resets_at` is epoch seconds and may be missing. A window that was not reported is absent (never `null`). Values outside range or of the wrong type are dropped before writing.
- Reading: `bash hud/scripts/hud-rate-cache.sh read [--max-age SECONDS]` prints the JSON with already-reset windows removed. Exit 0 ok, 1 no usable file, 2 older than `--max-age` (stale: treat as no data), 3 no live window left, 64 bad arguments. `path` prints the file. Tests: `tests/hud_rate_cache.bats`.

### Usage history logs (for the strips)

- Next to `rate-limits.json`, `write` also appends the five-hour window to `<profile>/state/hud-cache/rate-history.jsonl` (`$CCXP_HUD_CACHE_DIR` still overrides): one line per 15-minute slot and window at most (a new window's first sample is kept even when the old window already has one in that slot), `{"t":<slot start epoch s>,"u":<percent used>,"r":<resets_at>}`. The first sample of a slot wins; the strip's current cell is drawn from the live reading, so the newest cell is never stale.
- The seven-day window goes to a sibling file, `rate-history-week.jsonl`: same line shape, one sample per 1-hour slot, retention 8 days (more than the window; about 9 KB) and the same 64 KiB cap. It is separate so that a session still running an older plugin, which rewrites `rate-history.jsonl` with its 3-day cutoff, cannot cut the weekly history.
- The strips are coarser than the logs: DAY draws one cell per hour and WEEK one per day, each showing the last sample logged inside it (usage only grows within a window, so that is also its highest). Logging is unchanged, so logs written before this density change read as they did.
- Numbers and times only, mode 600. Five-hour retention 3 days (about 13 KB at one sample per slot) and a 64 KiB safety cap (oldest lines dropped first), applied on write. Each file is rebuilt under its own `mkdir` lock and renamed into place; a busy lock skips the sample and never waits (a lock older than a minute is treated as dead; two writers racing for a dead lock can lose at most one 15-minute sample).
- It never breaks the HUD: no cache dir, no `jq`, a stuck lock or a full disk exit 0 silently, same as `write`.
- Reading: `bash hud/scripts/hud-rate-cache.sh history <resets_at>` prints `[{"t":..,"u":..}, ...]`, oldest first, for the samples whose `r` is within 60 seconds of the live window's `resets_at`; nothing (exit 0) when there are none, 64 for a bad argument. `history-week <resets_at>` does the same for the weekly file. The mod runs both after each write (not on the render path) and hands the results to the strips.
- The autopilot contract of `rate-limits.json` and `write|read|path` is unchanged (T20261124-140678 reads the same file). Tests: `tests/hud_rate_history.bats`.

## Fill

- Always on: the band is padded with spaces to the band's width and drawn on a background, so it reads as a solid bar apart from the rest of the output. Every band row is filled (or the detail lines under `/hud details`). A red CI row ignores the fill colour and is drawn in reverse video.
- Width: the engine's `bodyColumns` for the band (the terminal, or the transcript's column beside a docked pane, less the five columns the engine keeps for its `[-]` mark), so the bar ends just before that mark. The band is redrawn by the engine when the width changes.
- Measured in display columns (`hud/fill.ts`): emoji and CJK count 2, combining marks and joiners 0, ANSI codes 0. Content wider than the bar is cut with an ellipsis before padding, so a row never exceeds the width.
- Colour (`fillColor`, default gray) follows the `/config` theme: each named colour has a muted dark tint for `dark*` themes and a pale tint for `light*`, so the cell colours (CI, AP, jobs) stay readable on both. Any other theme (auto, unreadable) uses reverse video. A custom `#rrggbb` is drawn as given on every theme (pick one that suits your terminal). An invalid value means gray.
- Falls back to the plain unfilled row when the width is unknown or under 40 columns. `fillColor` is a plain config key: a project file's value wins over the user file's.

## `/hud details`

Toggles the band between the compact view and the **sectioned view** (this session only; a new session starts collapsed): one labeled row per section, details kept on the row, so a glance finds the group you want. There is no compact variant of the sectioned view; the one-row band is unchanged. **Details is a superset of the band**: every cell the one-row band can show (repo and branch, task, AP and its 24h cell and stalled state, ctx, jobs, queue, nightly, issues, CI, last input, version, rate, stale) has its full-form counterpart in a section; a test (`hud/pure.test.ts`, "details is a superset of the band") pins it, so a new `fields` entry cannot ship without one, and a second test ("every cell of the old details-on output is still present") pins the cell-by-cell inventory of the view this one replaced. It is the same band, so it refreshes live with it (the 15 s poll, each finished turn, `/cd`, and context and limit measurements) and adds no extra `git` or `gh` calls. It ignores `fields` and needs `band` on (otherwise `/hud details` says so).

```
CI        widgets · ✓ passing (nightly, 2h ago) │ nightly +-++.-+ (last 7 days)
SUPPORT   issues 12 open | 7 not delivered │ ▃▅▆▄▃▂* -1
──────────────────────────── session ────────────────────────────
SESSION   context 64% left ▓▓▓▓▓▓░░░░ │ you 12:41 (5m ago)
          DAY  ▁▂▃··   │ █████┃█░░░  70% │ reset 22:59 CST
          WEEK ▁▂▃▃··· │ ████┃██░░░  70% │ reset 2026-12-18 13:55 CST
WORK      WORKING (2) │ parked 2 │ last 24h: 8 tasks finished ▲ / 28d average 9.3/day
RELEASE   https://github.com/xinzweb/ccxp-skills │ ccxp 5.2.0 (latest) │ 5 unreleased
LEDGER    /var/profile/ccxp-sessions/ccxp-skills/ledger.md
───────────────────────────── repo ──────────────────────────────
CLONE     acme/widgets @ main* │ T20261021-354035 Decouple the nightly orchestrator
HUB       hub acme-hub · 12 open tasks · 3 pins
QUEUE     queue (main) 44 = 30 ready | 6 waiting on deps | 3 epics │ ▇▇▆▆▅▅* -9
AUTOPILOT AP on 2/6h 3 loops ✓2 merged │ max_dop 6 · 4 running
          last 24h: 8 merged ▲ / 26 loops · average 5.2/day │ 2 held by autopilot │ ▂▃▅▆▇▅* 32 merged/wk
```

Order (owner, T20261214-821921): CI and support first, then this session, then the repository; each of the last two under its own divider.

A row too wide for the terminal **wraps** onto an indented second line under its cells (a cell stays whole when it fits; a longer cell wraps at its own spaces). Nothing is truncated or abbreviated at any width, and a section with nothing to say is left out. A two-column mode for terminals wider than about 120 columns was considered and skipped (it would complicate wrapping for little gain).

| Row | Shows |
|---|---|
| CI | the CI cell first: `widgets · ✓ passing (nightly, 2h ago)`, the repository it reports (`ci.repo` of the config, else the session's clone, which after `/repo switch` is not the clone on the CLONE row), the state, the ETA while running, the workflow without `.yml` and the age, and on red the run's address (only when `ci` is set; a failing run is drawn red, bold, reverse video: the CI cell itself is highlighted, not the label or the nightly beside it; `✗ FAILING` with `NO_COLOR`), then the nightly `nightly +-++.-+ (last 7 days) · last 30 days: 16 green ✓ / 14 red ✗` (a cache from before the green count shows only `14 red ✗`; see "Nightly cell"). No nightly data, no nightly cell |
| RCA | one row per Slack failure alert of the last 7 days, newest first, at most 10 then `+N more`: `<run id> <workflow> <state> (<age>)`, e.g. `1234567890 Nightly Orchestrator unhandled (2h ago)`. `reported` / `unhandled` is red once older than `rcaGraceMinutes`; `done` is dim. No alerts or no state file, no row (the CI row still carries the `RCA 3/5` summary) |
| SUPPORT | `issues 12 open \| 7 not delivered \| max open 18 in 180 days / 15 in 30 days / 12 in 7 days` (opt-in, see "Customer issues cell"). Then the support trend (`▃▅▆▄▃▂* -1`). No `issues` config or no data and no trend, no row |
| `──── session ────` | a dim divider across the terminal width, above the rows about this session. Drawn only when a row of its group is |
| SESSION | spelled out: `context 64% left ▓▓▓▓▓▓░░░░` (same colours as the band; the band's `ctx` is context LEFT), the `DAY` and `WEEK` usage lines on rows of their own (strip, %left bar with its pace tick, reset time, and `runs out in 28m` when red); see "Subscription limits lines" (hidden entirely when the engine reports no limits, e.g. API-key use), the cross-account bus (`bus work (home-box) · live receiver · sent 3 · received 5, 2 unread from home, last 14 days · others: home seen 3h ago`, warning colour while notes are unread or the name is shared, see "Bus cell"), and `you HH:MM (5m ago)`, the last prompt (needs the last-input hook) |
| WORK | the rest: every ledger row WITHOUT the `autopilot` flag (the autopilot's cycles are the rows flagged `autopilot`, `--flags autopilot` in `ledger.sh`; a job the autopilot starts that is not a cycle, such as housekeeping, has no flag and counts here). From the ledger (no ledger, no WORK row; see "Finished tasks cell"): `READY` / `WORKING (N)` (N counts only the unflagged running rows), `parked N` (the length of the ledger's `parked` array), `threads 2 waiting · 5 open · 1 parked` (ledger schema 4 `threads` counted by state, closed ones left out, zero parts omitted, nothing when there is no thread or on a v3 ledger; the helper adds `ledger.threads` = `{waiting, open, parked}`; thread slugs and job numbers are not shown), `last 24h: 8 tasks finished ▲ / 28d average 9.3/day` (tasks finished, from the journal, not jobs). The running jobs are not listed: the status already shows them. The one-row band's `READY` / `WORKING (N)` is unchanged and still counts every running ledger row, autopilot cycles included, so it can read `WORKING (2)` while this row reads `READY`. `N held by autopilot` shows only in AUTOPILOT |
| RELEASE | the plugin's GitHub URL as a bare, clickable address (the manifest's, else the public one), the version label `ccxp 5.2.0 (latest)` / `(5.3.0 available)`, and how many commits followed the installed release, `5 unreleased` (a count only, never the commit subjects). Only with `version` on; see "Version cell" |
| LEDGER | this session's ledger as a bare absolute path (no `~`, so the terminal makes it clickable): the slot file `<profile>/ccxp-sessions/<anchor>/ledger.md` under per-session isolation, else the legacy profile-wide `ccxp-ledger.md`, resolved the way `ledger.sh` resolves it (`CCXP_LEDGER_FILE` wins). Several ledgers can exist per profile, so this says which one is yours; agent replies no longer end with a `Ledger:` line (`ledger.sh reply --no-footer`). No ledger file, no row |
| `──── repo ────` | a dim divider across the terminal width, above the rows about the repository. Drawn only when a row of its group is |
| CLONE | `owner/name @ branch*` plus worktree, account and `(root: X)` as in the repo cell, the claimed task `T<id> title`, its dependency chain `chain T1 -> T2 -> T3 (depth 2)` (only when it has an open dependency; a cycle or the depth cap is named; details only), and `stale` when the helper answer is old |
| HUB | `hub acme-hub · 12 open tasks · 3 pins · top alpha:T20261203-000001 alpha third`: the hub's open tasks across its members, the pins, the top pin with its title (see "Hub cell"). No hub configured or nothing cached yet, no row |
| QUEUE | `queue 44 = 30 ready \| 6 waiting on deps \| 3 epics` (`queue (main) 44 = ...` in default-branch mode; `\| 2 claimed` appended when above 0; a count of 1 reads singular; same colours as the band; see "Queue cell"). Then the queue trend (`▇▇▆▆▅▅* -9`). No `dev/TODO/queue.md` and no trend, no row |
| AUTOPILOT | TWO lines, only the autopilot. Line 1 is the status: `AP on 2h …` (`AP idle …`, `AP ⏸ paused …`, `AP off` when off or none: then only the max_dop cell, when a config file exists), the max_dop cell (`max_dop 16 (14 routine + 2 reserved) · 8 running`, see "max_dop cell"), then `running` / the stalled cell. Line 2 is the progress, on a continuation line with a blank label column: the 24h cell (which ends in the average), then `N held by autopilot` (the state file's autopilot holds, only above 0, warning colour): `last 24h: 8 merged ▲ / 26 loops · average 5.2/day │ 2 held by autopilot`. Line 2 ends in the autopilot trend (`▂▃▅▆▇▅* 32 merged/wk`) and is left out when it has no cell (no stats, no holds and no trend). Each line wraps on its own in a narrow terminal (never abbreviated). Every cell, colour and threshold is unchanged. There is no next-loop clock or countdown (owner decision d191, 2026-11-27: "I don't need the `next loop ...` information in the HUD"). While a cycle runs the status line shows `running` (`2 cycles running` with parallel cycles; the ledger job numbers are not shown). Past the 10-minute grace the loop is stalled: a red, bold `stalled 25m` (`3h 5m`, `2d 16h`; the band shows the short `stalled 2d`). Paused, running and not-yet-due show nothing; paused and running are never reported as stalled |

- Details never abbreviate a label. Every cell is drawn in its full form (`context`, `last 24h: jobs … average`, and `ready` / `waiting on deps` / `epics` / `claimed`, never `ctx`, `5h`, `r b x` or `queue 30/44`). The short forms belong to the one-row band.
- Rows with nothing to say are left out and none is reserved. The height is capped at the engine's `maxRows`; when the sections (wrapped lines included) do not fit, the last row says how many rows are hidden.
- The VS Code compact status line stays one line.
- The retired `/hud pane` is not an alias: it prints the usage line.

## Notes

- Needs Claude Code 2.1.287 or newer (mods on by default); the mod API is early access and may change.
- Data comes from `hud/scripts/hud-data.sh --json` (bash; keeps the claimant secret out of the mod). The only network use is the cached, detached CI lookup above (and only when `ci` is set), the cached, detached version lookup (`git ls-remote`, at most every 6 hours, only while `version` is on), the cached, detached unreleased-commits lookup (one anonymous GitHub compare request, at most every hour, same switch) and, unless `queue.source` is `working-tree`, and only while a queue exists, the cached, detached `git fetch origin <default>` (at most every 2 minutes); no model or MCP calls.
- Any error inside a hook falls back to Claude Code's own drawing.
- Tests: `claude plugin test .` (units and hook behaviour) and the bats files under "Last-input hook" (bash layer).

## Last-input hook (optional, for `lastat`)

Plugins cannot register a `UserPromptSubmit` hook for you here, so add it once per Claude config dir in `settings.json`. Append to `hooks.UserPromptSubmit`, never replace the array. The hook is timestamp-only (it never reads or stores prompt text) and must never fail a prompt:

```json
"UserPromptSubmit": [
  { "hooks": [ { "type": "command", "command": "bash <plugin>/hud/scripts/last-input-hook.sh" } ] }
]
```

`<plugin>` is the plugin install path (`~/.claude/plugins/cache/ccxp-skills/ccxp-skills/<version>` for a marketplace install, which needs re-pointing after a version bump, or your dev checkout for a `directory` source). This path was `statusline-setup/scripts/last-input-hook.sh` before that skill was retired.

### Keeping reply, ledger and status consistent

- One source: `ccxp-ledger.json`. `ccxp-ledger.md`, the HUD band and the reply tail are all derived from it.
- Reply: the dispatcher pastes `ledger.sh reply` verbatim instead of writing the tail by hand.
- Check: `ledger.sh check <file|->` compares the refs of a draft reply with the file and fails on `MISSING`, `EXTRA` and `NO-CONTEXT` items.
- Liveness: the dispatcher runs `reconcile --alive <n,...>` each turn and `finish <n>` when a job fails or is killed, so a dead job does not stay WORKING. `reconcile --alive-from-agents` adds the live `j<N>-` jobs from `claude agents --json --all` (see `scripts/ledger.md`); a BLOCKED cell from native `waitingFor` is not built yet.
- Decisions: `ledger.sh decision add|supersede|retire|list|show` keeps the owner's standing decisions in `ccxp-decisions.json` (rendered `ccxp-decisions.md`) next to the ledger; `reply`/`render` add a `Decisions:` line before `Ledger:` when any is active (`reply --no-decisions` omits it). See `agent-pairing/decisions.md`.
- Authorization: `ledger.sh authz list|show|set` keeps a yes/no list per capability (`customer_visible_posts`, `tagging`, `pushing_artifacts`, `github_issues_update_close`, `gitlab_issues_update_close`, `delete_data`, `secret_handling`, `spend_money`, `third_party_messages`, `admin_or_bypass`, `install_software_outside_repo`, `owner_accounts_credentials`, `unlisted_other`) in `ccxp-authz.json` (mode 600, atomic) next to the ledger. Everything is `no` (ask) until the owner sets it: `ledger.sh authz set tagging yes --quote "<owner's words>"`. Once the file exists, `reply`/`render` and `ccxp-ledger.md` show an Authorization section after Parked. The ccxp-agent reads it before dispatching a job (`agent-pairing/assets/ccxp-agent.md`, "Consent comes before dispatch").
  - `ledger.sh authz rules` prints (never writes) a stricter native permission-rules fragment from the effective list: `ask` rules for `no` and unlisted keys, a hard `deny` for `admin_or_bypass`, nothing for `yes`, never an allow rule. The list stays the source of truth; adding the fragment to a `settings.json` is an owner action.
  - No rule is mapped for `secret_handling`, `spend_money`, `owner_accounts_credentials`, `unlisted_other`: those stay list-only. Bash patterns match the command text only, so they are a prompt, not a boundary.
  - Not verified (needs a live session): whether `ask` still prompts under `bypassPermissions`, and what `ask` does in an unattended `-p` run. Do not rely on the fragment for either until checked.
- Context: every running, next and parked item needs a context file path; `reply` shows `context: MISSING` and `next add`/`park` warn without `--context`. A context file is named `n<k>-r<job>-t<taskid>-<slug>.md` (parts left out when absent, order kept; job-only `r<job>-[t<taskid>-]<slug>.md`, parked `k<n>-<slug>.md`; legacy `n<k>-j<job>-...` and `n<k>-<slug>[-T<taskid>].md` stay accepted; `next add` warns on stderr when the `n<k>-` prefix is missing; see `scripts/ledger.md`, "Context file naming"). After a rename, `ledger.sh context set <d<n>|n<k>|r<n>|k<n>> <abs path>` repoints the stored context of a Next or Done row, a decision, a running job or a parked item (the file must exist inside the context dir; see "Repointing a context path" there).

The job ledger writer is `hud/scripts/ledger.sh` (calls in `hud/scripts/ledger.md`). It also keeps what a restart needs to resume running jobs (`reconcile`, `resumed`; see the Resume section there). Tests for the bash layer: `bats tests/hud_lib.bats tests/hud_data.bats tests/hud_ci.bats tests/hud_version.bats tests/hud_queue_source.bats tests/last_input_hook.bats tests/ledger.bats`.

## TypeScript tests

- Run `claude plugin test .` from the repo root (not `claude plugin test hud`: the hooks live in `hooks/hooks.json` at the root, so the hud folder alone has no hooks module to load). It runs every `hud/*.test.ts` and `*.test.tsx` and needs no login.
- CI runs the same command in the `hud-ts` job of `.github/workflows/tests.yml`, with the CLI version pinned there.
