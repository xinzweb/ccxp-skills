// Types and $.state contract of the ccxp-hud mod (hud/register.tsx). The
// contract must be self-contained, so the shared shapes are defined here and the
// module's files import them from '../types'.

export type Field = 'repo' | 'branch' | 'task' | 'ap' | 'ctx' | 'jobs' | 'ci' | 'rate' | 'lastat' | 'ver' | 'queue' | 'nightly' | 'rca' | 'hub' | 'issues' | 'kpi' | 'bus' | 'local'

/** Which CI run the band shows; unset (undefined) means no CI segment. */
export type CiConfig = {
  /** Workflow file name (e.g. `nightly.yml`) or numeric id. Required. */
  workflow: string
  /** Branch to look at; undefined means the repo's default branch. */
  branch?: string
  /** `owner/repo`; undefined means the current repo. */
  repo?: string
  /** `false` hides the ETA on a running run; undefined (the default) shows it. */
  eta?: boolean
}

/** Where the queue cell reads dev/TODO from: the repo's default branch on origin (default; git object reads, no checkout) or this clone's working tree (opt-in). */
export type QueueSource = 'working-tree' | 'default-branch'

export type QueueConfig = {
  source: QueueSource
}

/** Customer-issue stats cell source (opt-in): the GitHub issues of `repo` (`owner/name`); `ghConfigDir` is the gh config dir (account) to read them with. */
export type IssuesConfig = {
  repo: string
  ghConfigDir?: string
}

/** Details-view row groups: top (CI, RCA, SUPPORT), session (SESSION, WORK, RELEASE, LEDGER), repo (CLONE, HUB, QUEUE, AUTOPILOT). */
export type DetailGroup = 'top' | 'session' | 'repo'

export type HudConfig = {
  enabled: boolean
  userMessage: boolean
  band: boolean
  userBorder: string
  userColor: string
  fields: Field[]
  pollSeconds: number
  ctxWarn: number
  ctxCrit: number
  /** Show the ccxp-skills version segment (`ccxp 5.0.0`, plus `→ 5.1.0` when newer is released); default true. */
  version: boolean
  /** CI segment source; undefined (the default) hides the segment. */
  ci?: CiConfig
  /** Queue cell source; undefined means `{ source: 'default-branch' }`. A project file's value replaces the user file's. */
  queue?: QueueConfig
  /** Customer-issue stats cell; undefined (the default) hides the cell and runs no lookup. */
  issues?: IssuesConfig
  /** Weekly trend sparklines in the queue, issues and autopilot cells (see "Weekly trends" in hud/README.md); undefined means on, `false` hides them and stops the lookup. */
  trend?: boolean
  /** Minutes an alert may stay `reported` or `unhandled` before the RCA data counts it as unhandled (0 to 1440); default 30. */
  rcaGraceMinutes: number
}

/** Rolling-24h and lifetime autopilot progress (`autopilot-state.sh stats`); absent when there is nothing to show. */
export type ApStats = {
  /** The history log has at least one entry. */
  has_history: boolean
  /** merged_24h/cycles_24h are an estimate from the state's calendar-day counters (the log does not cover the whole window; can be too high or too low); false = exact. No trend arrow is drawn for an estimate. */
  approx: boolean
  merged_24h: number
  cycles_24h: number
  /** Lifetime merged tasks per 24 h. */
  avg_merged_24h: number
  /** merged_24h against the average at one decimal: up = better (green arrow), down = slower (red arrow), flat = same (no arrow). */
  trend: 'up' | 'down' | 'flat'
}

/** The autopilot's EFFECTIVE parallelism settings (`autopilot-state.sh config-show --json`); the HUD never re-derives defaults or clamps. */
export type ApConfig = {
  /** Cycles allowed at the same time. */
  max_dop: number
  /** Slots kept back from routine picks; null until the autopilot knows the key (then max_dop is shown alone). */
  reserved_slots: number | null
  /** `override` (set in the autopilot's config.json) or `default`. */
  source: 'override' | 'default'
  /** the autopilot's config.json exists. */
  file: boolean
  /** Opt-in quota steering (`effective-dop --json`): present only while it lowers the effective max_dop (reduced) or pauses new dispatch (floor). */
  quota?: { state: 'reduced' | 'floor'; effective: number }
}

export type Autopilot = {
  status: string
  prefix: string
  elapsed_hr: number
  requested_hr: number
  stuck: number
  cycle: number
  last_outcome: string
  last_task: string
  stuck_reason: string
  stop_reason: string
  /** Tasks merged this run; 0 for state files written before the field existed. */
  merged: number
  /** Epoch seconds of the next loop wake (`next_wake_at`); 0 when absent or unparseable. */
  next_wake_at: number
  /** A cycle is running (`busy_since` set and under 3 h old). */
  busy: boolean
  /** Task id the running cycle drives (`current_task`); "" when idle or not recorded. */
  current_task: string
  /** Parallel cycles running (`max_dop` > 1); 0 when none, 1 for a single cycle. */
  busy_slots: number
  /** Of busy_slots, the cycles in routine slots (not marked urgent); they alone count against the routine limit. */
  busy_routine: number
  stats: ApStats | null
}

/** Tasks finished in the rolling last 24 h and the rolling 28-day average per day, counted from dev/JOURNAL (`journal-stats.sh`); absent when the repo has no journal task entry. */
export type JobStats = {
  finished_24h: number
  /** Tasks finished per day over the last `window_days` days. */
  avg_finished_day: number
  /** 28, or the journal's own span in days when it is younger than 28 days (numerator and divisor cover the same days). */
  window_days: number
  /** finished_24h against the average at one decimal: up = busier (green arrow), down = quieter (red arrow), flat = same (no arrow). */
  trend: 'up' | 'down' | 'flat'
}

export type Ledger = {
  running: { job: number; title: string; flags: string }[]
  /** Jobs the usage-mode gate refused and `ledger.sh queue` holds (never counted in `running`); absent or 0 = none, and on older helpers. */
  queued?: number
  lifetime_jobs: number
  stats: JobStats | null
  /** Parked items; the HUD shows only the count (length). */
  parked: { id: string }[]
  /** Thread counts by state (ledger schema 4 `threads`; closed ones are not counted). Zeros on a v3 ledger; absent on older helpers. */
  threads?: { waiting: number; open: number; parked: number }
  next_job: number
  updated_at: string
  /** Running rows in the whole profile; present only when `running` is filtered to this session (two or more live sessions). */
  running_total?: number
  /** Absolute path of this session's ledger.md (never `~`), resolved like ledger.sh does; `/hud details` shows it on the LEDGER row. Absent on older helpers. */
  md?: string
}

/** The session registry as this session sees it; present only while two or more sessions are live (T20261211-369114). */
export type SessionInfo = { label: string; others: number; other_labels: string[] }

/**
 * Breakdown of dev/TODO/queue.md; every task is in exactly one of ready|blocked|epic|claimed, so those sum to `total`.
 * `blocked` = waiting on a `depends_on` task that is still open.
 */
export type Queue = {
  total: number
  ready: number
  blocked: number
  epic: number
  /** Claimed by another session (not by this clone or the autopilot's dispatch clones); shown only when above 0. */
  claimed: number
  /** Queued tasks claimed by the autopilot's dispatch clones (not a bucket); shown in the AUTOPILOT section as `claimed M` next to `working N` (the busy slots). Absent in an older helper answer = 0. */
  apclaimed?: number
  /** Queued tasks with an external `depends_on:` entry (a human-only condition, never counted as waiting on deps); shown only when above 0. Absent in an older helper answer = 0. */
  needs?: number
  /** Set when the queue was read from origin/<branch> (queue.source `default-branch`): the details cell then reads `📋 44 @<branch> = ...` (the band names it unless it is `main` or `master`). */
  branch?: string
  /** `default-branch` was asked for but origin/<default> was unavailable, so the working tree was read; the cell reads `@wt` (`📋44@wt ...`). */
  fallback?: boolean
}

/** The largest count seen over the last 180 days, the last 30 days and the last 7 days (nested windows; the issues cell). */
export type QueueHwm = { d180: number; d30: number; d7: number }

/** Customer-issue stats (hud-issues.sh): open issues, the open ones not yet delivered, and the max open over 180 / 30 / 7 days. */
export type Issues = {
  open: number
  /** Open issues without the delivered status label; never above `open`. */
  undelivered: number
  /** Absent when unknown; always d180 >= d30 >= d7 >= open. */
  hwm?: QueueHwm
}

/** SynxDB nightly (hud-nightly.sh): red and green days in the last 30 UTC days, and the last 7 days as a strip. */
export type Nightly = {
  /** Days in the last 30 on which some nightly run failed or timed out. */
  red: number
  /** Days in the last 30 on which every counted nightly run succeeded; absent in a cache written before the green count existed. */
  green?: number
  /** Last 7 UTC days, oldest to newest: `+` green day (every run succeeded), `-` red day, `.` no completed run. */
  strip: string
}

/** Ops KPIs (hud-kpi.sh): a fresh `ccxp-kpi/<repo>.json`; every value is optional, at least one is present. */
export type Kpi = {
  /** generated_at of the file, epoch seconds. */
  at: number
  /** ci.green_of_7: green nightly days of the last 7. */
  ciGreen?: number
  /** support.backlog: open support issues. */
  backlog?: number
  /** support.ttfr.p90_hours: time to first response, 90th percentile, in hours. */
  ttfrH?: number
  /** support.ttr.median_hours: time to resolution, median, in hours. */
  ttrH?: number
}

/** RCA state of one Slack failure alert (alerts-due.sh record). */
export type RcaState = 'reported' | 'running' | 'done' | 'unhandled'

/** RCA progress of the Slack failure alerts of the last 7 days (hud-rca.sh, from the local alert-state file; no Slack on the render path). */
export type Rca = {
  /** Alerts in the last 7 days. */
  total: number
  /** Alerts in state `done`; never above total. */
  done: number
  /** Alerts `reported` or `unhandled` for longer than the grace (`rcaGraceMinutes`); never above total - done. */
  unhandled: number
  /** Newest first, at most 20. `run` and `workflow` are empty when unknown; `age` is whole minutes since the alert. */
  items: { ts: string; run: string; workflow: string; state: RcaState; age: number }[]
}

/** The hub cell (hud-hub.sh, from a cache the helper refreshes detached): open tasks across the hub's members, pins, and the first pin. */
export type Hub = {
  /** The hub repo's name. */
  hub: string
  /** Open tasks across the members. */
  open: number
  /** Pins that name an open task; never above `open`. */
  pins: number
  /** The first of those pins, null when there is none. */
  top: { repo: string; id: string; title: string } | null
}

/** One weekly-trend line (hud-trend.sh): `short` for the band, `full` for details. Only the helper's text is ever drawn. */
export type TrendRow = { key: 'queue' | 'support' | 'ap'; label: string; short: string; full: string }
export type Trend = { rows: TrendRow[] }

export type CiState = 'passing' | 'failing' | 'running' | 'unknown'

export type Ci = {
  state: CiState
  /** Name of the repository the run belongs to (`ci.repo`, else the session's clone); absent from an older helper. */
  repo?: string
  /** Epoch seconds the last run was created, 0 when unknown. */
  at: number
  /** Failing only: the failed run's page (`https://github.com/<owner>/<repo>/actions/runs/<id>`), to drill down by hand. */
  url?: string
  /** Only while the newest run is in progress and the helper had >= 3 completed runs to learn from (seconds / epoch seconds). */
  eta?: CiEta
}

/** Typical duration of the workflow's recent successful runs (see `hud/scripts/hud-ci.sh`). */
export type CiEta = { start: number; typ: number; min: number; max: number; n: number }

/** The ccxp-skills plugin version segment; `latest` is set only when strictly newer than `installed`. */
export type PluginVersion = {
  installed: string
  latest: string | null
  /** The plugin's GitHub repo URL from its plugin.json (`https://github.com/<owner>/<repo>`); absent when unknown. */
  url?: string
  /** Commits on the default branch after the installed version's release tag (hud-version.sh); absent when none, unknown or offline. */
  unreleased?: { count: number }
}

/** Unread notes on the cross-account bus (hud-bus.sh, from `bus.sh status --json`): how many and who sent the newest. */
/**
 * The cross-account bus (hud-bus.sh, `_bus/bus.sh info --json`). Only `unread` and `from` are guaranteed (an older helper sends
 * just those, and only while notes are unread); the rest is present when the profile is set up. Counts and names, never note text.
 */
export type Bus = {
  unread: number
  from: string
  /** This session's agent name; absent on an older helper. */
  name?: string
  label?: string
  /** Profile folder's base name. */
  profile?: string
  /** me = this session holds the name; other = another profile holds it; live = a registered session whose id differs (this one after /clear, or a second session); none = no live holder; unknown = no session id. */
  owner?: 'me' | 'other' | 'live' | 'none' | 'unknown'
  /** Another profile is registered under the same name (`send --to <name>` is ambiguous); null when not known. */
  clash?: boolean | null
  sent?: number
  received?: number
  /** Of the notes sent since receipts began: how many the receiver was handed (delivered), how many are still queued, and how many of those have waited past the warning hours (delivery receipts). */
  delivered?: number
  queued?: number
  queued_late?: number
  /** Retention window the counts cover, in days. */
  window_days?: number
  /** The counts may be low: a mailbox file hit the read cap. */
  truncated?: boolean
  /** Other registered agents and when each was last seen (epoch seconds, 0 = unknown). */
  others?: Array<{ name: string; seen: number; alive?: boolean }>
  /** This session's bus address `name/label` and how many sessions of this profile are live (several live sessions on one profile). */
  address?: string
  sessions?: number
}

/** How far the branch is from its remote (hud-behind.sh); absent data (0 behind and 0 ahead, detached, no reference) is null on the helper. */
export type Behind = { behind: number; ahead: number; base: 'upstream' | 'origin' }

/** A job of the local lane: its ledger number, its title and the whole minutes it has waited or run. */
export type LocalJob = { job: number | null; title: string; minutes: number }

/** The local lane (hud-local.sh): the Ollama server on this machine and the read-only jobs run on it. */
export type LocalLane = {
  /** null until the first probe answered. */
  up: boolean | null
  /** The model in memory, '' when none. */
  model: string
  /** Bytes the model uses, null when unknown; `others` = further models in memory. */
  memory: number | null
  others: number
  /** macOS memory pressure level: 1 normal, above it the machine is short of memory; null when unknown. */
  pressure: number | null
  running: LocalJob[]
  queued: LocalJob[]
  doneToday: number
  /** null: not counted (routing switched off), so no share is shown */
  claudeToday: number | null
  /** Why today's Claude jobs went there, `[cause, jobs]`, the most first; only the words of the route log's fixed list. */
  causes: [string, number][]
  failedToday: number
  /** Tokens today's local jobs handled, from the launcher's own numbers; not saved Claude tokens. */
  tokensToday: number
  /** A local job failed in the last hour. */
  failedRecent: boolean
}

export type HelperData = {
  /** Repository name (origin's last path part, else the folder name); always present. */
  repo: string
  task_id: string
  task_title: string
  /** The dependency chain of the claimed task (ids from the task to its first open leaf), null when it has no open dependency. */
  chain: { ids: string[]; depth: number; capped: boolean; cycle: boolean } | null
  branch: string
  worktree: string
  /** The session cwd the helper ran for ('' when unknown). */
  cwd: string
  /** owner/name (or the main worktree's folder name when there is no remote); null outside a git repo. */
  repo_slug: string | null
  /** Working-tree root of `cwd`; null outside a git repo. */
  repo_root: string | null
  /** Short commit id when HEAD is detached, else ''. */
  head: string
  /** Changed tracked files (capped at 99); null when unknown or not a repo. */
  dirty: number | null
  /** gh account of the directory (direnv GH_CONFIG_DIR + hosts.yml, never the token); null when unknown. */
  gh_account: string | null
  /** Name of the clone the `/repo switch` pointer names when the identity fields describe it instead of the cwd clone; null = the cwd clone. */
  active_repo: string | null
  /** Commits behind and ahead of the upstream (or origin's default branch); null when level, detached or unknown. */
  behind: Behind | null
  autopilot: Autopilot | null
  /** The autopilot's effective max_dop and reserved slots; null unless the autopilot is on/paused or a config file exists. */
  ap_config: ApConfig | null
  /** Job ledger (hud/scripts/ledger.sh), null when there is none. */
  ledger: Ledger | null
  /** This session's label and the other live sessions; absent with one live session or no registry. */
  session?: SessionInfo | null
  /**
   * The newest windows of the two usage history logs, newest first (`hud-rate-cache.sh rounds`): the "last round" behind a strip,
   * and the window to keep showing while the engine reports none. Absent without any log.
   */
  rate_rounds?: { five_hour: ReadonlyArray<RateRound>; seven_day: ReadonlyArray<RateRound> }
  /** Throttling mode and per-window runout marker from `agent-pairing/scripts/usage-mode.sh --json` (T20261217-416803); absent when it cannot run. */
  usage_mode?: UsageMode
  /** The local lane; null when the `local` cell is off or there is nothing to say. */
  local?: LocalLane | null
  /** The anchor chip text from the registry record: `anchor`, `anchor · repo` after a /repo switch, `unanchored`; absent without a record. */
  anchor_chip?: string
  /** dev/TODO/queue.md breakdown; null when the repo has no queue. */
  queue: Queue | null
  /** Last run of the configured CI workflow (cached by the helper), null when unconfigured or unknown. */
  ci: Ci | null
  /** Nightly last-7-days strip and 30-day green and red day counts (cached by the helper), null when unknown. */
  nightly: Nightly | null
  /** Ops KPIs from the repo's KPI file; null when the file is missing, unreadable or older than 2 days. */
  kpi: Kpi | null
  /** RCA progress of the Slack failure alerts (local alert-state file); null when there is nothing to show. */
  rca: Rca | null
  /** Hub overview (open tasks across members, pins, top pin); null when no hub is configured or nothing is cached yet. */
  hub: Hub | null
  /** Customer-issue stats; null when not configured or unknown. */
  issues: Issues | null
  /** Weekly trend lines (cached by the helper); null or absent when off or unknown. */
  trend?: Trend | null
  /** Unread cross-account bus notes; null when the bus is off for this profile or nothing is unread. */
  bus: Bus | null
  /** Installed ccxp-skills version and the newer released one (hud-version.sh), null when off or unknown. */
  plugin: PluginVersion | null
  /** Epoch seconds of the session's last submitted prompt, 0 when unknown. */
  last_input_at: number
}

export type Jobs = { running: number; waiting: number; failed: number }

/** One usage window of the history log: its reset time (epoch seconds), its samples (`t` = slot start epoch s, `u` = percent used) and, for the window `rate-limits.json` holds, the newest percent `u`. */
export type UsageColour = 'GREEN' | 'AMBER' | 'RED'
/** One window of `usage-mode.sh --json`: `p` is the runout marker in cells (10 = at or past the window end), `runout_h` hours from now (absent: never). */
export type UsageModeWindow = {
  label: 'DAY' | 'WEEK'; known: boolean; used: number; p: number; cell: number; fill: number; colour: UsageColour; runout_h?: number
  /** The accepted reading of the rate cache: its reset time and when a response last brought or confirmed it (epoch seconds, 0 unknown). */
  resets?: number
  as_of?: number
  /** When the reading last changed, and whether hours of responses have left it unchanged since. */
  since?: number
  stuck?: boolean
}
export type UsageMode = { mode: UsageColour; windows: ReadonlyArray<UsageModeWindow> }
export type RateRound = { r: number; s: ReadonlyArray<{ t: number; u: number }>; u?: number }

export type Snapshot = {
  helper: HelperData | null
  /** Context left, 0-100, or null before the first reading. */
  ctxLeft: number | null
  rateUsed: number | null
  /** Epoch seconds when the 5-hour window resets, or null when the engine does not say. */
  rateResetsAt: number | null
  /** When a response last brought or confirmed this session's 5-hour and 7-day readings (epoch seconds; 0: found already there). */
  rateAsOf?: number
  rate7AsOf?: number
  /** 7-day window: percent used and reset epoch seconds (null when the engine reports no such window). */
  rate7Used: number | null
  rate7ResetsAt: number | null
  /** Usage samples of the live 5-hour window, one per 15-minute slot (`t` = slot start epoch s, `u` = percent used); absent or empty means no samples yet. */
  rateHistory?: ReadonlyArray<{ t: number; u: number }>
  /** The same for the live 7-day window, one sample per hour. */
  rate7History?: ReadonlyArray<{ t: number; u: number }>
  jobs: Jobs
  /** True when the last helper run failed: the helper part is the previous one. */
  stale: boolean
  /** True for a couple of refreshes after the working repo changed (a `/cd`, or a shell cd). */
  moved: boolean
  /** `$.session.root()` at the last refresh (null when unreadable); the band shows `(root: X)` only when the cwd is outside it. */
  sessionRoot: string | null
}

declare module 'claude-code' {
  interface PluginState {
    'ccxp-skills': { snapshot: Snapshot; config: HudConfig; details: boolean }
  }
}
