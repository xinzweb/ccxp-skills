// ccxp-hud model: pure snapshot + band layout. No `$`, so it is unit-testable.

import { cells as cellWidths, displayWidth } from './fill'
import type { UsageMode, UsageColour, UsageModeWindow, DetailGroup, ApConfig, ApStats, RateRound, Behind, Bus, Autopilot, Ci, CiState, Field, HelperData, Hub, HudConfig, JobStats, Jobs, Issues, Kpi, Ledger, LocalJob, LocalLane, Nightly, PluginVersion, Queue, Rca, RcaState, SessionInfo, Snapshot, Trend, TrendRow } from '../types'

export type { Autopilot, Ci, HelperData, Jobs, Snapshot }

export const EMPTY: Snapshot = {
  helper: null,
  ctxLeft: null,
  rateUsed: null,
  rateResetsAt: null,
  rate7Used: null,
  rate7ResetsAt: null,
  jobs: { running: 0, waiting: 0, failed: 0 },
  stale: false,
  moved: false,
  sessionRoot: null,
}

/** The plugin's public GitHub location, drawn in details when the manifest has none (a bare URL: terminals make it clickable). */
export const PLUGIN_URL_DEFAULT = 'https://github.com/xinzweb/ccxp-skills'
// Keep in sync with hvr-url in hud/scripts/hud-version.sh. Untrusted: only a plain github.com/<owner>/<repo> URL is ever drawn (no escape bytes, spaces or paths).
const PLUGIN_URL_RE = /^https:\/\/github\.com\/[A-Za-z0-9_][A-Za-z0-9_.-]{0,59}\/[A-Za-z0-9_][A-Za-z0-9_.-]{0,99}$/
const VERSION_RE = /^\d{1,9}\.\d{1,9}\.\d{1,9}(-[0-9A-Za-z.-]{1,40})?$/

/** Strictly newer by numeric semver (10 > 9, not a string compare); a prerelease sorts below its release. */
export function isNewer(a: string, b: string): boolean {
  if (!VERSION_RE.test(a) || !VERSION_RE.test(b)) return false
  const [ca = '', pa] = a.split('-', 2)
  const [cb = '', pb] = b.split('-', 2)
  const na = ca.split('.').map(Number)
  const nb = cb.split('.').map(Number)
  for (let i = 0; i < 3; i++) if (na[i] !== nb[i]) return na[i]! > nb[i]!
  return pa === undefined && pb !== undefined
}

const CI_STATES: readonly string[] = ['passing', 'failing', 'running', 'unknown']

function str(x: unknown): string {
  return typeof x === 'string' ? x : ''
}

function strOrNull(x: unknown): string | null {
  return typeof x === 'string' && x !== '' ? x : null
}

function num(x: unknown): number {
  return typeof x === 'number' && Number.isFinite(x) ? x : 0
}

/** The helper's autopilot `stats` object; null when absent or malformed. */
function parseStats(x: unknown): ApStats | null {
  if (typeof x !== 'object' || x === null || Array.isArray(x)) return null
  const o = x as Record<string, unknown>
  const trend = o.trend === 'up' || o.trend === 'down' ? o.trend : 'flat'
  return { has_history: o.has_history === true, approx: o.approx === true, merged_24h: num(o.merged_24h), cycles_24h: num(o.cycles_24h), avg_merged_24h: num(o.avg_merged_24h), trend }
}

/** The parked glyph: U+1F17F plus the emoji selector U+FE0F, drawn two columns wide (`textWidth` and the wrap count the selector). */
const PARK = '\u{1F17F}\uFE0F'

/** The queued glyph (the bus's `⏳` too: waiting its turn): jobs the usage-mode gate refused, held until a slot frees. Wide emoji, no selector. */
const QUEUED = '\u23F3'

/** The local-lane glyph: a llama (U+1F999), two columns wide. */
const LLAMA = '\u{1F999}'

/** The fixed list of the route log's causes (local-job.py CAUSES); no other word of the helper is drawn. */
const CAUSES = ['class', 'no-local-step', 'local-passed', 'local-failed', 'step-refused', 'lane-busy', 'lane-off', 'green', 'refused']

/** The helper's `local` object: whole non-negative numbers, short texts without control characters; null when absent or unusable. */
function parseLocal(x: unknown): LocalLane | null {
  if (typeof x !== 'object' || x === null || Array.isArray(x)) return null
  const o = x as Record<string, unknown>
  const whole = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) && v > 0 ? Math.floor(v) : 0)
  const text = (v: unknown) => (typeof v === 'string' ? v.replace(/[\x00-\x1f\x7f-\x9f]/g, '').slice(0, 60) : '')
  const jobs = (v: unknown): LocalJob[] => (Array.isArray(v) ? v : []).slice(0, 100).flatMap((j: unknown) => {
    if (typeof j !== 'object' || j === null || Array.isArray(j)) return []
    const r = j as Record<string, unknown>
    return [{ job: typeof r.job === 'number' && Number.isInteger(r.job) && r.job > 0 ? r.job : null, title: text(r.title), minutes: whole(r.minutes) }]
  })
  const why = (typeof o.causes_today === 'object' && o.causes_today !== null ? o.causes_today : {}) as Record<string, unknown>
  return {
    up: typeof o.up === 'boolean' ? o.up : null,
    model: text(o.model),
    memory: whole(o.memory) || null,
    others: whole(o.others),
    pressure: whole(o.pressure) || null,
    running: jobs(o.running),
    queued: jobs(o.queued),
    doneToday: whole(o.done_today),
    failedToday: whole(o.failed_today),
    tokensToday: whole(o.tokens_today),
    claudeToday: typeof o.claude_today === 'number' ? whole(o.claude_today) : null,
    causes: CAUSES.flatMap((c): [string, number][] => (Object.hasOwn(why, c) && whole(why[c]) ? [[c, whole(why[c])]] : [])).sort((a, b) => b[1] - a[1]),
    failedRecent: o.failed_recent === true,
  }
}

/** The band's local cell: `🦙 2` (green) while jobs run on the local model, `🦙` alone (dim) while a model sits in memory, `!` (red)
 * after it when a local job failed in the last hour; [] when there is nothing to say (no model in memory, or Ollama down). */
function localSegs(l: LocalLane): Seg[] {
  const failed: Seg[] = l.failedRecent ? [{ text: '!', color: 'error', bold: true }] : []
  const n = l.running.length
  if (n > 0) return [{ text: `${LLAMA} ${n}`, color: 'success' }, ...failed]
  if (failed.length > 0) return [{ text: LLAMA }, ...failed]
  return l.up && l.model ? [{ text: LLAMA, dim: true }] : []
}

/** The cells of the details LOCAL row, kept short: `qwen4 24G | ▶ r9 <title> 3m | ⏳ 2 r10 <title> | ✓ 9 ✗ 1 | 520k tok`. */
function localDetail(l: LocalLane): Seg[][] {
  const count = (n: number) => (n >= 1e6 ? `${(n / 1e6).toFixed(1)}M` : n >= 1000 ? `${Math.round(n / 1000)}k` : `${n}`)
  const name = (j: LocalJob) => `${j.job === null ? '' : `r${j.job} `}${j.title}`
  const cells: Seg[][] = []
  if (l.up === false) cells.push([{ text: 'Ollama down', dim: true }])
  if (l.up) {
    const size = l.memory === null ? '' : ` ${Math.round(l.memory / 1024 ** 3)}G`
    if (l.model) cells.push([{ text: `${l.model.split(':')[0]}${size}${l.others ? ` (+${l.others})` : ''}` }])
    else if (!l.running.length) cells.push([{ text: 'idle', dim: true }])
  }
  if (l.pressure !== null && l.pressure > 1) cells.push([{ text: '! memory pressure', color: 'error', bold: true }])
  const run = l.running[0]
  if (run) cells.push([{ text: `▶ ${name(run)} ${run.minutes}m${l.running.length > 1 ? ` +${l.running.length - 1}` : ''}`, color: 'success' }])
  const next = l.queued[0]
  if (next) cells.push([{ text: `${QUEUED} ${l.queued.length} ${name(next)}`, color: 'warning' }])
  const failed: Seg[] = l.failedToday ? [{ text: ' ' }, FAIL_MARK, { text: ` ${l.failedToday}`, color: 'error', bold: l.failedRecent }] : []
  cells.push([OK_MARK, { text: ` ${l.doneToday}` }, ...failed])
  // the share of today's jobs done on the local model, by jobs, not tokens: local jobs done (a failed one did no work
  // there) against those plus Claude jobs started (a queued one never ran)
  const done = l.doneToday
  if (l.claudeToday !== null && done + l.claudeToday) cells.push([{ text: `local ${Math.round((100 * done) / (done + l.claudeToday))}%` }])
  if (l.causes?.length) cells.push([{ text: `why ${l.causes.map(([c, n]) => `${c} ${n}`).join(', ')}`, dim: true }])
  if (l.tokensToday) cells.push([{ text: `${count(l.tokensToday)} tok`, dim: true }])
  return cells
}

/** Thread counts by state from the helper's `ledger.threads` ({waiting, open, parked}); anything else (v3 ledger, old helper) is absent. */
function parseThreadCounts(x: unknown): { waiting: number; open: number; parked: number } | undefined {
  if (typeof x !== 'object' || x === null || Array.isArray(x)) return undefined
  const t = x as Record<string, unknown>
  const whole = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) && v > 0 ? Math.floor(v) : 0)
  return { waiting: whole(t.waiting), open: whole(t.open), parked: whole(t.parked) }
}

/** `threads 🙋2 📂5 🅿️1`: zero parts left out, nothing when there is no thread; 🙋 (waiting on the owner) is yellow, 📂 open, 🅿️ parked. */
function threadSegs(t: { waiting: number; open: number; parked: number } | undefined): Seg[] | null {
  if (!t || t.waiting + t.open + t.parked === 0) return null
  const parts: Seg[] = []
  const add = (n: number, glyph: string, color?: Seg['color']) => {
    if (n === 0) return
    if (parts.length > 0) parts.push({ text: ' ' })
    parts.push({ text: `${glyph}${n}`, ...(color ? { color } : {}) })
  }
  add(t.waiting, '🙋', 'warning')
  add(t.open, '📂')
  add(t.parked, PARK)
  return [{ text: 'threads ' }, ...parts]
}

function parseJobStats(x: unknown): JobStats | null {
  if (typeof x !== 'object' || x === null || Array.isArray(x)) return null
  const o = x as Record<string, unknown>
  const trend = o.trend === 'up' || o.trend === 'down' ? o.trend : 'flat'
  return { finished_24h: Math.max(0, Math.floor(num(o.finished_24h))), avg_finished_day: Math.max(0, num(o.avg_finished_day)), window_days: Math.max(1, Math.floor(num(o.window_days)) || 28), trend }
}

/** What the trend helper may print: letters, digits, spaces, signs, `/ * ( ) . ,` and the sparkline blocks, nothing else is ever drawn. */
const TREND_TEXT_RE = /^[A-Za-z0-9 .,+\-±/*()·▁▂▃▄▅▆▇█]{1,160}$/

/** The helper's short form in parts, `Queue 172 ▇▇▆▆▅▅* -9` -> name, count, sparkline, rest; null when it does not read like that. */
const trendParts = (r: TrendRow) => /^(\S+) (\d+) (\S+) (.+)$/.exec(r.short)

/**
 * What a band cell gets of a weekly trend, after its own numbers: `▇▇▆▆▅▅* -9` (the sparkline and the change since last week),
 * and for the autopilot `▂▃▅▆▇▅* 32/wk` (the merged count of this week). null without a readable short form or with `trend` off.
 */
function trendSpark(snap: Snapshot, cfg: HudConfig, key: TrendRow['key']): string | null {
  const r = cfg.trend === false ? undefined : snap.helper?.trend?.rows.find(x => x.key === key)
  const m = r ? trendParts(r) : null
  if (!m) return null
  return key === 'ap' ? `${m[3]} ${m[2]}${m[4]!.replace(/^merged/, '')}` : `${m[3]} ${m[4]}`
}

/** The helper's `chain` object: task ids only (untrusted, so each must look like a task id); null when absent or unusable. */
function parseChain(x: unknown): HelperData['chain'] {
  if (typeof x !== 'object' || x === null || Array.isArray(x)) return null
  const c = x as Record<string, unknown>
  if (!Array.isArray(c.ids)) return null
  const ids = c.ids.filter((i): i is string => typeof i === 'string' && /^T[0-9]+-[0-9]+$/.test(i)).slice(0, 12)
  if (ids.length < 2) return null
  return { ids, depth: Math.max(1, Math.floor(num(c.depth)) || ids.length - 1), capped: c.capped === true, cycle: c.cycle === true }
}

/** Validates the helper's stdout; null on anything unusable (the mod then goes stale). */
export function parseHelper(stdout: string): HelperData | null {
  let raw: unknown
  try {
    raw = JSON.parse(stdout)
  } catch {
    return null
  }
  if (typeof raw !== 'object' || raw === null || Array.isArray(raw)) return null
  const r = raw as Record<string, unknown>
  // "{}" is the helper's own failure answer.
  if (!('branch' in r) && !('task_id' in r)) return null
  const ap = r.autopilot
  let autopilot: Autopilot | null = null
  if (typeof ap === 'object' && ap !== null && !Array.isArray(ap)) {
    const a = ap as Record<string, unknown>
    autopilot = {
      status: str(a.status),
      prefix: str(a.prefix),
      elapsed_hr: num(a.elapsed_hr),
      requested_hr: num(a.requested_hr),
      stuck: num(a.stuck),
      cycle: num(a.cycle),
      last_outcome: str(a.last_outcome),
      last_task: str(a.last_task),
      stuck_reason: str(a.stuck_reason),
      stop_reason: str(a.stop_reason),
      merged: num(a.merged),
      next_wake_at: num(a.next_wake_at),
      busy: a.busy === true,
      current_task: str(a.current_task),
      busy_slots: num(a.busy_slots),
      busy_routine: typeof a.busy_routine === 'number' ? num(a.busy_routine) : num(a.busy_slots), // an older helper has no split: all busy cycles are routine
      stats: parseStats(a.stats),
    }
  }
  const apc = r.ap_config
  let ap_config: ApConfig | null = null
  if (typeof apc === 'object' && apc !== null && !Array.isArray(apc)) {
    const c = apc as Record<string, unknown>
    const whole = (x: unknown) => (typeof x === 'number' && Number.isFinite(x) && x >= 0 ? Math.floor(x) : null)
    const dop = whole(c.max_dop)
    if (dop !== null && dop > 0) {
      ap_config = { max_dop: dop, reserved_slots: whole(c.reserved_slots), source: c.source === 'override' ? 'override' : 'default', file: c.file === true }
      const q = c.quota as Record<string, unknown> | null | undefined
      const qe = q && typeof q === 'object' ? whole(q.effective) : null
      if (qe !== null && qe > 0 && (q?.state === 'reduced' || q?.state === 'floor')) ap_config.quota = { state: q.state, effective: qe }
    }
  }
  const led = r.ledger
  let ledger: Ledger | null = null
  if (typeof led === 'object' && led !== null && !Array.isArray(led)) {
    const l = led as Record<string, unknown>
    ledger = {
      running: (Array.isArray(l.running) ? l.running : [])
        .filter((x): x is Record<string, unknown> => typeof x === 'object' && x !== null)
        .map(x => ({ job: num(x.job), title: str(x.title), flags: str(x.flags) })),
      ...(typeof l.queued === 'number' && Number.isFinite(l.queued) && l.queued > 0 ? { queued: Math.floor(l.queued) } : {}),
      lifetime_jobs: num(l.lifetime_jobs),
      stats: parseJobStats(l.stats),
      // v3: array of {id,...}; old files: a count plus parked_ids
      parked: (Array.isArray(l.parked)
        ? l.parked.map(x => (typeof x === 'string' ? x : typeof x === 'object' && x !== null ? (x as Record<string, unknown>).id : null))
        : Array.isArray(l.parked_ids) ? l.parked_ids : [])
        .filter((x): x is string => typeof x === 'string').map(id => ({ id })),
      threads: parseThreadCounts(l.threads),
      next_job: num(l.next_job),
      updated_at: str(l.updated_at),
      ...(typeof l.md === 'string' && l.md.startsWith('/') ? { md: l.md } : {}),
      ...(typeof l.running_total === 'number' && Number.isFinite(l.running_total) && l.running_total >= 0 ? { running_total: Math.floor(l.running_total) } : {}),
    }
  }
  // Session registry (two or more live sessions only): label and the other live sessions. Anything malformed means absent.
  let session: SessionInfo | null = null
  const se = r.session
  if (typeof se === 'object' && se !== null && !Array.isArray(se)) {
    const o = se as Record<string, unknown>
    const label = str(o.label)
    const others = Math.floor(num(o.others))
    if (label && others >= 1) session = { label, others, other_labels: (Array.isArray(o.other_labels) ? o.other_labels : []).filter((x): x is string => typeof x === 'string' && x !== '') }
  }
  const qu = r.queue
  let queue: Queue | null = null
  if (typeof qu === 'object' && qu !== null && !Array.isArray(qu)) {
    const q = qu as Record<string, unknown>
    // Counts are clamped to whole non-negative numbers; the buckets are the helper's job to keep summing to total.
    const n = (x: unknown) => Math.max(0, Math.floor(num(x)))
    queue = { total: n(q.total), ready: n(q.ready), blocked: n(q.blocked), epic: n(q.epic), claimed: n(q.claimed), apclaimed: n(q.apclaimed), needs: n(q.needs) }
    // Untrusted: the branch is only drawn when it is a plain git ref name (the same shape the config accepts for `ci.branch`).
    const branch = str(q.branch)
    if (q.source === 'default-branch' && /^[A-Za-z0-9][A-Za-z0-9._/-]{0,100}$/.test(branch)) queue.branch = branch
    else if (q.fallback === true) queue.fallback = true
  }
  const c = r.ci
  let ci: Ci | null = null
  if (typeof c === 'object' && c !== null && !Array.isArray(c)) {
    // Untrusted: only the four known states get through, nothing else is ever drawn.
    const state = str((c as Record<string, unknown>).state)
    if (CI_STATES.includes(state as CiState)) {
      ci = { state: state as CiState, at: num((c as Record<string, unknown>).at) }
      const repo = str((c as Record<string, unknown>).repo)
      if (/^[A-Za-z0-9_.-]{1,100}$/.test(repo)) ci.repo = repo
      // Untrusted: only an exact GitHub run address of a failing run is kept.
      const u = str((c as Record<string, unknown>).url)
      if (state === 'failing' && /^https:\/\/github\.com\/[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+\/actions\/runs\/\d+$/.test(u)) ci.url = u
      const e = (c as Record<string, unknown>).eta
      if (state === 'running' && typeof e === 'object' && e !== null && !Array.isArray(e)) {
        const eo = e as Record<string, unknown>
        const [start, typ, min, max, count] = [eo.start, eo.typ, eo.min, eo.max, eo.n].map(num) as [number, number, number, number, number]
        if (start > 0 && typ > 0 && min > 0 && max >= min && count >= 3) ci.eta = { start, typ, min, max, n: count }
      }
    }
  }
  const ni = r.nightly
  let nightly: Nightly | null = null
  if (typeof ni === 'object' && ni !== null && !Array.isArray(ni)) {
    // Untrusted: whole red and (optional) green counts (0-31) and a 7-character strip of + - . , nothing else is ever drawn.
    const o = ni as Record<string, unknown>
    if (typeof o.red === 'number' && Number.isFinite(o.red) && o.red >= 0 && typeof o.strip === 'string' && /^[-+.]{7}$/.test(o.strip)) {
      const green = typeof o.green === 'number' && Number.isFinite(o.green) && o.green >= 0 ? Math.min(31, Math.floor(o.green)) : undefined
      nightly = { red: Math.min(31, Math.floor(o.red)), ...(green !== undefined ? { green } : {}), strip: o.strip }
    }
  }
  const kp = r.kpi
  let kpi: Kpi | null = null
  if (typeof kp === 'object' && kp !== null && !Array.isArray(kp)) {
    // Untrusted: finite non-negative numbers only; a missing or odd value is skipped, no value at all means no cell.
    const o = kp as Record<string, unknown>
    const ok = (x: unknown): x is number => typeof x === 'number' && Number.isFinite(x) && x >= 0
    const k: Kpi = { at: ok(o.at) ? o.at : 0 }
    if (ok(o.ci_green)) k.ciGreen = Math.min(7, Math.floor(o.ci_green))
    if (ok(o.backlog)) k.backlog = Math.floor(o.backlog)
    if (ok(o.ttfr_h)) k.ttfrH = o.ttfr_h
    if (ok(o.ttr_h)) k.ttrH = o.ttr_h
    if (k.ciGreen !== undefined || k.backlog !== undefined || k.ttfrH !== undefined || k.ttrH !== undefined) kpi = k
  }
  // Untrusted: finite numbers only, at most 3 windows of at most 500 samples per log.
  const finite = (x: unknown): x is number => typeof x === 'number' && Number.isFinite(x)
  const roundsOf = (v: unknown): RateRound[] => (Array.isArray(v) ? v : []).slice(0, 3).flatMap((x: any) =>
    finite(x?.r) && Array.isArray(x.s) ? [{ r: x.r, ...(finite(x.u) ? { u: x.u } : {}), s: x.s.slice(-500).flatMap((y: any) => (finite(y?.t) && finite(y?.u) ? [{ t: y.t, u: y.u }] : [])) }] : [])
  const rr = r.rate_rounds as { five_hour?: unknown; seven_day?: unknown } | null | undefined
  const rateRounds = { five_hour: roundsOf(rr?.five_hour), seven_day: roundsOf(rr?.seven_day) }
  const COLOURS = ['GREEN', 'AMBER', 'RED']
  const um = r.usage_mode as { mode?: unknown; windows?: unknown } | null | undefined
  const usageMode: UsageMode | null = um && typeof um.mode === 'string' && COLOURS.includes(um.mode) && Array.isArray(um.windows)
    ? { mode: um.mode as UsageColour, windows: um.windows.slice(0, 2).flatMap((x: any): UsageModeWindow[] =>
        (x?.label === 'DAY' || x?.label === 'WEEK') && x.known === true && finite(x.used) && finite(x.p) && finite(x.fill) && COLOURS.includes(x.colour)
          ? [{ label: x.label, known: true, used: x.used, p: Math.max(0, Math.min(10, x.p)), cell: Math.max(1, Math.min(10, Math.round(x.p))), fill: x.fill, colour: x.colour, ...(finite(x.runout_h) && x.runout_h >= 0 ? { runout_h: x.runout_h } : {}),
              ...(finite(x.resets) ? { resets: x.resets } : {}), ...(finite(x.as_of) ? { as_of: x.as_of } : {}), ...(finite(x.since) && x.since > 0 ? { since: x.since } : {}), ...(x.stuck === true ? { stuck: true } : {}) }]
          : []) }
    : null
  const rc = r.rca
  let rca: Rca | null = null
  if (typeof rc === 'object' && rc !== null && !Array.isArray(rc)) {
    // Untrusted: known states only, plain run id and workflow text (else empty), a Slack-style ts, whole non-negative numbers;
    // the counts are made consistent (done <= total, unhandled <= total - done). Nothing else is ever drawn.
    const o = rc as Record<string, unknown>
    const states: readonly string[] = ['reported', 'running', 'done', 'unhandled']
    const whole = (v: unknown, max: number): number => (typeof v === 'number' && Number.isFinite(v) && v >= 0 ? Math.min(Math.floor(v), max) : 0)
    const plain = (v: unknown): string => (typeof v === 'string' && /^[A-Za-z0-9._ /-]{1,80}$/.test(v) ? v : '')
    if (typeof o.total === 'number' && Number.isFinite(o.total) && o.total > 0) {
      const items = (Array.isArray(o.items) ? o.items : []).flatMap((x: unknown) => {
        const e = x as Record<string, unknown> | null
        if (typeof e !== 'object' || e === null || Array.isArray(e)) return []
        if (typeof e.ts !== 'string' || !/^\d{1,12}\.\d{1,9}$/.test(e.ts)) return []
        if (typeof e.state !== 'string' || !states.includes(e.state)) return []
        return [{ ts: e.ts, run: plain(e.run), workflow: plain(e.workflow), state: e.state as RcaState, age: whole(e.age, 525600) }]
      }).slice(0, 20)
      const total = whole(o.total, 99999)
      const done = Math.min(whole(o.done, 99999), total)
      rca = { total, done, unhandled: Math.min(whole(o.unhandled, 99999), total - done), items }
    }
  }
  const hb = r.hub
  let hub: Hub | null = null
  if (typeof hb === 'object' && hb !== null && !Array.isArray(hb)) {
    // Untrusted: a plain repo name, whole non-negative counts (pins never above open), and a top pin only with a
    // plain repo, a task id and a title without control characters (cut to 100); nothing else is ever drawn.
    const o = hb as Record<string, unknown>
    const whole = (v: unknown): number => (typeof v === 'number' && Number.isFinite(v) && v >= 0 ? Math.min(Math.floor(v), 999999) : 0)
    if (typeof o.hub === 'string' && /^[A-Za-z0-9._-]{1,80}$/.test(o.hub) && typeof o.open === 'number' && Number.isFinite(o.open) && o.open >= 0) {
      const open = whole(o.open)
      const pins = Math.min(whole(o.pins), open)
      hub = { hub: o.hub, open, pins, top: null }
      const t = o.top
      if (pins > 0 && typeof t === 'object' && t !== null && !Array.isArray(t)) {
        const e = t as Record<string, unknown>
        if (typeof e.repo === 'string' && /^[A-Za-z0-9._/-]{1,80}$/.test(e.repo) && typeof e.id === 'string' && /^T\d{8}-\d{6}$/.test(e.id)) {
          const title = typeof e.title === 'string' ? e.title.replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g, ' ').trim().slice(0, 100) : ''
          hub.top = { repo: e.repo, id: e.id, title }
        }
      }
    }
  }
  const is = r.issues
  let issues: Issues | null = null
  if (typeof is === 'object' && is !== null && !Array.isArray(is)) {
    // Untrusted: whole non-negative counts only; undelivered is capped at open, the windows are nested (and at least the open count).
    const o = is as Record<string, unknown>
    const cnt = (x: unknown) => Math.max(0, Math.floor(num(x)))
    if (typeof o.open === 'number' && Number.isFinite(o.open) && o.open >= 0 && typeof o.undelivered === 'number' && Number.isFinite(o.undelivered) && o.undelivered >= 0) {
      const open = cnt(o.open)
      issues = { open, undelivered: Math.min(cnt(o.undelivered), open) }
      const h = o.hwm
      if (typeof h === 'object' && h !== null && !Array.isArray(h)) {
        const hw = h as Record<string, unknown>
        if ([hw.d180, hw.d30, hw.d7].every(x => typeof x === 'number' && Number.isFinite(x))) {
          const d7 = Math.max(cnt(hw.d7), open)
          const d30 = Math.max(cnt(hw.d30), d7)
          issues.hwm = { d180: Math.max(cnt(hw.d180), d30), d30, d7 }
        }
      }
    }
  }
  const bs = r.bus
  let bus: Bus | null = null
  if (typeof bs === 'object' && bs !== null && !Array.isArray(bs)) {
    // Untrusted: whole counts, plain agent names (a-z, 0-9, dash), an owner word and ISO times; nothing else is ever drawn.
    const o = bs as Record<string, unknown>
    const NAME = /^[a-z0-9-]{1,32}$/
    const whole = (v: unknown, max: number): number => (typeof v === 'number' && Number.isFinite(v) && v >= 0 ? Math.min(Math.floor(v), max) : 0)
    const unread = whole(o.unread, 999)
    const from = typeof o.from === 'string' && NAME.test(o.from) ? o.from : ''
    if (typeof o.name === 'string' && NAME.test(o.name)) {
      const owners = ['me', 'other', 'live', 'none', 'unknown'] as const
      const owner = owners.find((w) => w === o.owner) ?? 'unknown'
      const others = Array.isArray(o.others)
        ? o.others.flatMap((x: unknown) => {
            const e = x as Record<string, unknown> | null
            if (typeof e !== 'object' || e === null || typeof e.name !== 'string' || !NAME.test(e.name)) return []
            const seen = typeof e.seen === 'string' && /^\d{4}-\d{2}-\d{2}T[\d:]{8}Z$/.test(e.seen) ? Date.parse(e.seen) / 1000 : 0
            return [{ name: e.name, seen: Number.isFinite(seen) ? seen : 0, ...(typeof e.alive === 'boolean' ? { alive: e.alive } : {}) }]
          }).slice(0, 8)
        : []
      bus = {
        unread,
        from,
        name: o.name,
        label: typeof o.label === 'string' && /^[A-Za-z0-9 ._-]{1,40}$/.test(o.label) ? o.label : o.name,
        profile: typeof o.profile === 'string' && /^[A-Za-z0-9._-]{1,64}$/.test(o.profile) ? o.profile : '',
        owner,
        clash: o.clash === true ? true : o.clash === false ? false : null,
        sent: whole(o.sent, 999999),
        received: whole(o.received, 999999),
        delivered: whole(o.delivered, 999999),
        queued: whole(o.queued, 999999),
        queued_late: whole(o.queued_late, 999999),
        window_days: whole(o.window_days, 3650) || 14,
        truncated: o.truncated === true,
        others,
        address: typeof o.address === 'string' && /^[a-z0-9-]{1,32}(\/[a-z0-9-]{1,32})?$/.test(o.address) ? o.address : undefined,
        sessions: whole(o.sessions, 99),
      }
    } else if (typeof o.unread === 'number' && Number.isFinite(o.unread) && o.unread >= 1) bus = { unread: Math.min(Math.floor(o.unread), 999), from }
  }
  const bh = r.behind
  let behind: Behind | null = null
  if (typeof bh === 'object' && bh !== null && !Array.isArray(bh)) {
    // Untrusted: whole non-negative counts (capped for display), a known base; nothing to show when both are 0.
    const o = bh as Record<string, unknown>
    const n = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) && v >= 0 ? Math.min(Math.floor(v), 99999) : 0)
    const b = n(o.behind), a = n(o.ahead)
    if (b + a > 0) behind = { behind: b, ahead: a, base: o.base === 'origin' ? 'origin' : 'upstream' }
  }
  const pl = r.plugin
  let plugin: PluginVersion | null = null
  if (typeof pl === 'object' && pl !== null && !Array.isArray(pl)) {
    // Untrusted: only plain X.Y.Z (optional prerelease) strings get through, nothing else is ever drawn.
    const installed = str((pl as Record<string, unknown>).installed)
    const latest = str((pl as Record<string, unknown>).latest)
    const url = str((pl as Record<string, unknown>).url)
    // Untrusted: a positive whole count only (the commit subjects are never read or drawn).
    const un = (pl as Record<string, unknown>).unreleased
    let unreleased: PluginVersion['unreleased']
    if (typeof un === 'object' && un !== null && !Array.isArray(un)) {
      const u = un as Record<string, unknown>
      if (typeof u.count === 'number' && Number.isFinite(u.count) && u.count >= 1) unreleased = { count: Math.min(Math.floor(u.count), 9999) }
    }
    if (VERSION_RE.test(installed)) plugin = { installed, latest: VERSION_RE.test(latest) ? latest : null, ...(PLUGIN_URL_RE.test(url) ? { url } : {}), ...(unreleased ? { unreleased } : {}) }
  }
  const tr = r.trend
  let trend: Trend | null = null
  if (typeof tr === 'object' && tr !== null && !Array.isArray(tr) && Array.isArray((tr as Record<string, unknown>).rows)) {
    // Untrusted: at most three rows, a known key each, text of digits, spaces, signs and the sparkline blocks only.
    const rows: TrendRow[] = []
    for (const x of ((tr as Record<string, unknown>).rows as unknown[]).slice(0, 3)) {
      if (typeof x !== 'object' || x === null || Array.isArray(x)) continue
      const o = x as Record<string, unknown>
      if ((o.key !== 'queue' && o.key !== 'support' && o.key !== 'ap') || typeof o.short !== 'string' || typeof o.full !== 'string') continue
      if (!TREND_TEXT_RE.test(o.short) || !TREND_TEXT_RE.test(o.full)) continue
      rows.push({ key: o.key, label: o.key === 'ap' ? 'AP' : o.key === 'queue' ? 'Queue' : 'Support', short: o.short, full: o.full })
    }
    if (rows.length > 0) trend = { rows }
  }
  return {
    repo: str(r.repo),
    task_id: str(r.task_id),
    task_title: str(r.task_title),
    chain: parseChain(r.chain),
    branch: str(r.branch),
    worktree: str(r.worktree),
    cwd: str(r.cwd),
    repo_slug: strOrNull(r.repo_slug),
    repo_root: strOrNull(r.repo_root),
    head: str(r.head),
    dirty: typeof r.dirty === 'number' && Number.isFinite(r.dirty) ? r.dirty : null,
    gh_account: strOrNull(r.gh_account),
    active_repo: strOrNull(r.active_repo),
    behind,
    autopilot,
    ap_config,
    ledger,
    ...(session ? { session } : {}),
    ...(str(r.anchor_chip) ? { anchor_chip: str(r.anchor_chip) } : {}),
    queue,
    ci,
    nightly,
    kpi,
    rca,
    hub,
    issues,
    trend,
    bus,
    plugin,
    last_input_at: num(r.last_input_at),
    ...(rateRounds.five_hour.length || rateRounds.seven_day.length ? { rate_rounds: rateRounds } : {}),
    ...(usageMode ? { usage_mode: usageMode } : {}),
    local: parseLocal(r.local),
  }
}

/** Counts the session's agents by what the band shows. */
export function countJobs(agents: ReadonlyArray<{ status: string }>): Jobs {
  const jobs = { running: 0, waiting: 0, failed: 0 }
  for (const a of agents) {
    if (a.status === 'running' || a.status === 'pending') jobs.running += 1
    else if (a.status === 'waiting' || a.status === 'idle') jobs.waiting += 1
    else if (a.status === 'failed' || a.status === 'killed') jobs.failed += 1
  }
  return jobs
}

export type Tone = 'success' | 'warning' | 'error'

/**
 * Colour of the context LEFT percentage (register.tsx: ctxLeft = 100 - percent used):
 * green when strictly more than `ctxWarn` (default 75) is left, yellow when strictly more
 * than `ctxCrit` (default 50), red at or below that. So 75 is yellow and 50 is red.
 */
export function ctxTone(left: number, cfg: Pick<HudConfig, 'ctxWarn' | 'ctxCrit'>): Tone {
  if (left > cfg.ctxWarn) return 'success'
  if (left > cfg.ctxCrit) return 'warning'
  return 'error'
}

/** Rate-limit window length the engine reports for `five_hour`. */
export const RATE_WINDOW_SEC = 5 * 3600
/** ... and for `seven_day`. */
export const RATE_WINDOW_7D_SEC = 7 * 86400

/**
 * Seconds until a limit window hits 100% at the burn rate so far (used% / elapsed time in the window), or null when it
 * would not run out before the window resets, or when there is too little to go on (no reset time, under 1% used, or
 * under 2 minutes elapsed). `resetsAt` is epoch seconds; `windowSec` is the window length (5 hours by default).
 */
export function rateRunoutSec(used: number, resetsAt: number | null, nowMs: number, windowSec: number = RATE_WINDOW_SEC): number | null {
  if (resetsAt === null) return null
  if (used >= 100 || !(used >= 1)) return null // already at the limit, or too little used to project
  const remaining = resetsAt - nowMs / 1000
  const elapsed = windowSec - remaining
  if (remaining <= 0 || elapsed < 120) return null
  const secToFull = ((100 - used) * elapsed) / used
  return secToFull < remaining ? secToFull : null
}

/** Hours form of `rateRunoutSec`. */
export function rateRunoutHours(used: number, resetsAt: number | null, nowMs: number, windowSec: number = RATE_WINDOW_SEC): number | null {
  const s = rateRunoutSec(used, resetsAt, nowMs, windowSec)
  return s === null ? null : s / 3600
}

/** `1.5h` from an hour or more, `40m` below (never `0m`). */
export function formatRunout(hours: number): string {
  const min = Math.max(1, Math.round(hours * 60))
  if (min >= 60) return `${Math.round(hours * 10) / 10}h`
  return `${min}m`
}

/** Reset time as epoch seconds: accepts seconds, milliseconds or an ISO string; null when absent or unparseable. */
export function resetEpochSec(v: unknown): number | null {
  const n = typeof v === 'string' ? (/^\d+(\.\d+)?$/.test(v) ? Number(v) : Date.parse(v) / 1000) : v
  if (typeof n !== 'number' || !Number.isFinite(n) || n <= 0) return null
  return n > 1e11 ? n / 1000 : n
}

/** Zones whose short English name is only a GMT offset in ICU but which have an everyday abbreviation. */
const TZ_ABBR: Record<string, string> = { 'Asia/Shanghai': 'CST', 'Asia/Hong_Kong': 'HKT', 'Asia/Tokyo': 'JST', 'Asia/Seoul': 'KST', 'Asia/Singapore': 'SGT', 'Asia/Kolkata': 'IST' }

/**
 * The parts of a reset time in the local zone: the ISO `date` (empty when the reset is today, unless `withDate`), the `hm` clock and
 * the `zone` abbreviation. The abbreviation comes from the system timezone (`tz` overrides it, for tests); a zone with no
 * abbreviation shows its offset (`GMT+8`). null when `resetsAt` is not a usable time.
 */
function resetParts(resetsAt: number, nowMs: number, tz?: string, withDate = false): { date: string; hm: string; zone: string } | null {
  if (!Number.isFinite(resetsAt)) return null
  const zone = tz ?? Intl.DateTimeFormat().resolvedOptions().timeZone
  const at = new Date(resetsAt * 1000)
  const part = (locale: string, o: Intl.DateTimeFormatOptions, d: Date = at) => new Intl.DateTimeFormat(locale, { timeZone: zone, ...o }).format(d)
  const hm = part('en-GB', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
  const abbr = (l: string) => new Intl.DateTimeFormat(l, { timeZone: zone, timeZoneName: 'short' }).formatToParts(at).find(p => p.type === 'timeZoneName')?.value ?? ''
  let name = abbr('en-US')
  if (/^(GMT|UTC)[+-]/.test(name)) name = abbr('en-GB')
  if (/^(GMT|UTC)[+-]/.test(name) && TZ_ABBR[zone]) name = TZ_ABBR[zone]!
  const day = (d?: Date) => part('en-CA', { year: 'numeric', month: '2-digit', day: '2-digit' }, d)
  const date = day()
  return { date: day(new Date(nowMs)) === date && !withDate ? '' : date, hm, zone: name }
}

/**
 * Reset clock time in the local zone with its abbreviation: `13:55 CST`, with the ISO date when the reset is not today
 * (`2026-12-17 13:55 CST`). `withDate` keeps the date even when the reset is today (the WEEK line of `/hud details`).
 * null when `resetsAt` is not a usable time.
 */
export function formatResetClock(resetsAt: number, nowMs: number, tz?: string, withDate = false): string | null {
  const p = resetParts(resetsAt, nowMs, tz, withDate)
  return p === null ? null : `${p.date ? `${p.date} ` : ''}${p.hm}${p.zone ? ` ${p.zone}` : ''}`
}

/**
 * The reset time of the merged usage row: `MM-DD HH:MM` (a 7-day window never needs the year), the date only when the reset is not
 * today or `withDate`, and the zone abbreviation apart, because the row says it once at its end. null when `resetsAt` is not usable.
 */
export function formatResetShort(resetsAt: number, nowMs: number, tz?: string, withDate = false): { when: string; zone: string } | null {
  const p = resetParts(resetsAt, nowMs, tz, withDate)
  return p === null ? null : { when: `${p.date ? `${p.date.slice(5)} ` : ''}${p.hm}`, zone: p.zone }
}

/** One window of a session's own readings as last seen, with the time a response last brought or confirmed it (0: unknown). */
type SeenWindow = { used: number; resets: number | null; asOf: number }
/** What a session has seen of its own usage: the two windows and the session's cost so far (US dollars). */
export type UsageSeen = { usd: number | null; five: SeenWindow | null; seven: SeenWindow | null }

/**
 * Tells a new reading from a repeat (T20261229-272826). The engine hands out the last response's numbers for as long as the
 * session is idle, so the rate cache needs to know when each was read: now when the number or reset changed, the window
 * appeared, or the session's cost grew (a response arrived and confirmed it); else the time kept before. What is already
 * there at the first look (a reloaded mod) has no known age: 0.
 */
export function stampUsage(prev: UsageSeen | null, usage: Partial<Pick<Snapshot, 'rateUsed' | 'rateResetsAt' | 'rate7Used' | 'rate7ResetsAt'>>, usd: number | null, nowSec: number): UsageSeen {
  const answered = prev !== null && prev.usd !== null && usd !== null && usd > prev.usd
  const see = (before: SeenWindow | null | undefined, used: number | null | undefined, resets: number | null | undefined): SeenWindow | null => {
    if (typeof used !== 'number') return null
    const at = resets ?? null
    if (prev === null) return { used, resets: at, asOf: 0 }
    const isNews = !before || before.used !== used || before.resets !== at || answered
    return { used, resets: at, asOf: isNews ? Math.floor(nowSec) : before.asOf }
  }
  return { usd: usd ?? prev?.usd ?? null, five: see(prev?.five, usage.rateUsed, usage.rateResetsAt), seven: see(prev?.seven, usage.rate7Used, usage.rate7ResetsAt) }
}

/**
 * One subscription window as the HUD knows it: percent used and the reset epoch (seconds), either may be unknown; `samples` are
 * its log samples and `prev` the window before it (the "last round"). `unknown`: there is no reading of the current window (it
 * expired and the new one is not known yet, or the engine never reported it): no number is shown, only the last round.
 */
export type RateWindow = { label: string; used: number; resetsAt: number | null; sec: number; unknown?: true; samples?: ReadonlyArray<RateSample>; prev?: RateRound; mode?: UsageModeWindow; modeData?: true }

/**
 * The windows worth showing, 5-hour first. The rate cache's accepted reading (all sessions of the profile) wins over this
 * session's own unless that one is newer; without the cache the engine's reading stands. Without either (the window expired, or
 * the engine does not report it) the window stays visible (T20261217-360919): the log's newest window while its reset is still
 * ahead, else an unknown window whose last round is the expired one. Nothing known of either window (API-key login) means none.
 */
export function rateWindows(snap: Pick<Snapshot, 'rateUsed' | 'rateResetsAt' | 'rate7Used' | 'rate7ResetsAt' | 'rateAsOf' | 'rate7AsOf' | 'rateHistory' | 'rate7History' | 'helper'>, nowMs: number): RateWindow[] {
  const out: RateWindow[] = []
  const now = nowMs / 1000
  const add = (label: string, used: number | null, resetsAt: number | null, sec: number, samples: ReadonlyArray<RateSample> | undefined, rounds: ReadonlyArray<RateRound>) => {
    const known = used !== null && Number.isFinite(used)
    const expired = resetsAt !== null && resetsAt - now <= 0
    if (known && !expired) {
      out.push({ label, used: used!, resetsAt, sec, samples, prev: resetsAt === null ? undefined : rounds.find(x => x.r < resetsAt - ROUND_SKEW_SEC) })
      return
    }
    // the expired reading itself is the last round when the log has nothing as new
    const newest = known && (rounds[0] === undefined || rounds[0].r < resetsAt! - ROUND_SKEW_SEC) ? { r: resetsAt!, s: samples ?? [] } : rounds[0]
    // the newest number, not the highest: a window can be set back
    const latest = newest === undefined ? undefined : newest.u ?? newest.s[newest.s.length - 1]?.u
    if (newest !== undefined && newest.r - now > 0 && latest !== undefined) out.push({ label, used: latest, resetsAt: newest.r, sec, samples: newest.s, prev: rounds[1] })
    else out.push({ label, used: 0, resetsAt: null, sec, unknown: true, prev: newest })
  }
  /** `add` with the cache's accepted reading in place of the session's own, unless the session's is newer. */
  const addAccepted = (label: string, mode: 'DAY' | 'WEEK', used: number | null, resetsAt: number | null, asOf: number | undefined, sec: number, samples: ReadonlyArray<RateSample> | undefined, rounds: ReadonlyArray<RateRound>) => {
    const m = modeOf(mode)
    const live = used !== null && (resetsAt === null || resetsAt > now)
    const accepted = m?.resets !== undefined && m.resets > now && (!live || (m.as_of ?? 0) >= (asOf ?? 0))
    if (!accepted) return add(label, used, resetsAt, sec, samples, rounds)
    const same = resetsAt !== null && Math.abs(resetsAt - m.resets!) <= ROUND_SKEW_SEC
    add(label, m.used, m.resets!, sec, same ? samples : rounds.find(x => Math.abs(x.r - m.resets!) <= ROUND_SKEW_SEC)?.s, rounds)
  }
  const modeOf = (label: 'DAY' | 'WEEK') => snap.helper?.usage_mode?.windows.find(m => m.label === label)
  addAccepted('5h', 'DAY', snap.rateUsed, snap.rateResetsAt, snap.rateAsOf, RATE_WINDOW_SEC, snap.rateHistory, snap.helper?.rate_rounds?.five_hour ?? [])
  addAccepted('7d', 'WEEK', snap.rate7Used, snap.rate7ResetsAt, snap.rate7AsOf, RATE_WINDOW_7D_SEC, snap.rate7History, snap.helper?.rate_rounds?.seven_day ?? [])
  if (out.every(w => w.unknown && w.prev === undefined)) return []
  // the runout marker and colour of a window come from usage-mode.sh (one formula); an unknown window has none
  for (const w of out) {
    w.mode = w.unknown ? undefined : modeOf(w.label === '5h' ? 'DAY' : 'WEEK')
    if (snap.helper?.usage_mode) w.modeData = true // the helper answered: a window it does not list is GREEN, not a case for the old rule
  }
  return out
}

/** The percent used as drawn: a whole number, 0-100. */
const usedOf = (w: RateWindow): number => Math.max(0, Math.min(100, Math.round(w.used)))

/**
 * Projected use at the reset, as a share of the limit, above which the usage tone turns amber (T20261214-795038).
 * Projected use is `used / (share of the window elapsed)`, so 100 is exactly the red line (`rateRunoutSec`). 80 is the owner's
 * accepted default; this is the one number to change to tune the amber zone.
 */
export const RATE_AMBER_PROJECTED_PCT = 80

/**
 * The one three-tone rule for the usage indicator: the bar, the percent and the `runs out in` text all
 * take their colour from one call per window (owner: "keep consistent, e.g. red, amber, green"; replaces the old gap-to-runout rule).
 * Red: nothing left (`round(used) >= 100`), or `rateRunoutSec` is non-null (100% is reached before the reset, same guards: 1% used
 * and 2 minutes in). Amber: not red, same guards, and projected use at the reset above `RATE_AMBER_PROJECTED_PCT`. Green: the rest,
 * including no reset time and too little data to project.
 */
export function usageTone(used: number, resetsAt: number | null, nowMs: number, windowSec: number = RATE_WINDOW_SEC): Tone {
  if (Math.max(0, 100 - Math.round(used)) <= 0) return 'error'
  if (rateRunoutSec(used, resetsAt, nowMs, windowSec) !== null) return 'error'
  if (resetsAt === null || !(used >= 1)) return 'success'
  const remaining = resetsAt - nowMs / 1000
  const elapsed = windowSec - remaining
  if (remaining <= 0 || elapsed < 120) return 'success'
  return (used * windowSec) / elapsed > RATE_AMBER_PROJECTED_PCT ? 'warning' : 'success'
}

/** One usage sample of a live window: the slot start (epoch seconds) and the percent used then. */
export type RateSample = { t: number; u: number }

/** Two reset times this close (seconds) are one window: the same tolerance as `hud-rate-cache.sh history`. */
const ROUND_SKEW_SEC = 60

/** Length of one 5-hour log slot, seconds (the log is finer than the strip: several slots fall in one cell). */
export const RATE_SLOT_SEC = 900
/** Length of one 5-hour strip cell, seconds: 5 cells of 1 hour. */
export const RATE_CELL_SEC = 3600
/** Length of one 7-day strip cell, seconds: 7 cells of 1 day. */
export const RATE_WEEK_CELL_SEC = 86400
/** Length of one weekly log slot, seconds. */
export const RATE_WEEK_SLOT_SEC = 3600
const STRIP_GLYPHS = '▁▂▃▄▅▆▇█'
const stripGlyph = (u: number): string => STRIP_GLYPHS[Math.max(0, Math.min(7, Math.floor(u / 12.5)))]!

/** One cell of a strip: reached by this round (`now`), still to come and drawn from the last round (`last`), or without a sample (`gap`). */
export type StripCell = { glyph: string; kind: 'now' | 'last' | 'gap' }

/**
 * The %used level of each cell of a window that started at `start`: the last sample inside the cell, null without one. Log slots
 * are not on the window's grid, so a sample belongs to the cell containing its slot start; only cells below `until` are filled.
 */
function cellLevels(samples: ReadonlyArray<RateSample>, start: number, cellSec: number, slotSec: number, count: number, until: number): Array<number | null> {
  const cells: Array<number | null> = new Array(count).fill(null)
  const sorted = samples.filter(s => Number.isFinite(s.t) && Number.isFinite(s.u)).sort((a, b) => a.t - b.t)
  for (const { t, u } of sorted) {
    // a sample whose slot straddles the window start belongs to cell 0; one that ended before it is an older window
    const i = t < start ? (t + slotSec > start ? 0 : -1) : Math.floor((t - start) / cellSec)
    if (i >= 0 && i < until) cells[i] = u
  }
  return cells
}

/**
 * The strip of a window's %used LEVEL, left edge = last refill (`resetsAt` minus the window), right edge = next refill: 5 cells of
 * 1 hour for the 5-hour window, 7 cells of 1 day for the 7-day one. Glyph `▁▂▃▄▅▆▇█` = `min(7, floor(used / 12.5))` on a
 * fixed 0-100 scale. Cells this round has reached come from its own samples (the current one from the live reading `used`);
 * cells still to come show the same cell of the last round `prev` (T20261217-360919). `·` = no sample (a gap, never zero).
 * `resetsAt` null is an unknown window: nothing reached yet, every cell is the last round.
 */
export function usageStripCells(samples: ReadonlyArray<RateSample> | undefined, used: number, resetsAt: number | null, nowMs: number, windowSec: number = RATE_WINDOW_SEC, prev?: RateRound): StripCell[] {
  const week = windowSec === RATE_WINDOW_7D_SEC
  const cellSec = week ? RATE_WEEK_CELL_SEC : RATE_CELL_SEC
  const slotSec = week ? RATE_WEEK_SLOT_SEC : RATE_SLOT_SEC
  const count = Math.round(windowSec / cellSec)
  const start = resetsAt === null ? 0 : resetsAt - windowSec
  const cur = resetsAt === null ? -1 : Math.max(0, Math.min(count - 1, Math.floor((nowMs / 1000 - start) / cellSec)))
  // the current cell is drawn from the live reading, later cells are the future
  const mine = cellLevels(resetsAt === null ? [] : samples ?? [], start, cellSec, slotSec, count, cur)
  if (cur >= 0) mine[cur] = used
  const isEarlier = prev !== undefined && (resetsAt === null || prev.r < resetsAt - ROUND_SKEW_SEC)
  const last = isEarlier ? cellLevels(prev!.s, prev!.r - windowSec, cellSec, slotSec, count, count) : []
  return Array.from({ length: count }, (_, i): StripCell => {
    const level = i <= cur ? mine[i] : last[i]
    return level === null || level === undefined ? { glyph: '·', kind: 'gap' } : { glyph: stripGlyph(level), kind: i <= cur ? 'now' : 'last' }
  })
}

/** The strip as plain text (see `usageStripCells`). */
export function usageStrip(samples: ReadonlyArray<RateSample> | undefined, used: number, resetsAt: number | null, nowMs: number, windowSec: number = RATE_WINDOW_SEC, prev?: RateRound): string {
  return usageStripCells(samples, used, resetsAt, nowMs, windowSec, prev).map(c => c.glyph).join('')
}

/** This round is drawn bright (bold), the last round dim gray, a gap dim. */
const STRIP_STYLE: Record<StripCell['kind'], Omit<Seg, 'text'>> = { now: {}, last: { dim: true, gray: true }, gap: { dim: true } }

/** A window's strip as segments, neighbouring cells of one kind in one segment. */
function stripSegs(w: RateWindow, nowMs: number): Seg[] {
  const cells = usageStripCells(w.samples, w.used, w.resetsAt, nowMs, w.sec, w.prev)
  return cells.reduce<Seg[]>((out, c, i) => {
    if (i > 0 && cells[i - 1]!.kind === c.kind) out[out.length - 1]!.text += c.glyph
    else out.push({ text: c.glyph, ...STRIP_STYLE[c.kind] })
    return out
  }, [])
}

/**
 * The 10-cell %used bar: `round(used / 10)` cells filled from the left, with the `$` over cell `k = clamp(round(marker), 1, 10)`,
 * where `marker` is the PROJECTED RUNOUT TIME at the current usage rate in cells (cell k = k tenths of the window; 10 = the window
 * end or later, also when nothing is used; formula in `agent-pairing/scripts/usage-mode.sh`). The `$` moves left as the burn rate
 * rises; fill reaching it means running out.
 */
export function usageBar(used: number, marker: number): string {
  const filled = Math.max(0, Math.min(10, Math.round(used / 10)))
  const k = Math.max(1, Math.min(10, Math.round(marker)))
  let out = ''
  for (let i = 1; i <= 10; i++) out += i === k ? '$' : i <= filled ? '█' : '░'
  return out
}

/** The runout marker of a window in cells: from usage-mode.sh, else cell 10 (nothing known means no projected runout). */
const markerOf = (w: RateWindow): number => w.mode?.p ?? 10

const MODE_TONE: Record<UsageColour, Tone> = { GREEN: 'success', AMBER: 'warning', RED: 'error' }
/** A window's tone: the colour usage-mode.sh gives it (GREEN, AMBER, RED); without that data the older projection rule. */
const toneOf = (w: RateWindow, nowMs: number): Tone => (w.mode ? MODE_TONE[w.mode.colour] : w.unknown || w.modeData ? 'success' : usageTone(w.used, w.resetsAt, nowMs, w.sec))

const SEP_BOX: Seg = { text: ' │ ', dim: true }

/** Label of each usage line, padded to one width (owner's choice; it replaces d166/d167's "no window label" for these two lines). */
const USAGE_LABEL: Record<string, string> = { '5h': 'DAY  ', '7d': 'WEEK ' }
/** The sign of a window without a reading: never `0%`, which reads as measured. */
const UNKNOWN_SIGN = '--'
/** The strip column: the 7-cell week strip; the 5-cell 5-hour one is padded to it. */
const STRIP_COLUMNS = RATE_WINDOW_7D_SEC / RATE_WEEK_CELL_SEC

/** Widest first: 0 `strip │ bar pct% │ reset clock`, 1 `bar pct% │ reset clock`, 2 `fill pct% · reset clock`, 3 `pct%`. */
type UsageForm = 0 | 1 | 2 | 3

/**
 * One window's line. Every part has a fixed width before `reset` (label, strip column, `│`, 10-cell bar, percent right-aligned in
 * 4 columns), so the two lines align at every form. The strip is bright for this round and dim gray for the last one, the fill
 * and percent carry the tone, the label and the reset time are the default colour. A
 * window the engine gives no reset time for has nothing to place a strip or tick on: `42% used`.
 */
function usageLine(w: RateWindow, nowMs: number, form: UsageForm): Seg[] {
  const tone = toneOf(w, nowMs)
  const used = usedOf(w)
  const label: Seg = { text: USAGE_LABEL[w.label]! }
  if (w.resetsAt === null && !w.unknown) return [label, { text: `${used}% used`, color: tone }]
  const week = w.sec === RATE_WINDOW_7D_SEC
  const clock = w.resetsAt === null ? null : formatResetClock(w.resetsAt, nowMs, undefined, week)
  const reset: Seg[] = w.unknown ? [{ text: 'no reading yet', dim: true }] : clock !== null ? [{ text: `reset ${clock}` }] : []
  const pct: Seg = w.unknown ? { text: UNKNOWN_SIGN.padStart(4) } : { text: `${used}%`.padStart(4), color: tone }
  if (form === 3) return [label, pct]
  if (form === 2) return [label, ...(w.unknown ? [] : [{ text: '█', color: tone }, { text: ' ' }]), pct, ...(reset.length ? [{ text: ' · ', dim: true }, ...reset] : [])]
  const bar: Seg = w.unknown ? { text: ' '.repeat(10) } : { text: usageBar(used, markerOf(w)), color: tone }
  const tail: Seg[] = [bar, { text: ' ' }, pct, ...(reset.length ? [SEP_BOX, ...reset] : [])]
  if (form === 1) return [label, ...tail]
  const strip = stripSegs(w, nowMs)
  const pad = STRIP_COLUMNS - strip.reduce((n, seg) => n + seg.text.length, 0)
  return [label, ...strip, ...(pad > 0 ? [{ text: ' '.repeat(pad) }] : []), SEP_BOX, ...tail]
}

/** ` · runs out in 2.5h` of a window (details): the projected runout at the current rate, shown whenever there is one. */
function runoutSegs(w: RateWindow, nowMs: number): Seg[] {
  const h = w.mode?.runout_h
  if (h === undefined || usedOf(w) >= 100) return []
  return [{ text: ` · runs out in ${formatRunout(h)}`, color: toneOf(w, nowMs) }]
}

/** ` · week reading unchanged since 14:00` of a window (details), with a mark when hours of requests have not moved it. */
function sinceSegs(w: RateWindow, nowMs: number): Seg[] {
  const since = w.mode?.since
  if (since === undefined) return []
  const text = ` · ${w.label === '5h' ? 'day' : 'week'} reading unchanged since ${formatStamp(since, nowMs)}`
  return [w.mode?.stuck ? { text: `${text}, although requests were made`, color: 'warning' } : { text, dim: true }]
}

/** Words of the effect of each mode (degree of parallelism; the dispatcher always stays on opus). */
const MODE_DOP: Record<UsageColour, string> = { GREEN: 'no new cap', AMBER: '1 job at a time', RED: 'no new jobs' }
const MODE_LETTER: Record<UsageColour, string> = { GREEN: 'G', AMBER: 'A', RED: 'R' }
/** Traffic-light dot of each mode, shown next to the mode word (2 columns wide: `widthOf` counts it as 2). */
const MODE_DOT: Record<UsageColour, string> = { GREEN: '🟢', AMBER: '🟡', RED: '🔴' }

/**
 * The throttling mode cell of the main row (`mode 🟡 A`), amber when it is not GREEN and underlined when RED; [] without usage
 * data: usage-mode.sh answers GREEN with no window when it knows nothing, so a window it or the HUD knows is required.
 */
function modeSegs(snap: Snapshot, nowMs: number): Seg[] {
  const um = snap.helper?.usage_mode
  if (!um || (um.windows.length === 0 && rateWindows(snap, nowMs).length === 0)) return []
  return [{ text: `mode ${MODE_DOT[um.mode]} ${MODE_LETTER[um.mode]}`, color: MODE_TONE[um.mode], ...(um.mode === 'RED' ? { alert: true } : {}) }]
}

/**
 * The usage lines of `/hud details`, `DAY` (5-hour window) then `WEEK` (7-day), one per reported window (the band draws them as one
 * row, `usageRow`): all in the same form, the widest one in which
 * every line fits `width`. They are never dropped; only an absurdly narrow terminal cuts them. `details` stops at form 2, so the
 * reset time is never lost there (a longer line wraps), and appends `runs out in` to a red line without it taking part in the
 * choice of form.
 */
export function usageLines(snap: Snapshot, width: number, nowMs: number, details = false): Seg[][] {
  const ws = rateWindows(snap, nowMs)
  const at = (form: UsageForm) => ws.map(w => usageLine(w, nowMs, form))
  let lines = at(0)
  for (const form of (details ? [1, 2] : [1, 2, 3]) as UsageForm[]) {
    if (lines.every(l => widthOf(l) <= width)) break
    lines = at(form)
  }
  if (!details) return lines
  const rows = lines.map((l, i) => [...l, ...runoutSegs(ws[i]!, nowMs), ...sinceSegs(ws[i]!, nowMs)])
  const m = snap.helper?.usage_mode?.mode
  return m === undefined ? rows : [...rows, [{ text: 'MODE ' }, { text: `${MODE_DOT[m]} ${m} (${MODE_DOP[m]})`, color: MODE_TONE[m] }]]
}

/** Label of each window in the merged usage row, and the `reset` glyph: `↻` (U+21BB) is one column wide everywhere, where `⏰` (U+23F0) is two. */
const ROW_LABEL: Record<string, string> = { '5h': 'DAY ', '7d': 'WEEK ' }
const RESET_GLYPH = '↻'
const SEP_WINDOWS: Seg = { text: ' || ', dim: true }

/**
 * One window of the merged row, without its zone: the zone is named once at the end of the row (`usageRow`), so it comes back apart.
 * Same forms as `usageLine`, but nothing is padded or aligned (the windows share a row): 0 `strip bar pct% ↻when`, 1 `bar pct% ↻when`,
 * 2 `fill pct% ↻when`, 3 `pct%`. A window with no reset time is `42% used` in every form; one without a reading is `DAY --`
 * (form 0 keeps the strip of the last round before the sign).
 */
function usagePiece(w: RateWindow, nowMs: number, form: UsageForm): { segs: Seg[]; zone: string } {
  const tone = toneOf(w, nowMs)
  const used = usedOf(w)
  const label: Seg = { text: ROW_LABEL[w.label]! }
  if (w.unknown) return { segs: [label, ...(form === 0 && w.prev ? [...stripSegs(w, nowMs), { text: ' ' }] : []), { text: UNKNOWN_SIGN }], zone: '' }
  if (w.resetsAt === null) return { segs: [label, { text: `${used}% used`, color: tone }], zone: '' }
  const week = w.sec === RATE_WINDOW_7D_SEC
  const reset = w.resetsAt === null ? null : formatResetShort(w.resetsAt, nowMs, undefined, week)
  const pct: Seg = { text: `${used}%`, color: tone }
  if (form === 3) return { segs: [label, pct], zone: '' }
  const at: Seg[] = reset !== null ? [{ text: ` ${RESET_GLYPH}${reset.when}` }] : []
  const zone = reset?.zone ?? ''
  if (form === 2) return { segs: [label, { text: '█', color: tone }, { text: ' ' }, pct, ...at], zone }
  const bar: Seg = { text: usageBar(used, markerOf(w)), color: tone }
  const tail: Seg[] = [bar, { text: ' ' }, pct, ...at]
  if (form === 1) return { segs: [label, ...tail], zone }
  return { segs: [label, ...stripSegs(w, nowMs), { text: ' ' }, ...tail], zone }
}

/**
 * The band's usage row (T20261216-324587): `DAY` and `WEEK` on one row joined by ` || `, `reset` drawn as `↻`, the timezone once
 * after the last clock. One window reported means just that one, no `||`. The widest of the four forms that fits `width`; the row is
 * never dropped (only an absurdly narrow terminal cuts it, in `fitRow`). With usage-mode data the mode is a cell of the main row,
 * and this row is drawn in full or not at all (owner, T20261220-125644: "if at narrow, we only keep \"mode\", no need for DAY
 * and WEEK"). [] when no window is reported. `/hud details` keeps its two aligned rows (`usageLines`).
 */
export function usageRow(snap: Snapshot, width: number, nowMs: number): Seg[] {
  const ws = rateWindows(snap, nowMs)
  if (ws.length === 0) return []
  const build = (form: UsageForm): Seg[] => {
    const pieces = ws.map(w => usagePiece(w, nowMs, form))
    const last = pieces.findLastIndex(p => p.zone !== '') // the zone follows the last clock of the row
    return pieces.flatMap((p, i) => [...(i > 0 ? [SEP_WINDOWS] : []), ...p.segs, ...(i === last ? [{ text: ` ${p.zone}` }] : [])])
  }
  let row = build(0)
  if (snap.helper?.usage_mode) return widthOf(row) <= width ? row : []
  for (const form of [1, 2, 3] as UsageForm[]) {
    if (widthOf(row) <= width) break
    row = build(form)
  }
  return row
}

/** Jobs cell: green READY when nothing runs, yellow WORKING (N) otherwise; `withCount: false` is the narrow form. */
export function jobState(running: number, withCount = true): { text: string; color: Tone } {
  if (running <= 0) return { text: 'READY', color: 'success' }
  return { text: withCount ? `WORKING (${running})` : 'WORKING', color: 'warning' }
}

export function meter(left: number, width = 10): string {
  const filled = Math.max(0, Math.min(width, Math.round((left / 100) * width)))
  return '▓'.repeat(filled) + '░'.repeat(width - filled)
}

/** `alert`: part of a RED CI row (the retro look draws it bold and underlined). `mark`: one of the two marks below. */
export type Seg = { text: string; color?: string; dim?: boolean; bold?: boolean; alert?: boolean; gray?: boolean; mark?: 'ok' | 'fail' }

/** The one pair of marks of the HUD (T20261226-246737): success or done, and failure. Plain text characters, one column each.
 * The renderer draws a `mark` segment bold, green or red (`MARK_COLOR`); the text beside it keeps its colour. */
export const OK_MARK: Seg = { text: '✓', mark: 'ok' }
export const FAIL_MARK: Seg = { text: '✗', mark: 'fail' }

/** Timestamp format of the last-input field, in one place: local HH:MM, plus "Mon D" when not today. */
export function formatStamp(epochSec: number, nowMs: number = Date.now()): string {
  const d = new Date(epochSec * 1000)
  const now = new Date(nowMs)
  const hm = `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
  if (d.toDateString() === now.toDateString()) return hm
  return `${d.toLocaleString('en-US', { month: 'short' })} ${d.getDate()} ${hm}`
}

export function truncate(text: string, max: number): string {
  if (max <= 0) return ''
  return text.length <= max ? text : text.slice(0, Math.max(1, max - 1)) + '…'
}

/** Layout tier by terminal width: tiny below 70 columns, compact below 100, wide from 100 up. */
export type Tier = 'tiny' | 'compact' | 'wide'
export const TINY_BELOW = 70
export const COMPACT_BELOW = 100

export function tierOf(columns: number): Tier {
  return columns < TINY_BELOW ? 'tiny' : columns < COMPACT_BELOW ? 'compact' : 'wide'
}

/** Cuts at a word boundary (never mid-word unless the first word alone is too long) and adds "…". */
export function truncateWords(text: string, max: number): string {
  if (max <= 0) return ''
  if (text.length <= max) return text
  const head = text.slice(0, Math.max(1, max - 1))
  const cut = head.lastIndexOf(' ')
  const kept = cut >= Math.floor(max / 3) && text[head.length] !== ' ' ? head.slice(0, cut) : head
  return kept.trimEnd() + '…'
}

type Variants = Seg[][]
/** `spark`: the weekly trend after the cell's own text, the first thing a narrow row gives up. */
type Item = { field: string; variants: Variants; at: number; spark?: Seg[] }

const joinText = (segs: Seg[]) => segs.map(s => s.text).join('')
/** Columns a text takes: its length when it is plain ASCII (the hot path: fitRow asks hundreds of times), the display width (wide emoji such as `⏳` take two) otherwise. */
const ASCII_ONLY = /^[\x20-\x7e]*$/
const WIDTHS = new Map<string, number>() // fitRow asks for the same few strings over and over; displayWidth walks every code point
const textWidth = (text: string) => {
  if (ASCII_ONLY.test(text)) return text.length
  let n = WIDTHS.get(text)
  if (n === undefined) {
    if (WIDTHS.size > 2000) WIDTHS.clear()
    n = displayWidth(text)
    WIDTHS.set(text, n)
  }
  return n
}
/** Characters of the text with their columns, an emoji selector kept with its symbol (so a cut or a break never separates `🅿` from its U+FE0F). */
function units(text: string): Array<[string, number]> {
  const out: Array<[string, number]> = []
  for (const [ch, w] of cellWidths(text)) {
    const last = out[out.length - 1]
    if (ch === '\uFE0F' && last) out[out.length - 1] = [last[0] + ch, last[1] + w]
    else out.push([ch, w])
  }
  return out
}
/** The text without its last `cols` columns (a wide character that straddles the cut goes whole; an emoji selector counts with its symbol, so `🅿️` is 2). */
export function cutTail(text: string, cols: number): string {
  const cs = units(text)
  let left = cols
  while (left > 0 && cs.length > 0) left -= cs.pop()![1]
  return cs.map(([ch]) => ch).join('')
}
const widthOf = (segs: Seg[]) => segs.reduce((n, s) => n + textWidth(s.text), 0)
const SEP = ' │ '
const CI_LOOK: Record<CiState, { glyph?: string; mark?: Seg; word: string; color: string }> = {
  passing: { mark: OK_MARK, word: 'passing', color: 'success' },
  failing: { mark: FAIL_MARK, word: 'failing', color: 'error' },
  running: { glyph: '◐', word: 'running', color: 'warning' },
  unknown: { glyph: '?', word: 'unknown', color: 'inactive' },
}

/** The state's sign and, with `word`, its name: a mark is its own segment. */
function ciHead(state: CiState, word: boolean): Seg[] {
  const look = CI_LOOK[state]
  if (!look.mark) return [{ text: look.glyph + (word ? ` ${look.word}` : ''), color: look.color }]
  return [look.mark, ...(word ? [{ text: ` ${look.word}`, color: look.color }] : [])]
}

/** Autopilot counts as ON while working, backing off, idle/capped/probed or paused; off (no record) is OFF. */
export function isApOn(snap: Snapshot): boolean {
  const p = snap.helper?.autopilot?.prefix
  return p === '[r]' || p === '[b]' || p === '[i]' || p === '[p]'
}

/** Last path segment; '' for an empty path. */
export function baseName(path: string): string {
  const parts = path.split('/').filter(p => p !== '')
  return parts.length ? parts[parts.length - 1]! : ''
}

/** True when `cwd` is `root` or below it. */
export function isWithin(cwd: string, root: string): boolean {
  const r = root.replace(/\/+$/, '')
  return cwd === r || cwd.startsWith(r + '/')
}

/** MM-DD of a run, local time. */
function shortDate(epochSec: number): string {
  const d = new Date(epochSec * 1000)
  return `${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

/** Seconds as a short duration: `45m`, `4h`, `4.5h`. */
function shortDuration(sec: number): string {
  if (Math.round(sec / 60) < 60) return `${Math.max(1, Math.round(sec / 60))}m`
  return `${(Math.round(sec / 360) / 10).toString()}h`
}

const dayStart = (d: Date): number => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()

/** `HH:MM` local, with ` +Nd` when that is not today. */
function clock(epochSec: number, nowMs: number): string {
  const d = new Date(epochSec * 1000)
  const days = Math.round((dayStart(d) - dayStart(new Date(nowMs))) / 86400000)
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}${days > 0 ? ` +${days}d` : ''}`
}

/**
 * The ETA text of a running run, or '' (not running, no `eta`). Local time.
 * - spread (max - min) <= half the median: one time from the median, `ETA 18:40`, overdue once past it.
 * - wider spread: a range from the fastest to the slowest recent run, `ETA 14:20-19:05` (the first time is never earlier than now), overdue once past the slowest.
 * - overdue: `over usual (4h)`, the median duration, never a negative time.
 */
export function ciEta(ci: Ci, nowMs: number): string {
  const e = ci.eta
  if (ci.state !== 'running' || !e) return ''
  const now = nowMs / 1000
  const wide = e.max - e.min > e.typ / 2
  if (now > e.start + (wide ? e.max : e.typ)) return `over usual (${shortDuration(e.typ)})`
  return wide ? `ETA ${clock(Math.max(e.start + e.min, now), nowMs)}-${clock(e.start + e.max, nowMs)}` : `ETA ${clock(e.start + e.typ, nowMs)}`
}

/** A CI that must be unmissable: failing (also timed out). Yellow and green rows get no extra highlight. */
export const isCiRed = (ci: Ci): boolean => ci.state === 'failing'

/**
 * The CI row, alone on the top line: `CI (workflow) ✗ failing 10-28 (2h ago)`, shrinking to `CI ✗ failing 10-28 (2h ago)`,
 * `CI ✗ 10-28 (2h ago)`, `CI ✗ 10-28`, `CI ✗`. A red row ends with the failed run's address (no scheme, so terminals link it): `... (2h ago) github.com/o/r/actions/runs/1`; the workflow name and the state word go before it, and it drops together with the ETA when nothing else can shrink. Red rows flag every segment `alert` (the retro look draws the row bold and underlined; NO_COLOR keeps the bold and the underline).
 */
function ciRowVariants(ci: Ci, workflow: string, nowMs: number): Variants {
  const look = CI_LOOK[ci.state]
  const red = isCiRed(ci)
  const date = ci.at > 0 ? ` ${shortDate(ci.at)}` : ''
  const eta = ciEta(ci, nowMs)
  const mk = (wf: boolean, word: boolean, age: boolean, dateOn: boolean, etaOn = false, urlOn = false): Seg[] => {
    const segs: Seg[] = [
      { text: 'CI ', bold: true },
      ...(wf ? [{ text: `(${truncate(workflow, 30)}) `, dim: true }] : []),
      ...ciHead(ci.state, word),
      ...(etaOn && eta ? [{ text: ` ${eta}`, color: look.color }] : []),
      ...(dateOn && date ? [{ text: date, color: look.color }] : []),
      ...(age ? ageSegs(ci.at, nowMs) : []),
      ...(urlOn && red && ci.url ? [{ text: ` ${ci.url.replace(/^https:\/\//, '')}` }] : []),
    ]
    return red ? segs.map(x => ({ ...x, alert: true, bold: true, dim: false })) : segs
  }
  return [mk(true, true, true, true, true, true), mk(false, true, true, true, true, true), mk(false, false, true, true, true, true), mk(false, false, false, true), mk(false, false, false, false)]
}

/**
 * The `/hud details` form of the CI cell, under the `CI` label: `pointer · ✓ passing (tests, 2h ago)`. It names the repository
 * it reports (CI stays with the session's clone, which `/repo switch` can leave behind the CLONE row), then the state, the ETA
 * while running, the workflow (without `.yml`) with the age, and on red the run's address. A failing cell is all highlighted (bold, underlined).
 */
function ciDetailSegs(ci: Ci, workflow: string, nowMs: number): Seg[] {
  const look = CI_LOOK[ci.state]
  const red = isCiRed(ci)
  const eta = ciEta(ci, nowMs)
  const about = [truncate(workflow.replace(/\.ya?ml$/, ''), 30), ...(ci.at > 0 ? [formatAge(ci.at, nowMs)] : [])].join(', ')
  const segs: Seg[] = [
    ...(ci.repo ? [{ text: ci.repo }, { text: ' · ', dim: true }] : []),
    ...ciHead(ci.state, true),
    ...(eta ? [{ text: ` ${eta}`, color: look.color }] : []),
    { text: ` (${about})`, dim: true },
    ...(red && ci.url ? [{ text: ` ${ci.url.replace(/^https:\/\//, '')}` }] : []),
  ]
  return red ? segs.map(x => ({ ...x, alert: true, bold: true, dim: false })) : segs
}

/**
 * The top CI row (CI, then the nightly cell when it has data and `fields` has it), or null (nothing configured or answered, or switched off in `fields`). Starts full at every width.
 * It is the one configured CI workflow only (red or green); other workflows are not shown (owner decision d143).
 */
function ciRow(snap: Snapshot, cfg: HudConfig, width: number, nowMs: number): { row: Seg[]; nightly: boolean } | null {
  const ci = snap.helper?.ci
  if (!cfg.ci || !ci) return null
  // The nightly cell rides right after the CI cell (T20261220-125644). It shrinks first, then CI shrinks, and the nightly is dropped
  // from this row last (`nightly: false`): the main row then carries it, as before.
  const n = snap.helper?.nightly
  const withNightly = !!n && cfg.fields.includes('nightly')
  const items: Item[] = [{ field: 'ci', variants: ciRowVariants(ci, cfg.ci.workflow, nowMs), at: 0 }]
  if (withNightly) items.push({ field: 'nightly', variants: nightlyVariants(n!, false), at: 0 })
  const steps = [...(withNightly ? ['step:nightly', 'step:nightly'] : []), 'step:ci', 'step:ci', 'step:ci', 'step:ci', 'step:ci', ...(withNightly ? ['drop:nightly'] : [])]
  const row = fitRow(items, steps, width)
  return { row, nightly: withNightly && row.some(x => x.text.startsWith('nightly ')) }
}

/**
 * Latest unknown (or older than installed): `ccxp 5.1.1` (dim). Same as latest: `ccxp 5.1.1 (latest)`, "(latest)" in
 * success, narrowing to `ccxp 5.1.1 ✓`. A newer release: `ccxp 5.1.1 (5.2.0 available)`, the new number in the
 * suggestion colour, narrowing to `ccxp ↑5.2.0` then `↑5.2.0`. "latest" is only said after a successful comparison.
 */
export function versionState(p: PluginVersion): 'available' | 'latest' | 'unknown' {
  if (!p.latest) return 'unknown'
  if (isNewer(p.latest, p.installed)) return 'available'
  return p.latest === p.installed ? 'latest' : 'unknown'
}

function versionVariants(p: PluginVersion): Variants {
  const state = versionState(p)
  if (state === 'unknown') return [[{ text: `ccxp ${p.installed}`, dim: true }]]
  if (state === 'latest') {
    return [
      [{ text: `ccxp ${p.installed} `, dim: true }, { text: '(latest)', color: 'success' }],
      [{ text: `ccxp ${p.installed} `, dim: true }, OK_MARK],
    ]
  }
  const up = { text: p.latest as string, color: 'suggestion' }
  return [
    [{ text: `ccxp ${p.installed} (`, dim: true }, up, { text: ' available)', dim: true }],
    [{ text: 'ccxp ↑', dim: true }, up],
    [{ text: '↑', dim: true }, up],
  ]
}

/** The number of commits after the installed release, details only: `3 unreleased` (a count, never the commit subjects). */
function unreleasedVariants(u: NonNullable<PluginVersion['unreleased']>): Variants {
  return [[{ text: `${u.count} unreleased`, color: 'suggestion' }]]
}

function apVariants(ap: Autopilot): Variants {
  const paused = ap.prefix === '[p]'
  // Idle, capped or probed (still on): name the state so a quiet loop is not mistaken for a working one.
  const quiet = ap.prefix === '[i]' ? ap.last_outcome : ''
  const mk = (merged: string, loops: string, pause: string): Seg[] => {
    const segs: Seg[] = [{ text: 'AP ', bold: true }]
    if (pause) segs.push({ text: pause, color: 'warning' }, { text: ' ' })
    if (quiet) segs.push({ text: quiet, color: 'warning' }, { text: ' ' })
    segs.push({ text: ap.requested_hr > 0 ? `${ap.elapsed_hr}/${ap.requested_hr}h` : `${ap.elapsed_hr}h` })
    if (ap.stuck > 0) segs.push({ text: ` ⚠${ap.stuck}`, color: 'error' })
    segs.push({ text: ` ${loops} ` }, OK_MARK, { text: ` ${merged}`, color: ap.merged > 0 ? 'success' : undefined, dim: ap.merged === 0 })
    return segs
  }
  return [
    mk(`${ap.merged} merged`, `${ap.cycle} loops`, paused ? '⏸ paused' : ''),
    mk(`${ap.merged}`, `${ap.cycle} loops`, paused ? '⏸' : ''),
    mk(`${ap.merged}`, `${ap.cycle}L`, paused ? '⏸' : ''),
  ]
}

/**
 * How the autopilot's parallelism is used: running cycles (the state's fresh `slots`, helper field `busy_slots`) against
 * the effective `max_dop`. `routine` = the cycles routine picks may fill (max_dop less the reserved slots; all of max_dop
 * while `reserved_slots` is unknown); `capped` = the running ROUTINE cycles (urgent ones run in the reserved slots and are
 * left out) are at or above it, or no slot is physically free (running >= max_dop): the cases where `routine-free` is 0. Null without a config answer.
 */
function dopUse(h: HelperData | null): { max: number; reserved: number | null; routine: number; running: number; capped: boolean; quota?: { state: 'reduced' | 'floor'; effective: number } } | null {
  const c = h?.ap_config
  if (!c) return null
  const reserved = c.reserved_slots === null ? null : Math.min(c.reserved_slots, Math.max(0, c.max_dop - 1)) // the autopilot keeps at least one routine slot
  const routine = c.max_dop - (reserved ?? 0)
  const running = h?.autopilot?.busy_slots ?? 0
  // Urgent cycles run in the reserved slots: only the others count against the routine limit.
  const routineBusy = Math.min(running, h?.autopilot?.busy_routine ?? running)
  return { max: c.max_dop, reserved, routine, running, capped: running > 0 && (routineBusy >= routine || running >= c.max_dop), quota: c.quota }
}

/** Band cell `dop 8/16` (running cycles / max_dop); warning-coloured at the routine limit. One form: it drops whole when the row is tight. */
function dopBandSegs(h: HelperData | null): Seg[] | null {
  const u = dopUse(h)
  if (!u) return null
  // Quota steering (opt-in) lowers the effective value: the cell shows it, in the warning colour.
  if (u.quota) return [{ text: `dop ${u.running}/${u.quota.effective}`, color: 'warning' }]
  return [{ text: `dop ${u.running}/${u.max}`, color: u.capped ? 'warning' : undefined }]
}

/**
 * Details cell: `max_dop 16 (14 routine + 2 reserved) · 8 running`; without the reserved key `max_dop 16 · 8 running`.
 * Running above the limit (max_dop lowered under live cycles) says so: `6 running (limit lowered)`. With the autopilot
 * off the cell is just the dim configured value: `max_dop 16`.
 */
function dopDetailSegs(h: HelperData | null): Seg[] | null {
  const u = dopUse(h)
  if (!u) return null
  const on = !!h?.autopilot
  const base = u.reserved === null ? `max_dop ${u.max}` : `max_dop ${u.max} (${u.routine} routine + ${u.reserved} reserved)`
  const segs: Seg[] = [{ text: base, dim: !on }]
  if (on) segs.push({ text: ` · ${u.running} running${u.running > u.max ? ' (limit lowered)' : ''}`, color: u.capped ? 'warning' : undefined })
  if (on && u.quota) segs.push({ text: ` · quota ${u.quota.state === 'floor' ? 'floor, new dispatch paused' : 'reduced'}: effective ${u.quota.effective}`, color: 'warning' })
  return segs
}

/**
 * The autopilot's progress cell, most to least detail (the same glyphs as the WORK row's finished group):
 * `✓ 8/24h ▲ 🔁26 AVG = 5.2/day`, `✓ 8▲/🔁26 AVG 5.2/d`, then (narrowest only) `✓ 8▲`.
 * `✓` = merged in the rolling last 24 h, `🔁` = loops (cycles) in it, `AVG` = merged per day over the autopilot's lifetime.
 * The arrow sits right after the 24h merged count and compares it with the lifetime average per 24 h:
 * green `▲` above, red `▼` below, NO arrow when equal (both compared at the displayed one decimal, which
 * the helper's `trend` already is), none for an estimate (`~`) and none when the helper reports no trend. The colour is a theme
 * token (`success` / `error`), so under NO_COLOR the glyph stays and only the colour drops.
 * `~8` = the 24h count is an ESTIMATE from the state's calendar-day counters (the history log does not yet
 * cover the whole window, see `autopilot-state.sh stats`): it can be too high or too low, so an estimate gets
 * no arrow. No mark = exact. The cell always shows the 24h number: with no history it is an exact 0 (no cycle
 * in the window) or the `~` estimate.
 */
export function apStatsVariants(ap: Autopilot): Variants | null {
  const st = ap.stats
  if (!st) return null
  const avg = st.avg_merged_24h.toFixed(1)
  const n = `${st.approx ? '~' : ''}${st.merged_24h}`
  const glyph = st.approx ? '' : st.trend === 'up' ? '▲' : st.trend === 'down' ? '▼' : ''
  const color = st.trend === 'up' ? ('success' as const) : ('error' as const)
  const mk = (head: string, gap: string, rest: string, tail: string): Seg[] => [
    OK_MARK,
    { text: head },
    ...(glyph ? [{ text: `${gap}${glyph}`, color }] : []),
    ...(rest ? [{ text: rest }] : []),
    ...(tail ? [{ text: tail, dim: true }] : []),
  ]
  const c = st.cycles_24h
  return [
    mk(` ${n}/24h`, ' ', ` 🔁${c}`, ` AVG = ${avg}/day`),
    mk(` ${n}`, '', `/🔁${c}`, ` AVG ${avg}/d`),
    mk(` ${n}`, '', '', ''),
  ]
}

/**
 * The WORK row's finished-tasks group (details only), widest first: `✓ 8/24h ▲ AVG(28d) = 9.3/day`, `✓ 8▲ AVG 9.3/d`, `✓ 8▲`.
 * The count is the tasks finished in the rolling last 24 h, the average is tasks per day over the last `window_days` days
 * (28, or the journal's own span in days when it is younger: `AVG(9d)`), both from dev/JOURNAL, at one decimal; a green `▲`
 * above, a red `▼` below, NO arrow when equal at that decimal. No stats, no group. Nothing else is shown: no lifetime figure,
 * total or first-entry date.
 */
function jobStatsVariants(st: JobStats | null | undefined): Seg[][] | null {
  if (!st) return null
  const glyph = st.trend === 'up' ? '▲' : st.trend === 'down' ? '▼' : ''
  const color = st.trend === 'up' ? ('success' as const) : ('error' as const)
  const avg = st.avg_finished_day.toFixed(1)
  const arrow = (lead: string): Seg[] => (glyph ? [{ text: `${lead}${glyph}`, color }] : [])
  return [
    [OK_MARK, { text: ` ${st.finished_24h}/24h` }, ...arrow(' '), { text: ` AVG(${st.window_days}d) = ${avg}/day`, dim: true }],
    [OK_MARK, { text: ` ${st.finished_24h}` }, ...arrow(''), { text: ` AVG ${avg}/d`, dim: true }],
    [OK_MARK, { text: ` ${st.finished_24h}` }, ...arrow('')],
  ]
}

/**
 * The WORK row's jobs group: `WORKING 🔨 3 🅿️ 2` (yellow), or `READY 🅿️ 0` (green, no hammer count) when nothing runs; the parked count is dim at 0.
 * Queued jobs (refused by the usage-mode gate) add `⏳ 1` (yellow) after the state, only above 0: `WORKING 🔨 2 ⏳ 1 🅿️ 0`.
 */
function jobsGroupSegs(running: number, parked: number, queued = 0): Seg[] {
  const state: Seg = running > 0 ? { text: `WORKING 🔨 ${running}`, color: 'warning' } : { text: 'READY', color: 'success' }
  const wait: Seg[] = queued > 0 ? [{ text: ' ' }, { text: `${QUEUED} ${queued}`, color: 'warning' }] : []
  return [state, ...wait, { text: ' ' }, { text: `${PARK} ${parked}`, dim: parked === 0 }]
}

/** The separator between the WORK row's groups. */
const WORK_SEP = ' | '

/** Commits behind this many or more turn the behind count to the warning colour (a stale clone); fewer stay neutral. */
export const BEHIND_WARN = 20

/**
 * ` ↑2 ↓134` after the branch: ahead in the neutral colour, behind neutral under BEHIND_WARN and warning from it.
 * `withAhead` false keeps only the behind count (the narrow forms). Nothing when level or unknown.
 */
function behindSegs(b: Behind | null, withAhead: boolean): Seg[] {
  if (!b) return []
  const segs: Seg[] = []
  if (withAhead && b.ahead > 0) segs.push({ text: ` ↑${b.ahead}`, dim: true })
  if (b.behind > 0) segs.push({ text: ` ↓${b.behind}`, ...(b.behind >= BEHIND_WARN ? { color: 'warning' as const } : { dim: true }) })
  return segs
}

/**
 * The repo cell, most to least detail:
 * `[→ ][⇄ ]owner/name[ (switched)] @ branch[ ↑ahead][ ↓behind]* (wt X) (account) (root: X)`. It follows the session cwd (the helper is
 * run for it, unless the `/repo switch` pointer names another clone: then the helper describes that clone and `⇄ ` leads,
 * with ` (switched)` after the name in the two widest forms). `→` leads for a couple of refreshes after the working repo changed; `(root: X)` shows
 * when a shell cd left the session root; a detached HEAD reads `detached <sha>`; `↑N ↓M` = commits ahead of and behind the
 * remote (warning colour from BEHIND_WARN behind; the narrow forms keep only `↓M`); `*` = changed
 * tracked files. Shrinking drops the worktree, then the account, then shortens the names, last the branch.
 */
function repoVariants(snap: Snapshot): Variants | null {
  const h = snap.helper
  const full = h?.repo_slug || h?.repo
  if (!h || !full) return null
  const root = snap.sessionRoot && h.cwd && !isWithin(h.cwd, snap.sessionRoot) ? baseName(snap.sessionRoot) : ''
  const dirty = h.dirty !== null && h.dirty > 0
  const where = h.branch || (h.head ? `detached ${h.head}` : '')
  const switched = !!h.active_repo
  const build = (o: { name: number; slug: boolean; branch: number; wt: boolean; acct: boolean; root: number; gap?: 'both' | 'behind'; sw?: boolean }): Seg[] => {
    const segs: Seg[] = []
    if (snap.moved) segs.push({ text: '→ ', color: 'suggestion', bold: true })
    if (switched) segs.push({ text: '⇄ ', color: 'suggestion', bold: true })
    segs.push({ text: truncate(o.slug ? full : baseName(full) || full, o.name), bold: true })
    if (switched && o.sw) segs.push({ text: ' (switched)', color: 'suggestion' })
    if (where && o.branch > 0) segs.push({ text: ` @ ${truncate(where, o.branch)}` })
    if (o.gap && h.branch) segs.push(...behindSegs(h.behind, o.gap === 'both'))
    if (dirty) segs.push({ text: '*', color: 'warning' })
    if (o.wt && h.worktree) segs.push({ text: ` (wt ${truncate(h.worktree, 24)})`, dim: true })
    if (o.acct && h.gh_account) segs.push({ text: ` (${truncate(h.gh_account, 24)})`, dim: true })
    if (o.root > 0 && root) segs.push({ text: ` (root: ${truncate(root, o.root)})`, color: 'warning' })
    return segs
  }
  const all = [
    build({ name: 48, slug: true, branch: 40, wt: true, acct: true, root: 20, gap: 'both', sw: true }),
    build({ name: 48, slug: true, branch: 40, wt: false, acct: true, root: 20, gap: 'both', sw: true }),
    build({ name: 48, slug: true, branch: 40, wt: false, acct: false, root: 20, gap: 'both' }),
    build({ name: 24, slug: false, branch: 24, wt: false, acct: false, root: 20, gap: 'both' }),
    build({ name: 16, slug: false, branch: 14, wt: false, acct: false, root: 10, gap: 'behind' }),
    build({ name: 16, slug: false, branch: 0, wt: false, acct: false, root: 0 }),
  ]
  // Identical neighbours would waste a shrink step.
  const out: Variants = []
  for (const v of all) if (out.length === 0 || joinText(out[out.length - 1]!) !== joinText(v)) out.push(v)
  return out
}

function itemFor(field: Field | 'mode', snap: Snapshot, cfg: HudConfig, nowMs: number = Date.now()): Item | null {
  const h = snap.helper
  const one = (...v: Seg[][]): Item => ({ field, variants: v, at: 0 })
  switch (field) {
    case 'repo': {
      const v = repoVariants(snap)
      return v ? one(...v) : null
    }
    case 'branch': {
      const b = h?.branch
      return b ? one([{ text: ` ${b}` }], [{ text: ` ${truncate(b, 24)}` }], [{ text: ` ${truncate(b, 14)}` }]) : null
    }
    case 'task': {
      if (!h?.task_id) return null
      const t = h.task_title
      const v: Variants = []
      if (t) v.push([{ text: truncateWords(`${h.task_id} ${t}`, 60) }], [{ text: truncateWords(`${h.task_id} ${t}`, 40) }])
      v.push([{ text: h.task_id }])
      return one(...v)
    }
    case 'ap': {
      const ap = h?.autopilot
      return ap ? one(...apVariants(ap)) : null
    }
    case 'ctx': {
      if (snap.ctxLeft === null) return null
      const left = Math.round(snap.ctxLeft)
      const color = ctxTone(left, cfg)
      return one([{ text: `ctx ${left}% ${meter(left)}`, color }], [{ text: `ctx ${left}%`, color }])
    }
    case 'jobs': {
      const led = h?.ledger
      if (!led) return null // no ledger: no READY either
      const n = led.running.length
      const full = jobState(n)
      const slim = jobState(n, false)
      // Queued jobs (refused by the usage-mode gate): `⏳ 2` after the state, `⏳2` when narrow; nothing at 0, so the cell is unchanged.
      const nq = led.queued ?? 0
      const qFull: Seg[] = nq > 0 ? [{ text: ` ${QUEUED} ${nq}`, color: 'warning' }] : []
      const qSlim: Seg[] = nq > 0 ? [{ text: ` ${QUEUED}${nq}`, color: 'warning' }] : []
      const ses = h?.session
      const anchor = h?.anchor_chip ?? ''
      if (ses) {
        // Two or more live sessions: the session label chip, this session's count, then `+N other sessions` (T20261211-369114).
        // The chip is the anchor (`pointer · lsc-pa` after a /repo switch) when the registry record has one (T20261212-121402).
        const chip: Seg = { text: anchor || ses.label, bold: true }
        const sep: Seg = { text: ' · ', dim: true }
        const more = `+${ses.others} other ${ses.others === 1 ? 'session' : 'sessions'}`
        return one(
          [chip, sep, { text: full.text, color: full.color }, ...qFull, sep, { text: more, dim: true }],
          [chip, sep, { text: full.text, color: full.color }, ...qFull, sep, { text: `+${ses.others}`, dim: true }],
          [chip, sep, { text: slim.text, color: slim.color }, ...qSlim],
          [{ text: full.text, color: full.color }, ...qFull],
          [{ text: slim.text, color: slim.color }, ...qSlim],
        )
      }
      if (anchor) {
        const chip: Seg = { text: anchor, bold: true }
        const sep: Seg = { text: ' · ', dim: true }
        return one(
          [chip, sep, { text: full.text, color: full.color }, ...qFull],
          [chip, sep, { text: slim.text, color: slim.color }, ...qSlim],
          [{ text: full.text, color: full.color }, ...qFull],
          [{ text: slim.text, color: slim.color }, ...qSlim],
        )
      }
      return one([{ text: full.text, color: full.color }, ...qFull], ...(nq > 0 ? [[{ text: full.text, color: full.color }, ...qSlim]] : []), [{ text: slim.text, color: slim.color }, ...qSlim])
    }
    case 'queue': {
      const q = h?.queue
      return q ? one(...queueVariants(q, false)) : null
    }
    case 'mode': {
      const m = modeSegs(snap, nowMs)
      return m.length > 0 ? one(m) : null
    }
    case 'local': {
      const m = h?.local ? localSegs(h.local) : []
      return m.length > 0 ? one(m) : null
    }
    case 'nightly': {
      const n = h?.nightly
      return n ? one(...nightlyVariants(n, false)) : null
    }
    case 'kpi': {
      const k = h?.kpi
      return k ? one(...kpiVariants(k)) : null
    }
    case 'rca': {
      const r = h?.rca
      return r ? one(...rcaVariants(r)) : null
    }
    case 'hub': {
      const hb = h?.hub
      return hb ? one(...hubVariants(hb)) : null
    }
    case 'issues': {
      const i = h?.issues
      return i ? one(...issuesVariants(i, false)) : null
    }
    case 'bus': {
      const b = h?.bus
      return b ? one(...busVariants(b)) : null
    }
    case 'ci':
      return null // the CI cell has its own row (ciRow), never a cell of the main row
    case 'rate':
      return null // the usage is a row of its own (usageRow), never a cell of the main row
    case 'lastat': {
      const at = h?.last_input_at
      return at ? one([{ text: `you ${formatStamp(at, nowMs)}`, dim: true }], [{ text: formatStamp(at, nowMs), dim: true }]) : null
    }
    case 'ver':
      // `ver0` (installed only, or `(latest)`) shrinks to `✓` then is dropped early; `ver` (an update is available) is kept almost to the end.
      return cfg.version && h?.plugin ? { field: versionState(h.plugin) === 'available' ? 'ver' : 'ver0', variants: versionVariants(h.plugin), at: 0 } : null
  }
}

/** The SESSION detail cell: `session ccxp-skills · +1 other session (shop-api)`; only while two or more sessions are live. */
function sessionDetailSegs(se: SessionInfo): Seg[] {
  const names = se.other_labels.length ? ` (${se.other_labels.join(', ')})` : ''
  return [{ text: 'session ' }, { text: se.label, bold: true }, { text: ` · +${se.others} other ${se.others === 1 ? 'session' : 'sessions'}${names}`, dim: true }]
}

/**
 * Glyphs of the queue cell: `📋` total, `🟢` ready, `🔗` waiting on deps (JSON key `blocked` = waiting on an open task, `depends_on`),
 * `📚` epics, `🔒` claimed by another session, `🙋` needs a human. All are Emoji_Presentation: two columns each.
 */
export const QUEUE_GLYPHS = { total: '📋', ready: '🟢', blocked: '🔗', epic: '📚', claimed: '🔒', needs: '🙋' } as const

/**
 * Details (`full`): `📋 44 @main = 🟢30 🔗6 📚3 🔒2 🙋1` (the branch the queue is read at; `@wt` = the working tree, origin unavailable).
 * The one-row band (`!full`): `📋44 🟢30 🔗6 📚3`, shrinking to `📋30/44` (ready/total); it names the branch only when it is not
 * `main` or `master`, and always `@wt` for the working-tree fallback. `🔒` (claimed by another session) and `🙋` (needs a human)
 * show only above 0; the other counts stay and read dim at 0, ready is green above 0. The autopilot's own claims are not here: the
 * AUTOPILOT section shows them as `claimed`.
 */
export function queueVariants(q: Queue, full: boolean): Variants {
  const G = QUEUE_GLYPHS
  const parts: Array<[string, number, boolean]> = [
    [G.ready, q.ready, true],
    [G.blocked, q.blocked, false],
    [G.epic, q.epic, false],
  ]
  if (q.claimed > 0) parts.push([G.claimed, q.claimed, false])
  if ((q.needs ?? 0) > 0) parts.push([G.needs, q.needs ?? 0, false])
  const cells: Seg[] = parts.flatMap(([g, n, ready], i): Seg[] => [
    ...(i > 0 ? [{ text: ' ' }] : []),
    { text: `${g}${n}`, dim: n === 0 && !ready, color: ready && n > 0 ? 'success' : undefined },
  ])
  const where = q.branch ? `@${q.branch}` : q.fallback ? '@wt' : ''
  if (full) return [[{ text: `${G.total} ${q.total}${where ? ` ${where}` : ''} = ` }, ...cells]]
  const at = q.fallback && !q.branch ? '@wt' : q.branch && q.branch !== 'main' && q.branch !== 'master' ? `@${q.branch}` : ''
  const short: Seg[] = [{ text: `${G.total}${q.total}${at} ` }, ...cells]
  const tiny: Seg[] = [{ text: `${G.total}${q.ready}/${q.total}${at}`, color: q.ready > 0 ? 'success' : undefined }]
  return [short, tiny]
}

/**
 * The nightly cell. Band: `nightly ++-++-+ · 30d: ✓ 16 ✗ 14` (+ green, - red, . dim; the counts are the green and the red
 * days in the last 30 UTC days; no red day, no cross), then `nightly ++-++-+ ✓ 16 ✗ 14`, then `nightly ++-++-+`
 * (the strip and counts survive as long as possible; the cell is dropped last). Details (`full`) spells it out and never
 * abbreviates: `nightly ++-++-+ (last 7 days) · last 30 days: ✓ 16 green / ✗ 14 red`. A cache written before the green count
 * existed has no `green`: the count reads `✗ 14` (band) / `✗ 14 red` (details), the green part is simply absent. The marks
 * stay with NO_COLOR too (only the colour drops).
 */
export function nightlyVariants(n: Nightly, full = false): Variants {
  const strip: Seg[] = [...n.strip].map((c): Seg => ({ text: c, color: c === '+' ? 'success' : c === '-' ? 'error' : undefined, dim: c === '.' }))
  const g = n.green
  // `✓ 16 ✗ 14`; a count of failures that is zero is left out, and so is the label when there is nothing to count
  const counts = (label: string, gap: Seg, green = '', red = ''): Seg[] => {
    const ok: Seg[] = g === undefined ? [] : [OK_MARK, { text: ` ${g}${green}`, color: g > 0 ? 'success' : undefined, dim: g === 0 }]
    const bad: Seg[] = n.red > 0 ? [FAIL_MARK, { text: ` ${n.red}${red}`, color: 'error' }] : []
    if (!ok.length && !bad.length) return []
    return [{ text: label, dim: true }, ...ok, ...(ok.length && bad.length ? [gap] : []), ...bad]
  }
  const space: Seg = { text: ' ' }
  if (full) return [[{ text: 'nightly ' }, ...strip, { text: ' (last 7 days)', dim: true }, ...counts(' · last 30 days: ', { text: ' / ', dim: true }, ' green', ' red')]]
  return [
    [{ text: 'nightly ' }, ...strip, ...counts(' · 30d: ', space)],
    [{ text: 'nightly ' }, ...strip, ...counts(' ', space)],
    [{ text: 'nightly ' }, ...strip],
  ]
}

/** Hours as `Nh` below 24 and `Nd` from 24 (one decimal, no trailing zero): 28.8 -> `1.2d`, 120 -> `5d`, 5.5 -> `5.5h`. */
export function formatKpiDuration(hours: number): string {
  const trim = (x: number) => String(Math.round(x * 10) / 10)
  return hours >= 24 ? `${trim(hours / 24)}d` : `${trim(hours)}h`
}

/** Standing targets: the nightly interim target (6 of 7 days green) and the confirmed first-response target (p90 within 24 h). */
export const KPI_CI_TARGET = 6
export const KPI_TTFR_TARGET_HOURS = 24

/**
 * The ops KPI cell, from the KPI file a routine writes. Band: `CI 6/7 · SUP 4 open · TTFR 1.2d · TTR 5d`, then `CI 6/7 · SUP 4 · TTFR 1.2d`,
 * then `CI 6/7 · SUP 4`, then `CI 6/7` (the first present value). A value that misses its target (CI below 6 of 7, TTFR p90 over 24 h) is
 * drawn in the warning colour and carries a `!` (so it reads without colour). A value the file lacks is left out. TTR has no target.
 */
export function kpiVariants(k: Kpi): Variants {
  const miss = (m: boolean): Pick<Seg, 'color'> => (m ? { color: 'warning' } : {})
  const ci = (): Seg[] => k.ciGreen === undefined ? [] : [{ text: `CI ${k.ciGreen}/7${k.ciGreen < KPI_CI_TARGET ? '!' : ''}`, ...miss(k.ciGreen < KPI_CI_TARGET) }]
  const sup = (open: boolean): Seg[] => k.backlog === undefined ? [] : [{ text: `SUP ${k.backlog}${open ? ' open' : ''}` }]
  const ttfr = (): Seg[] => k.ttfrH === undefined ? [] : [{ text: `TTFR ${formatKpiDuration(k.ttfrH)}${k.ttfrH > KPI_TTFR_TARGET_HOURS ? '!' : ''}`, ...miss(k.ttfrH > KPI_TTFR_TARGET_HOURS) }]
  const ttr = (): Seg[] => k.ttrH === undefined ? [] : [{ text: `TTR ${formatKpiDuration(k.ttrH)}` }]
  const join = (parts: Seg[][]): Seg[] => parts.filter(p => p.length > 0).flatMap((p, i): Seg[] => (i > 0 ? [{ text: ' · ', dim: true }, ...p] : p))
  const out: Variants = []
  for (const v of [join([ci(), sup(true), ttfr(), ttr()]), join([ci(), sup(false), ttfr()]), join([ci(), sup(false)]), join([ci()])]) {
    if (v.length > 0 && !out.some(o => o.map(s => s.text).join('') === v.map(s => s.text).join(''))) out.push(v)
  }
  return out.length > 0 ? out : [join([sup(false), ttfr(), ttr()])]
}

/**
 * The customer-issues cell. Band: `issues 12 open / 7 undelivered · max 18 180d / 15 30d / 12 7d`, then `issues 12 open / 7 undeliv. · max 18/15/12`
 * (180d/30d/7d), then `issues 12/7`, then `issues 12`. The undelivered count is in the warning colour while above 0; the max block is
 * dim, warning-coloured when the open count is at its 180-day high. Details (`full`) never abbreviates:
 * `issues 12 open | 7 not delivered | max open 18 in 180 days / 15 in 30 days / 12 in 7 days`. A missing watermark just drops the max block.
 */
export function issuesVariants(i: Issues, full = false): Variants {
  const hw = i.hwm
  const tone = hw && i.open >= hw.d180 && hw.d180 > 0 ? 'warning' : undefined
  const und = (text: string): Seg => ({ text, color: i.undelivered > 0 ? 'warning' : undefined, dim: i.undelivered === 0 })
  if (full) {
    const long: Seg[] = [{ text: `issues ${i.open} open` }, { text: ' | ', dim: true }, und(`${i.undelivered} not delivered`)]
    if (hw) long.push({ text: ' | ', dim: true }, { text: `max open ${hw.d180} in 180 days / ${hw.d30} in 30 days / ${hw.d7} in 7 days`, dim: !tone, color: tone })
    return [long]
  }
  const head = (undTxt: string): Seg[] => [{ text: `issues ${i.open} open / ` }, und(undTxt)]
  const out: Seg[][] = []
  if (hw) {
    out.push([...head(`${i.undelivered} undelivered`), { text: ` · max ${hw.d180} 180d / ${hw.d30} 30d / ${hw.d7} 7d`, dim: !tone, color: tone }])
    out.push([...head(`${i.undelivered} undeliv.`), { text: ` · max ${hw.d180}/${hw.d30}/${hw.d7}`, dim: !tone, color: tone }])
  } else out.push(head(`${i.undelivered} undelivered`))
  out.push([{ text: `issues ${i.open}/` }, und(`${i.undelivered}`)], [{ text: `issues ${i.open}` }])
  return out
}

/** The one colour of a bus name (a profile, a `profile/session` address, a sender): it differs from every other text of the cell, and only the name is drawn in it. */
export const BUS_NAME_COLOR = 'cyan'
const nameSeg = (name: string): Seg => ({ text: `"${name}"`, color: BUS_NAME_COLOR })
/** `before` + each name (cyan) + `after`, the text around the names drawn in `color`; the names are joined by nothing, so pass one name. */
const busSegs = (color: string | undefined, before: string, names: string[], after = ''): Seg[] => [
  { text: before, ...(color ? { color } : {}) },
  ...names.map(nameSeg),
  ...(after ? [{ text: after, ...(color ? { color } : {}) }] : []),
]

/** Age of a bus peer's last activity: fresh under 15 minutes, quiet under 6 hours, stale after (T20261220-343956). */
const BUS_FRESH_SEC = 15 * 60
const BUS_QUIET_SEC = 6 * 3600

/**
 * What follows a peer's name in details: `♥` (a live session, `bus_pid_live` in the helper's cached info, no ping of its own) or `✗`
 * (no live session), then the age of its last activity (`3m`, `now`) in the fresh (green), quiet (default) or stale (amber) colour.
 * An older helper sends no `alive`: the age alone, as before.
 */
function busLiveSegs(o: { seen: number; alive?: boolean }, nowMs: number, plain: (t: string) => Seg): Seg[] {
  const out: Seg[] = []
  if (o.alive !== undefined) out.push(plain(' '), o.alive ? { text: '♥', color: 'success' } : FAIL_MARK)
  if (o.seen > 0) {
    const age = Math.max(0, nowMs / 1000 - o.seen)
    const color = age < BUS_FRESH_SEC ? 'success' : age < BUS_QUIET_SEC ? undefined : 'warning'
    const text = formatAge(o.seen, nowMs).replace(/ ago$/, '').replace('just now', 'now')
    out.push(plain(' '), color ? { text, color } : plain(text))
  }
  return out
}

/**
 * The cross-account bus cell, short on purpose (T20261216-423454). Set up (the helper sends a `name`): `BUS ↑3 ↓5` = 3 notes sent and
 * 5 received in the retention window (`~` after the arrow when the count may be low); the session's name stays out of the band (details
 * has it). Notes still queued (delivery receipts) add `⏳2`, in the warning colour once one has waited too long (`queued_late`): `BUS ↑3 ↓5 ⏳2`.
 * With unread notes (the whole cell in the warning colour) `BUS ✉2 "home" ↑3 ↓5` (`✉2` alone when the sender is unknown). Another profile
 * registered under the same name (warning colour; the counts mix two profiles, so they are left out): `BUS "work" ⚠ name shared`, then `BUS "work" ⚠`.
 * Narrow steps: the cell without the counts (`BUS ⏳2`, or `BUS ✉2` when unread), then dropped. An older helper (no `name`): only the
 * unread forms, `BUS ✉2 "home"`, then `BUS ✉2`. `full` (details) is one short row: `BUS "home/ccxp" · ↑3 ↓5 · "home" ♥ 3h`.
 */
export function busVariants(b: Bus, full = false, nowMs: number = Date.now()): Variants {
  const unreadWord = `${b.unread} unread note${b.unread === 1 ? '' : 's'}`
  if (b.name === undefined) {
    if (full) return [[...busSegs('warning', `BUS ${unreadWord}${b.from ? ' · newest from ' : ''}`, b.from ? [b.from] : [])]]
    return [busSegs('warning', b.from ? `BUS ✉${b.unread} ` : `BUS ✉${b.unread}`, b.from ? [b.from] : []), [{ text: `BUS ✉${b.unread}`, color: 'warning' }]]
  }
  // With several live sessions on this profile the details row names this session's address (`home/ccxp-skills`), not just the profile
  const many = (b.sessions ?? 0) > 1 && b.address !== undefined
  const name = many ? (b.address as string) : b.name
  const clash = b.clash === true
  const tilde = b.truncated ? '~' : ''
  const queued = b.queued ?? 0
  const lateN = b.queued_late ?? 0
  const late = lateN > 0
  const counts = `↑${tilde}${b.sent ?? 0} ↓${tilde}${b.received ?? 0}`
  const unreadTag = b.unread ? `✉${b.unread}` : ''
  if (full) {
    // Every part is a list of segments; the row's own colour (warning on a clash or unread notes) goes on its text, names keep BUS_NAME_COLOR
    const rowColor = clash || b.unread ? 'warning' : undefined
    const plain = (text: string): Seg => ({ text, ...(rowColor ? { color: rowColor } : {}) })
    const parts: Seg[][] = [[plain('BUS '), nameSeg(name), ...(b.label && b.label !== name && b.label !== b.name ? [plain(` (${b.label})`)] : [])]]
    if (clash) parts.push([plain('name shared with another profile: send --to '), nameSeg(b.name), plain(' is ambiguous')])
    if (b.unread) parts.push(b.from ? [plain(`${unreadTag} from `), nameSeg(b.from)] : [plain(unreadTag)])
    if (!clash) {
      parts.push([plain(counts)])
      // queued is the band's `⏳`, late is `⏰` with the number of late notes (warning colour)
      if (queued > 0) parts.push([plain(`⏳${queued}`), ...(late ? [plain(' '), { text: `⏰${lateN}`, color: 'warning' } as Seg] : [])])
    }
    const others = (b.others ?? []).map((o): Seg[] => [nameSeg(o.name), ...busLiveSegs(o, nowMs, plain)])
    if (others.length) parts.push(others.flatMap((o, i) => (i === 0 ? o : [plain(', '), ...o])))
    return [parts.flatMap((p, i) => (i === 0 ? p : [plain(' · '), ...p]))]
  }
  if (clash) {
    const tail = unreadTag ? ` ${unreadTag}` : ''
    return [busSegs('warning', 'BUS ', [b.name], ` ⚠ name shared${tail}`), busSegs('warning', 'BUS ', [b.name], ' ⚠')]
  }
  const queuedTag = queued > 0 ? `⏳${queued}` : ''
  if (b.unread) {
    const tail = ` ${counts}${queuedTag ? ` ${queuedTag}` : ''}`
    return [b.from ? busSegs('warning', `BUS ${unreadTag} `, [b.from], tail) : busSegs('warning', `BUS ${unreadTag}${tail}`, []), [{ text: `BUS ${unreadTag}`, color: 'warning' }]]
  }
  const wide: Seg[] = [{ text: `BUS ${counts}` }, ...(queuedTag ? [{ text: ` ${queuedTag}`, color: late ? 'warning' : undefined } as Seg] : [])]
  return queuedTag ? [wide, [{ text: `BUS ${queuedTag}`, color: late ? 'warning' : undefined }]] : [wide]
}

/**
 * The RCA cell (Slack failure alerts of the last 7 days, done of reported): `RCA 3/5`, with `(2 unhandled)` after it
 * when red, shrinking to `RCA 3/5`, then `3/5`. Red (error colour, bold) while `unhandled > 0`, i.e. an alert is
 * unhandled past the grace period (`rcaGraceMinutes`, applied by the helper); otherwise plain. No
 * alerts or no state file (the helper gives no `rca`): no cell.
 */
export function rcaVariants(r: Rca): Variants {
  const red = r.unhandled > 0
  const look = (text: string): Seg[] => [red ? { text, color: 'error', bold: true } : { text }]
  const n = `${r.done}/${r.total}`
  const v: Variants = []
  if (red) v.push(look(`RCA ${n} (${r.unhandled} unhandled)`))
  v.push(look(`RCA ${n}`), look(n))
  return v
}

/**
 * The hub cell: the hub's open tasks across its members, the pins, and the top pin. `hub 12 open · 3 pins · top alpha:T20261203-000001`,
 * shrinking to `hub 12 open · 3 pins`, `hub 12 · 3 pins`, `hub 12`. Plain (a pin is a ranking, not an alarm). No hub configured, or
 * nothing cached yet (the helper gives no `hub`): no cell. `full` (details) names the hub and adds the top pin's title.
 */
export function hubVariants(h: Hub, full = false): Variants {
  const pins = `${h.pins} ${h.pins === 1 ? 'pin' : 'pins'}`
  const top = h.top ? `${h.top.repo}:${h.top.id}` : ''
  if (full) {
    const parts = [`hub ${h.hub}`, `${h.open} open tasks`, pins]
    if (h.top) parts.push(`top ${top}${h.top.title ? ` ${h.top.title}` : ''}`)
    return [[{ text: parts.join(' · ') }]]
  }
  const v: Variants = []
  if (h.top) v.push([{ text: `hub ${h.open} open · ${pins} · top ${top}` }])
  v.push([{ text: `hub ${h.open} open · ${pins}` }], [{ text: `hub ${h.open} · ${pins}` }], [{ text: `hub ${h.open}` }])
  return v
}

/** Band order per mode; `fields` in the config only switches members of the mode on or off. */
const ORDER = {
  off: ['repo', 'branch', 'task', 'jobs', 'queue', 'mode', 'local', 'hub', 'nightly', 'rca', 'issues', 'kpi', 'bus', 'lastat', 'ver'],
  on: ['ap', 'queue', 'mode', 'local', 'hub', 'nightly', 'rca', 'issues', 'kpi', 'bus', 'ctx', 'jobs', 'lastat', 'ver'], // AP, its 24h cell, then queue: AP and queue share a row
} as const

/** Shrink and drop steps, applied one at a time until the row fits (see README). The sparklines go first. */
const STEPS = {
  off: ['spark:issues', 'spark:queue', 'drop:stale', 'drop:lastat', 'drop:local', 'step:queue', 'step:queue', 'step:queue', 'step:ver0', 'drop:ver0', 'step:nightly', 'step:nightly', 'step:rca', 'step:rca', 'step:issues', 'step:issues', 'step:issues', 'drop:issues', 'step:kpi', 'step:kpi', 'step:kpi', 'drop:kpi', 'step:bus', 'step:hub', 'step:hub', 'step:hub', 'drop:hub', 'drop:queue', 'drop:nightly', 'drop:bus', 'step:ver', 'step:ver', 'step:jobs', 'step:task', 'step:task', 'step:repo', 'step:repo', 'drop:task', 'step:repo', 'step:repo', 'step:repo', 'drop:rca', 'drop:ver'],
  on: ['spark:apstats', 'spark:ap', 'spark:issues', 'spark:queue', 'drop:stale', 'drop:lastat', 'drop:local', 'step:queue', 'step:queue', 'step:queue', 'step:ver0', 'drop:ver0', 'step:nightly', 'step:nightly', 'step:rca', 'step:rca', 'step:issues', 'step:issues', 'step:issues', 'drop:issues', 'step:kpi', 'step:kpi', 'step:kpi', 'drop:kpi', 'step:bus', 'step:hub', 'step:hub', 'step:hub', 'drop:hub', 'drop:queue', 'drop:nightly', 'drop:bus', 'step:ver', 'step:ver', 'step:ctx', 'step:jobs', 'step:apstats', 'step:apstats', 'step:ap', 'step:ap', 'drop:dop', 'drop:ctx', 'drop:apstats', 'drop:rca', 'drop:ver', 'drop:stall'],
}

/** With a mode cell on the row, what it outlives after every other step: the mode stays longest. */
const MODE_OUTLIVES = { off: ['drop:jobs', 'drop:repo', 'drop:branch'], on: ['drop:jobs', 'drop:ap'] }

function render(items: Item[]): Seg[] {
  const out: Seg[] = []
  items.forEach((it, i) => {
    if (i > 0) out.push({ text: SEP, dim: true })
    out.push(...it.variants[it.at]!, ...(it.spark ?? []))
  })
  return out
}

/**
 * The band. With `ci` configured (and an answer) the CI cell is on the TOP row, with the nightly cell after it; then the main row; then the
 * `DAY` and `WEEK` usage row (`rate`, both windows on it). Two modes: autopilot ON (AP, 24h, queue, mode, ctx, jobs, last input) and OFF (repo,
 * branch, task, jobs, queue, mode, last input). The weekly trends sit in the cells they describe. The tier only picks how abbreviated each field starts; when the
 * row is still too wide the steps in STEPS shrink or drop fields.
 * Returns [] when there is nothing to show (the caller then yields to the engine).
 */
export function bandRows(snap: Snapshot, cfg: HudConfig, columns: number, nowMs: number = Date.now()): Seg[][] {
  const tier = tierOf(columns)
  const width = Math.max(20, columns - 2) // the band has one column of padding each side
  const mode = isApOn(snap) ? 'on' : 'off'
  const start = tier === 'wide' ? 0 : tier === 'compact' ? 1 : 2
  let items: Item[] = []
  for (const f of ORDER[mode]) {
    // The version segment is switched by its own `version` key, not by `fields`; the mode cell is shown whenever there is usage data.
    if (f !== 'ver' && f !== 'mode' && !cfg.fields.includes(f)) continue
    const it = itemFor(f, snap, cfg, nowMs)
    // The tier sets how detailed the AP and ctx cells start; the rest start full and shrink only to fit.
    if (it) items.push({ ...it, at: f === 'ap' || f === 'ctx' ? Math.min(start, it.variants.length - 1) : 0 })
    // The 24h progress cell rides with the AP cell (same switch); it shrinks after the ctx bar, CI and jobs cells, so the 24h merged count and the average survive common widths.
    if (f === 'ap' && it) {
      const dop = dopBandSegs(snap.helper)
      if (dop) items.push({ field: 'dop', variants: [dop], at: 0 })
      const sv = apStatsVariants(snap.helper!.autopilot!)
      if (sv) items.push({ field: 'apstats', variants: sv, at: Math.min(tier === 'wide' ? 0 : 1, sv.length - 1) })
      // A loop days late is dead, not "due": the band says so (red) right after the AP cells. Not shown while paused or busy.
      const late = stalledFor(snap.helper!.autopilot!, nowMs)
      if (late > 0) items.push({ field: 'stall', variants: [[{ text: `stalled ${formatSpan(late, false)}`, color: 'error', bold: true }]], at: 0 })
    }
  }
  // The repo cell already carries the branch (or `detached <sha>`): do not say it twice.
  if (items.some(it => it.field === 'repo')) items = items.filter(it => it.field !== 'branch')
  if (snap.stale) items.push({ field: 'stale', variants: [[{ text: 'stale', dim: true }]], at: 0 })
  // Each weekly trend follows the numbers it describes: queue, issues, and the autopilot's in its 24h cell (the AP cell without one).
  const blend = (key: TrendRow['key'], ...fields: string[]) => {
    const tail = trendSpark(snap, cfg, key)
    const it = fields.map(f => items.find(i => i.field === f)).find(i => i !== undefined)
    if (tail && it) it.spark = [{ text: ` ${tail}` }]
  }
  blend('queue', 'queue')
  blend('support', 'issues')
  blend('ap', 'apstats', 'ap')
  const rows: Seg[][] = []
  // CI is its own top row, with the nightly cell after it; `fields` switches it like any other cell.
  const top = cfg.fields.includes('ci') ? ciRow(snap, cfg, width, nowMs) : null
  if (top && top.row.length > 0) {
    rows.push(top.row)
    if (top.nightly) items = items.filter(it => it.field !== 'nightly') // already drawn on the CI row
  }
  const steps = items.some(it => it.field === 'mode') ? [...STEPS[mode], ...MODE_OUTLIVES[mode]] : STEPS[mode]
  const row = items.length === 0 ? [] : fitRow(items, steps, width)
  if (row.length > 0) rows.push(row)
  // The subscription usage, one row for both windows under the main row; `fields` switches it (`rate`).
  if (cfg.fields.includes('rate')) {
    const usage = usageRow(snap, width, nowMs)
    if (usage.length > 0) rows.push(fitRow([{ field: 'rate', variants: [usage], at: 0 }], [], width))
  }
  return rows
}

/**
 * Applies the shrink and drop steps one at a time until the row fits `width`, then, as a last
 * resort on absurdly narrow terminals, cuts the text (never wraps). [] when nothing is left.
 */
function fitRow(all: Item[], steps: readonly string[], width: number, ellipsis = false): Seg[] {
  let items = all
  const total = () => widthOf(render(items))
  for (const step of steps) {
    if (total() <= width) break
    const [op, field] = step.split(':')
    if (op === 'drop') items = items.filter(it => it.field !== field)
    else if (op === 'spark') items = items.map(it => (it.field === field ? { ...it, spark: undefined } : it))
    else items = items.map(it => (it.field === field && it.at < it.variants.length - 1 ? { ...it, at: it.at + 1 } : it))
  }
  if (items.length === 0) return []
  const row = render(items)
  if (widthOf(row) > width) {
    // `ellipsis` (details): the cut ends in `…` so a clipped line says so; it takes one extra column.
    let over = widthOf(row) - width + (ellipsis ? 1 : 0)
    for (let i = row.length - 1; i >= 0 && over > 0; i--) {
      const cur = row[i]!
      const cut = Math.min(over, textWidth(cur.text))
      row[i] = { ...cur, text: cutTail(cur.text, cut) }
      over -= cut
    }
    if (ellipsis) {
      let j = row.length - 1
      while (j > 0 && row[j]!.text === '') j--
      row[j] = { ...row[j]!, text: row[j]!.text + '…' }
    }
  }
  return row
}

/** "just now", "5m ago", "3h ago", "2d ago" for an epoch-seconds time (never negative). */
export function formatAge(epochSec: number, nowMs: number = Date.now()): string {
  const s = Math.max(0, Math.floor(nowMs / 1000 - epochSec))
  if (s < 60) return 'just now'
  if (s < 3600) return `${Math.floor(s / 60)}m ago`
  if (s < 86400) return `${Math.floor(s / 3600)}h ago`
  return `${Math.floor(s / 86400)}d ago`
}

const ageSegs = (at: number, nowMs: number): Seg[] => (at > 0 ? [{ text: ` (${formatAge(at, nowMs)})`, dim: true }] : [])

/** "in <1m", "in 12m", "in 1h 5m", "in 2d" until an epoch-seconds time; "now" when it is due or past. */
export function formatIn(epochSec: number, nowMs: number = Date.now()): string {
  const s = Math.floor(epochSec - nowMs / 1000)
  if (s <= 0) return 'now'
  if (s < 60) return 'in <1m'
  const m = Math.floor(s / 60)
  if (m < 60) return `in ${m}m`
  const h = Math.floor(m / 60)
  if (h < 24) return m % 60 ? `in ${h}h ${m % 60}m` : `in ${h}h`
  return `in ${Math.floor(h / 24)}d`
}

/**
 * How late a wake may be before the loop counts as stalled: 10 minutes. A wake time is when the loop is DUE; the
 * autopilot's own tick, a slow cycle or a laptop wake-up can run a few minutes behind, so "due" holds up to the grace
 * and "overdue" (details) / "stalled" (band) only beyond it. A loop that is days late is dead, not due.
 */
export const STALL_GRACE_SEC = 600

/** A span of seconds as `2d 16h`, `3h 5m`, `45m` (`long`), or only the largest unit `2d`, `3h`, `45m` (the one-row band). */
export function formatSpan(sec: number, long: boolean): string {
  const s = Math.max(0, Math.floor(sec))
  const d = Math.floor(s / 86400)
  const h = Math.floor((s % 86400) / 3600)
  const m = Math.floor((s % 3600) / 60)
  if (d > 0) return long && h > 0 ? `${d}d ${h}h` : `${d}d`
  if (h > 0) return long && m > 0 ? `${h}h ${m}m` : `${h}h`
  return `${m}m`
}

/**
 * Seconds the autopilot's next loop is overdue beyond the grace, or 0 when it is not stalled: not paused, no cycle
 * running (a busy loop is working, its stored wake time is stale by design) and a known wake time well in the past.
 */
export function stalledFor(ap: Autopilot, nowMs: number): number {
  if (ap.prefix === '[p]' || ap.busy || ap.next_wake_at <= 0) return 0
  const late = Math.floor(nowMs / 1000 - ap.next_wake_at)
  return late > STALL_GRACE_SEC ? late : 0
}

/** The most RCA alert rows `/hud details` lists; the rest is summarised as `+N more`. */
const RCA_ROWS = 10

/** Width of the section label column in `/hud details`: the longest label (`AUTOPILOT`) plus one space. */
export const DETAIL_LABEL_WIDTH = 10

/** Splits segments into words and spaces (each keeping its style) and fills lines of at most `avail` columns, breaking at spaces; a single word longer than a line is broken hard. Nothing is ever cut off. */
function wrapSegs(segs: Seg[], avail: number): Seg[][] {
  // Words are found across segment boundaries (a word made of several styled pieces, like the nightly strip, stays whole).
  type Piece = { seg: Seg; text: string }
  const words: Array<{ space: boolean; pieces: Piece[]; len: number }> = []
  let prevSpace: boolean | null = null
  for (const sg of segs) {
    for (const [ch, cw] of cellWidths(sg.text)) {
      const space = /\s/.test(ch)
      if (prevSpace !== space) words.push({ space, pieces: [], len: 0 })
      prevSpace = space
      const w = words[words.length - 1]!
      const last = w.pieces[w.pieces.length - 1]
      if (last && last.seg === sg) last.text += ch
      else w.pieces.push({ seg: sg, text: ch })
      w.len += cw
    }
  }
  const lines: Seg[][] = [[]]
  let used = 0
  const push = (pieces: Piece[]) => pieces.forEach(pc => lines[lines.length - 1]!.push({ ...pc.seg, text: pc.text }))
  for (const w of words) {
    if (w.space && used === 0) continue // no leading blanks on a line
    if (!w.space && used + w.len > avail && used > 0) {
      lines.push([])
      used = 0
    }
    if (!w.space && w.len > avail) {
      // a single word longer than a line: break it hard
      let left = avail - used
      let line: Piece[] = []
      let n = 0
      for (const pc of w.pieces) {
        for (const [ch, cw] of units(pc.text)) {
          if (n + cw > left) {
            push(line)
            lines.push([])
            line = []
            n = 0
            left = avail
            used = 0
          }
          const lp = line[line.length - 1]
          if (lp && lp.seg === pc.seg) lp.text += ch
          else line.push({ seg: pc.seg, text: ch })
          n += cw
        }
      }
      push(line)
      used = n
      continue
    }
    push(w.pieces)
    used += w.len
  }
  return lines.filter((l, i) => l.length > 0 || i === 0).map(l => {
    const out = l.slice() // drop trailing blanks
    while (out.length > 0 && out[out.length - 1]!.text.trim() === '') out.pop()
    return out
  })
}

/**
 * One section of the details view: the bold label, then the cells joined by ` │ ` (or `sep`: QUEUE and the AUTOPILOT progress line use ` | `). A row that would be wider than the
 * terminal wraps onto further lines indented under the cells (cells stay whole when they fit; a cell wider than a line
 * wraps at its own spaces). Nothing is truncated. [] when the section has no cell.
 */
function sectionRows(label: string, cells: Array<Seg[] | null>, width: number, sep: string = SEP): Seg[][] {
  const live = cells.filter((c): c is Seg[] => c !== null && c.length > 0)
  if (live.length === 0) return []
  const avail = Math.max(10, width - DETAIL_LABEL_WIDTH)
  const lines: Seg[][] = []
  let cur: Seg[] = []
  const flush = () => {
    if (cur.length > 0) lines.push(cur)
    cur = []
  }
  for (const cell of live) {
    if (cur.length > 0 && widthOf(cur) + sep.length + widthOf(cell) <= avail) {
      cur.push({ text: sep, dim: true }, ...cell)
    } else if (cur.length === 0 && widthOf(cell) <= avail) {
      cur = [...cell]
    } else if (widthOf(cell) <= avail) {
      flush()
      cur = [...cell]
    } else {
      // a cell wider than a line: put it on fresh lines of its own, wrapped at its spaces; the last line may host the next cell
      flush()
      const wrapped = wrapSegs(cell, avail)
      wrapped.slice(0, -1).forEach(l => lines.push(l))
      cur = wrapped[wrapped.length - 1]!
    }
  }
  flush()
  return lines.map((l, i) => [{ text: i === 0 ? label.padEnd(DETAIL_LABEL_WIDTH) : ' '.repeat(DETAIL_LABEL_WIDTH), bold: i === 0, dim: i > 0 }, ...l])
}

/** A ledger row started by an autopilot cycle (ledger `--flags autopilot`); everything else is WORK. */
function isApJob(j: { flags?: string }): boolean {
  return (j.flags ?? '').split(',').includes('autopilot')
}

/**
 * `/hud details`: the band expanded into labeled SECTIONS, one row each (a long row wraps onto an indented line, nothing is
 * truncated or abbreviated; the one-row band keeps the short forms). A section with nothing to say is left out. Three groups (owner's
 * order, T20261214-821921, middle and lower swapped T20261217-366162), told apart by the colour of their text (`detailBlocks` tags each row with its group; the renderer
 * draws it in the retro amber or green, `DETAIL_COLOR` in `hud/fill.ts`, T20261216-906176):
 *   CI       repository, state, workflow and age (a failing CI cell is bold and underlined), nightly: 7-day strip and the last 30 days' counts
 *   RCA      one row per Slack failure alert of the last 7 days: run id, workflow, state, age (red when unhandled past the grace)
 *   SUPPORT  the customer-issue stats (opt-in), then the support trend
 *   CLONE    repo, branch, dirty mark, claimed task (and `stale`)
 *   HUB      the hub overview: name, open tasks across the members, pins, the top pin with its title (only with a hub configured)
 *   QUEUE    the queue breakdown (dev/TODO/queue.md) as `📋 44 @main = 🟢30 🔗6 📚3`, then the queue trend (`| 172 ▇▇▆▆▅▅* -9`)
 *   AUTOPILOT two lines: status (on/paused/off, max_dop and how it is used, running cycles or stalled), then progress (`✓ 8/24h ▲ 🔁26 AVG = 5.2/day`, working and claimed, `| AP 32 ▂▃▅▆▇▅* /wk`)
 *   SESSION  context left, the bus (name, counts, unread), last prompt (stamp and age); then the DAY and WEEK usage lines (one row per window in details)
 *   WORK     the ledger rows WITHOUT the autopilot flag, as `WORKING 🔨 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✓ 23/24h ▲ AVG(28d) = 10.3/day` (READY while idle; the finished group has two narrower forms)
 *   RELEASE  the plugin's GitHub URL, the ccxp version label, the number of unreleased commits
 *   LEDGER   the absolute path of this session's ledger.md
 * A weekly trend (sparkline and delta) is the last cell of its section; a section with a trend and no other data shows the trend alone.
 * Details is a SUPERSET of the band: every cell the band can show has its full-form counterpart here (pinned by the
 * superset test in pure.test.ts). It ignores `fields`: the rows are the view. [] when there is no data at all.
 */
export function detailRows(snap: Snapshot, cfg: HudConfig, columns: number, nowMs: number = Date.now()): Seg[][] {
  return detailBlocks(snap, cfg, columns, nowMs).map(b => b.row)
}

/** A details row and its group. */
export type DetailBlock = { row: Seg[]; group: DetailGroup }

/** `detailRows` with each row's group (CI, RCA and SUPPORT rows are `top`), so the renderer can draw the group's colour. */
export function detailBlocks(snap: Snapshot, cfg: HudConfig, columns: number, nowMs: number = Date.now()): DetailBlock[] {
  const h = snap.helper
  const width = Math.max(20, columns - 2)
  const one = (field: string, ...v: Seg[][]): Item => ({ field, variants: v, at: 0 })
  const pick = (f: Field) => itemFor(f, snap, cfg, nowMs)
  const full = (it: Item | null): Seg[] | null => (it ? it.variants[0]! : null)
  const rows: Seg[][] = []
  const section = (label: string, cells: Array<Item | Seg[] | null>) => {
    rows.push(...sectionRows(label, cells.map(c => (c === null || Array.isArray(c) ? c : full(c))), width))
  }

  // A group of sections: its rows are tagged with the group (the rows outside session and repo are `top`).
  const spans: Array<{ from: number; to: number; group: DetailGroup }> = []
  const group = (word: 'session' | 'repo', draw: () => void) => {
    const mark = rows.length
    draw()
    if (rows.length === mark) return
    spans.push({ from: mark, to: rows.length, group: word })
  }
  // A section's weekly trend, the last cell of its line
  const trend = (key: TrendRow['key']): Seg[] | null => {
    const r = h?.trend?.rows.find(x => x.key === key)
    return r ? [{ text: trendTail(r) }] : null
  }

  // CI: the workflow cell first (bold and underlined when failing; only when `ci` is set and answered), the nightly right after it
  const ci = h?.ci
  section('CI', [cfg.ci && ci ? ciDetailSegs(ci, cfg.ci.workflow, nowMs) : null, h?.nightly ? full(one('nightly', ...nightlyVariants(h.nightly, true))) : null, h?.rca ? full(one('rca', ...rcaVariants(h.rca))) : null])

  // RCA: one row per Slack failure alert of the last 7 days (newest first): run id, workflow, state, age. Red when the alert is
  // reported or unhandled past the grace (the same rule as the band cell). At most RCA_ROWS rows, then `+N more`.
  const alerts = h?.rca?.items ?? []
  alerts.slice(0, RCA_ROWS).forEach((a, i) => {
    const late = (a.state === 'reported' || a.state === 'unhandled') && a.age > cfg.rcaGraceMinutes
    const cell: Seg[] = [
      { text: `${a.run || 'run ?'} ${a.workflow || 'workflow ?'} ` },
      { text: a.state, ...(late ? { color: 'error', bold: true } : a.state === 'done' ? { dim: true } : {}) },
      { text: ` (${formatAge(nowMs / 1000 - a.age * 60, nowMs)})`, dim: true },
    ]
    rows.push(...sectionRows(i === 0 ? 'RCA' : '', [cell], width))
  })
  if (alerts.length > RCA_ROWS) rows.push(...sectionRows('', [[{ text: `+${alerts.length - RCA_ROWS} more`, dim: true }]], width))

  // SUPPORT: the customer-issue stats (opt-in): open, not delivered, max open over 180 / 30 / 7 days
  section('SUPPORT', [h?.issues ? full(one('issues', ...issuesVariants(h.issues, true))) : null, h?.kpi ? full(one('kpi', ...kpiVariants(h.kpi))) : null, trend('support')])

  // WORK: autopilot, the stalled signal, its 24h cell, then the jobs from the ledger (no ledger: no jobs cells)
  const ap = h?.autopilot
  let apItem: Item | null = null
  if (ap) {
    const f = apVariants(ap)
    const withStatus: Seg[] = ap.prefix === '[p]' || !ap.status ? f[0]! : [f[0]![0]!, { text: `${truncate(ap.status, 14)} ` }, ...f[0]!.slice(1)]
    apItem = one('ap', withStatus)
  } else if (h) {
    apItem = one('ap', [{ text: 'AP ', bold: true }, { text: 'off', dim: true }])
  }
  // Cycles running, or `stalled <span>` when the wake time passed by more than the grace; nothing otherwise (paused and not-yet-due show nothing).
  let wakeItem: Item | null = null
  if (ap?.prefix === '[p]') {
    wakeItem = null
  } else if (ap?.busy) {
    // A cycle is running: say so rather than a due time that is stale until the cycle ends. With parallel cycles (busy_slots > 1) the count: `2 cycles running`.
    // The ledger job numbers (r596) are deliberately not shown (owner decision 2026-11-24).
    const n = ap.busy_slots || 0
    wakeItem = one('wake', [{ text: n > 1 ? `${n} cycles running` : 'running' }])
  } else if (ap && ap.next_wake_at > 0) {
    // Only the health signal stays: a loop overdue beyond the grace reads `stalled 3h 5m` (red). No next-loop clock or countdown (owner decision d191).
    const late = stalledFor(ap, nowMs)
    if (late > 0) wakeItem = one('wake', [{ text: `stalled ${formatSpan(late, true)}`, color: 'error', bold: true }])
  }
  const apStats = ap ? apStatsVariants(ap) : null
  const led = h?.ledger
  // The WORK row's groups: jobs, profile total, threads, finished. Variants differ only in the finished group, widest first.
  let workVariants: Array<Array<Seg[] | null>> = []
  if (led) {
    // WORK counts only the rows without the `autopilot` flag: the autopilot's cycles are summarised in AUTOPILOT.
    const jobs = jobsGroupSegs(led.running.filter(j => !isApJob(j)).length, led.parked.length, led.queued ?? 0)
    // Profile total next to this session's own count, only while the running list is filtered to this session.
    const tot: Seg[] | null = h?.session && led.running_total !== undefined ? [{ text: `profile total: ${led.running_total} running`, dim: true }] : null
    const thr = threadSegs(led.threads)
    const fin = jobStatsVariants(led.stats) ?? [null]
    workVariants = fin.map(f => [jobs, tot, thr, f])
  }
  const dopSegs = dopDetailSegs(h)
  // `working N, claimed M`: working = the busy slots (the autopilot's own running cycles), claimed = queued tasks claimed by its dispatch
  // clones (the queue breakdown's `apclaimed`). Only while there is an autopilot record and something is claimed (the running cycles
  // are already on line 1); claimed above working (a claim nobody is working) is the stale-claim signal, in the warning colour.
  const working = ap ? ap.busy_slots || 0 : 0
  const claimedByAp = ap ? h?.queue?.apclaimed ?? 0 : 0
  const workClaimItem = claimedByAp > 0 ? one('apclaimed', [{ text: `working ${working}, claimed ${claimedByAp}`, color: claimedByAp > working ? 'warning' : undefined }]) : null
  // AUTOPILOT takes two lines: status (state, max_dop use, running / stalled), then progress (24h merged and average, working and claimed, trend).
  // Each line wraps on its own when the terminal is narrow; the second line has a blank label column. A line with no cell is left out.
  const statusCells = [apItem, dopSegs ? one('dop', dopSegs) : null, wakeItem]
  const progressCells = [apStats ? apStats[0]! : null, full(workClaimItem), trend('ap')]

  // RELEASE: the plugin's GitHub location as a bare URL (terminals make it cmd-clickable; no OSC 8) from the manifest via the helper
  // (the public URL otherwise), the version label, then how many commits came after the installed release (a count only). Shown with the version label, so only when that is.
  const verItem = pick('ver')
  const urlItem = verItem && h?.plugin ? one('url', [{ text: h.plugin.url ?? PLUGIN_URL_DEFAULT, dim: true }]) : null
  const unreleasedItem = urlItem && h?.plugin?.unreleased ? one('unreleased', ...unreleasedVariants(h.plugin.unreleased)) : null

  group('repo', () => {
    // CLONE: where you are
    section('CLONE', [pick('repo'), pick('task'), h?.chain ? chainCell(h.chain) : null, snap.stale ? one('stale', [{ text: 'stale', dim: true }]) : null])
    // HUB: the hub overview in full (name, open tasks across the members, pins, the top pin with its title)
    section('HUB', [h?.hub ? full(one('hub', ...hubVariants(h.hub, true))) : null])
    // QUEUE: the breakdown (labels in full)
    rows.push(...sectionRows('QUEUE', [h?.queue ? full(one('queue', ...queueVariants(h.queue, true))) : null, trend('queue')], width, WORK_SEP))
    const statusRows = sectionRows('AUTOPILOT', statusCells.map(c => (c ? full(c) : null)), width)
    const progressRows = sectionRows(statusRows.length > 0 ? '' : 'AUTOPILOT', progressCells, width, WORK_SEP)
    rows.push(...statusRows, ...progressRows)
  })
  group('session', () => {
    // SESSION: context is what is LEFT (the band's ctx); the usage lines follow on rows of their own (the share USED of each
    // subscription window, its reset time, and `runs out in` when red). The API-equivalent cost cell was retired (d166, d167).
    // CONTEXT row (T20261220-343956): `CONTEXT <bar> NN% │`, the number and the bar are context LEFT (the band's ctx); its `│` sits
    // under the `│` that follows the percent in the DAY and WEEK rows, so the two blocks read as one grid.
    const usageRows = usageLines(snap, width - DETAIL_LABEL_WIDTH, nowMs, true)
    const boxAt = usageRows.map(l => l.map(sg => sg.text).join('').lastIndexOf('│')).find(i => i >= 0) ?? -1
    const usage: Array<Item | null> = []
    if (snap.ctxLeft !== null) {
      const left = Math.round(snap.ctxLeft)
      const text = `CONTEXT ${meter(left)} ${`${left}%`.padStart(4)}`
      usage.push(one('ctx', [{ text: boxAt - 1 > text.length ? text.padEnd(boxAt - 1) : text, color: ctxTone(left, cfg) }]))
    }
    const at = h?.last_input_at
    const sessionStart = rows.length
    section('SESSION', [
      ...usage,
      h?.bus ? full(one('bus', ...busVariants(h.bus, true, nowMs))) : null,
      h?.session ? sessionDetailSegs(h.session) : null,
      at ? [{ text: `you ${formatStamp(at, nowMs)}`, dim: true }, ...ageSegs(at, nowMs)] : null,
    ])
    // Each usage line is a row of its own, in the form that fits beside the section label; the first carries the label when alone.
    for (const line of usageRows) rows.push(...sectionRows(rows.length > sessionStart ? '' : 'SESSION', [line], width))
    // The fullest form that takes the fewest lines: one line when the groups fit, the narrower finished group otherwise, wrapped when even that is too wide.
    let work: Seg[][] = []
    for (const cells of workVariants) {
      const lines = sectionRows('WORK', cells, width, WORK_SEP)
      if (work.length === 0 || lines.length < work.length) work = lines
    }
    rows.push(...work)
    // LOCAL: the Ollama server of this machine and the read-only jobs on it (they are not in WORKING: the job cap does not count them)
    rows.push(...sectionRows('LOCAL', h?.local ? localDetail(h.local) : [], width, WORK_SEP))
    section('RELEASE', [urlItem, verItem, unreleasedItem])
    // LEDGER: this session's ledger.md as a bare absolute path (no `~`, so the terminal makes it clickable); there can be several ledgers per profile.
    section('LEDGER', [led?.md ? [{ text: led.md, dim: true }] : null])
  })
  return rows.map((row, i): DetailBlock => {
    const sp = spans.find(x => i >= x.from && i < x.to)
    return { row, group: sp ? sp.group : 'top' }
  })
}

/**
 * The end of a details line, cut from the helper's short form (`Queue 172 ▇▇▆▆▅▅* -9`, `AP 32 ▂▃▅▆▇▅* merged/wk`):
 * the queue's is `172 ▇▇▆▆▅▅* -9` (the count, the sparkline, the delta; the QUEUE label already names it), the autopilot's
 * `AP 32 ▂▃▅▆▇▅* /wk` (the merged count per week: the `✓` cell before it says merged), the others' `▃▅▆▄▃▂* -1`.
 * A short form it cannot read is shown whole.
 */
function trendTail(r: TrendRow): string {
  const m = trendParts(r)
  if (!m) return r.short
  if (r.key === 'ap') return `${m[1]} ${m[2]} ${m[3]} ${m[4]!.replace(/^merged/, '')}`.trimEnd()
  if (r.key === 'queue') return `${m[2]} ${m[3]} ${m[4]}`
  return `${m[3]} ${m[4]}`
}

/**
 * One plain line for surfaces with no band (VS Code `$.ui.status`), 2,000 chars at most. Plain text cannot show gray, so a
 * last-round strip cell is drawn as `·` there: it would read as this round's usage.
 */
export function compactLine(snap: Snapshot, cfg: HudConfig): string {
  return bandRows(snap, cfg, 200).map(row => row.map(s => (s.gray ? '·'.repeat(s.text.length) : s.text)).join('')).join(SEP).slice(0, 2000)
}

/** Details cell: the claimed task's dependency chain, `chain T1 -> T2 -> T3 (depth 2)`; a cycle or the depth cap is named. */
function chainCell(c: NonNullable<HelperData['chain']>): Seg[] {
  const note = c.cycle ? ', cycle' : c.capped ? ', depth cap' : ''
  return [{ text: 'chain ', dim: true }, { text: c.ids.join(' -> ') }, { text: ` (depth ${c.depth}${note})`, dim: true }]
}
