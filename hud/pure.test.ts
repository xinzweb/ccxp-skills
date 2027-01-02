import { expect, test } from 'claude-code/testing'

import { formatKpiDuration, kpiVariants } from './model'
import { ALL_FIELDS, DEFAULTS, borderOf, ciFromAnswer, cleanAnswer, configPaths, heartbeatPath, mergeConfig, parseCi, parseConfigText, parseIssues, withConfig, withEnabled } from './config'
import { DETAIL_COLOR, MARK_COLOR, RETRO, bandTextColor, charWidth, displayWidth, fitSegs, retroProps, stripAnsi, truncateDisplay } from './fill'
import { findTopic, helpText, parseHelp } from './help'
import { configReport } from './show'
import { LEGEND, legendText } from './legend'
import { usageRow, usageStripCells, type Seg, EMPTY, QUEUE_GLYPHS, apStatsVariants, queueVariants, BUS_NAME_COLOR, rcaVariants, hubVariants, ciEta, formatResetClock, formatResetShort, formatRunout, usageTone, usageStrip, usageBar, RATE_AMBER_PROJECTED_PCT, rateRunoutHours, rateRunoutSec, rateWindows, resetEpochSec, stampUsage, STALL_GRACE_SEC, bandRows as bandRowsAt, baseName, compactLine, countJobs, ctxTone, busVariants, detailBlocks as detailBlocksAt, detailRows as detailRowsAt, issuesVariants, formatAge, formatIn, formatSpan, formatStamp, isApOn, isNewer, isWithin, jobState, cutTail, DETAIL_LABEL_WIDTH, meter, parseHelper, stalledFor, tierOf, truncateWords, versionState } from './model'

// The clock is pinned to a local noon, so no result depends on the time of day: a few minutes before `NOW` is still today.
const NOW = new Date(2026, 9, 27, 12, 0).getTime() / 1000
const RUN_AT = new Date(2026, 9, 26, 3, 0).getTime() / 1000
const bandRows = (s: any, cfg: any, cols: number, nowMs = NOW * 1000) => bandRowsAt(s, cfg, cols, nowMs)
const detailRows = (s: any, cfg: any, cols: number, nowMs = NOW * 1000) => detailRowsAt(s, cfg, cols, nowMs)
const AP = { status: 'on', prefix: '[r]', elapsed_hr: 2, requested_hr: 6, stuck: 0, cycle: 3, last_outcome: '', last_task: '', stuck_reason: '', stop_reason: '', merged: 2, next_wake_at: 0, busy: false, current_task: '' }
const BASE = {
  repo: 'synxdb-build-pipeline',
  task_id: 'T20261021-354035',
  task_title: 'Decouple the nightly orchestrator',
  branch: 't20261021-354035-decouple',
  worktree: '',
  cwd: '/work/synxdb-build-pipeline',
  repo_slug: null as string | null,
  repo_root: '/work/synxdb-build-pipeline' as string | null,
  head: '',
  dirty: 0 as number | null,
  gh_account: null as string | null,
  active_repo: null as string | null,
  autopilot: null as any,
  ledger: { running: [{ job: 230, title: 'fix hud' }], lifetime_jobs: 230, parked: [{ id: 'k1' }, { id: 'k2' }, { id: 'k3' }], next_job: 231, updated_at: '' },
  ci: { state: 'failing', at: RUN_AT },
  last_input_at: NOW,
}
const HELPER = JSON.stringify(BASE)
const HELPER_AP = JSON.stringify({ ...BASE, autopilot: AP })

const snap = (over = {}, helper = HELPER) => ({ ...EMPTY, helper: parseHelper(helper), ctxLeft: 64, ...over })
const snapAp = (over = {}) => snap(over, HELPER_AP)
const withHelper = (h: object, base = HELPER) => ({ ...EMPTY, ctxLeft: 64, helper: { ...parseHelper(base)!, ...h } })
const text = (rows: { text: string }[][]) => rows.map(r => r.map(s => s.text).join('')).join('\n')
const CI = { ...DEFAULTS, ci: { workflow: 'nightly.yml' } }
/** No `ci` configured: the band is the one main row. */
const NOCI = { ...DEFAULTS }

test('config: missing, empty, malformed or non-object input means the defaults (on)', async () => {
  for (const input of [undefined, null, '', '   ', '{not json', '[]', '"str"', '42', 'null']) {
    expect(mergeConfig(parseConfigText(input), {})).toEqual(DEFAULTS)
  }
  expect(DEFAULTS.enabled).toBe(true)
})

test('config: only enabled === false turns it off; wrong types are ignored', async () => {
  expect(mergeConfig(parseConfigText('{"enabled": false}'), {}).enabled).toBe(false)
  expect(mergeConfig(parseConfigText('{"enabled": "false"}'), {}).enabled).toBe(true)
  expect(mergeConfig(parseConfigText('{"enabled": 0}'), {}).enabled).toBe(true)
  expect(mergeConfig(parseConfigText('{"band": 1, "userMessage": null}'), {})).toEqual(DEFAULTS)
})

test('config: project overrides user overrides defaults, key by key', async () => {
  const cfg = mergeConfig(parseConfigText('{"enabled": false, "band": false}'), parseConfigText('{"enabled": true}'))
  expect(cfg.enabled).toBe(true)
  expect(cfg.band).toBe(false)
  expect(cfg.userMessage).toBe(true)
})

test('config: fields take a list or a comma string, drop unknown names', async () => {
  expect(parseConfigText('{"fields": "ctx, task,bogus,ctx"}').fields).toEqual(['ctx', 'task'])
  expect(parseConfigText('{"fields": ["ap", 3, "last"]}').fields).toEqual(['ap'])
})

test('config: numbers are clamped (poll minimum 5, crit never above warn)', async () => {
  expect(mergeConfig(parseConfigText('{"pollSeconds": 1}'), {}).pollSeconds).toBe(5)
  const c = mergeConfig(parseConfigText('{"ctxWarn": 30, "ctxCrit": 80}'), {})
  expect(c.ctxCrit).toBe(30)
})

test('config: an unknown border draws none; known ones pass through', async () => {
  expect(borderOf({ ...DEFAULTS, userBorder: 'zigzag' })).toBeUndefined()
  expect(borderOf(DEFAULTS)).toBe('quote')
})

test('config: paths honour CLAUDE_CONFIG_DIR, else HOME/.claude; withEnabled keeps other keys', async () => {
  expect(configPaths({ configDir: '/c', home: '/h' }, '/p')).toEqual({ user: '/c/ccxp-hud.json', project: '/p/.claude/ccxp-hud.json' })
  expect(configPaths({ home: '/h' }).user).toBe('/h/.claude/ccxp-hud.json')
  expect(configPaths({}).user).toBeUndefined()
  expect(JSON.parse(withEnabled('{"band": false}', false))).toEqual({ band: false, enabled: false })
  expect(JSON.parse(withEnabled('garbage', true))).toEqual({ enabled: true })
})

test('heartbeat path refuses a session id that could escape the directory', async () => {
  expect(heartbeatPath({ home: '/h' }, 's1')).toBe('/h/.claude/state/hud-active/s1')
  for (const bad of ['', '..', '.', '../x', 'a/b', 'a\\b']) expect(heartbeatPath({ home: '/h' }, bad)).toBeUndefined()
})

test('config: ci defaults to unset (no CI segment); jobs is the READY/WORKING cell again, `last` stays retired', async () => {
  expect(DEFAULTS.ci).toBeUndefined()
  expect(DEFAULTS.fields).toContain('jobs')
  expect(parseConfigText('{"fields": "ap,ctx,branch,task,jobs,last,lastat"}').fields).toEqual(['ap', 'ctx', 'branch', 'task', 'jobs', 'lastat'])
  // `cost` was retired by the owner on 2026-11-24: an old fields list that names it keeps working, the cell just is not there
  expect(parseConfigText('{"fields": "ctx,rate,cost,lastat"}').fields).toEqual(['ctx', 'rate', 'lastat'])
})

test('config: ctx thresholds default to 75 / 50 (context LEFT); custom values are kept and clamped', async () => {
  expect([DEFAULTS.ctxWarn, DEFAULTS.ctxCrit]).toEqual([75, 50])
  const c = mergeConfig(parseConfigText('{"ctxWarn": 40, "ctxCrit": 15}'), {})
  expect([c.ctxWarn, c.ctxCrit]).toEqual([40, 15])
})

test('config: ci block is validated; unconfigured and bad values mean no CI', async () => {
  expect(parseCi({ workflow: 'nightly-orchestrator.yml' })).toEqual({ workflow: 'nightly-orchestrator.yml' })
  expect(parseCi('nightly.yml')).toEqual({ workflow: 'nightly.yml' })
  expect(parseCi({ workflow: 'w.yml', branch: 'release/4.8', repo: 'acme/widgets' })).toEqual({ workflow: 'w.yml', branch: 'release/4.8', repo: 'acme/widgets' })
  expect(parseCi({ workflow: 'w.yml', branch: 'bad branch;x', repo: 'nope' })).toEqual({ workflow: 'w.yml' })
  for (const bad of [undefined, null, 5, [], {}, { workflow: '' }, { workflow: 'a b.yml' }, { workflow: 'x;y' }, { workflow: '$(id)' }, { workflow: 7 }, { workflow: '-f' }]) expect(parseCi(bad)).toBeUndefined()
  expect(mergeConfig(parseConfigText('{"ci": {"workflow": "a b"}}'), {}).ci).toBeUndefined()
})

test('config: project ci overrides user ci; a project ci of null switches it off', async () => {
  const user = parseConfigText('{"ci": {"workflow": "user.yml"}}')
  expect(mergeConfig(user, {}).ci).toEqual({ workflow: 'user.yml' })
  expect(mergeConfig(user, parseConfigText('{"ci": {"workflow": "proj.yml"}}')).ci).toEqual({ workflow: 'proj.yml' })
  expect(mergeConfig(user, parseConfigText('{"ci": null}')).ci).toBeUndefined()
  expect(mergeConfig(user, parseConfigText('{"band": true}')).ci).toEqual({ workflow: 'user.yml' })
})

test('config: a workflow URL gives repo + workflow (+ branch only when the URL carries one)', async () => {
  const base = 'https://github.com/acme/widgets'
  const ok = (a: string, ci: unknown) => expect(ciFromAnswer(a)).toEqual({ ok: true, ci })
  ok(`${base}/actions/workflows/nightly.yml`, { workflow: 'nightly.yml', repo: 'acme/widgets' })
  ok(`  ${base}/actions/workflows/nightly.yml  `, { workflow: 'nightly.yml', repo: 'acme/widgets' })
  ok(`${base}/actions/workflows/nightly.yml?query=branch%3Arelease%2F4.8`, { workflow: 'nightly.yml', repo: 'acme/widgets', branch: 'release/4.8' })
  ok(`${base}/actions/workflows/nightly.yml?query=is%3Asuccess+branch%3Amain`, { workflow: 'nightly.yml', repo: 'acme/widgets', branch: 'main' })
  ok(`${base}/actions/workflows/nightly.yml?query=event%3Apush`, { workflow: 'nightly.yml', repo: 'acme/widgets' })
  ok(`${base}/blob/release/4.8/.github/workflows/w.yml`, { workflow: 'w.yml', repo: 'acme/widgets', branch: 'release/4.8' })
  ok(`${base}/blob/main/.github/workflows/w.yml#L3`, { workflow: 'w.yml', repo: 'acme/widgets', branch: 'main' })
  ok(`https://www.github.com/acme/widgets/actions/workflows/12345`, { workflow: '12345', repo: 'acme/widgets' })
})

test('config: a bare workflow name keeps the current repo; blank, none, no and - hide CI', async () => {
  expect(ciFromAnswer(' nightly.yml ')).toEqual({ ok: true, ci: { workflow: 'nightly.yml' } })
  for (const a of ['', '  ', 'none', 'NONE', 'No', '-', 'none (hide CI)']) expect(ciFromAnswer(a)).toEqual({ ok: true, ci: null })
})

test('config: invalid CI answers are rejected with a reason naming the value', async () => {
  for (const bad of [
    'a b.yml',
    'w.yml; ls',
    '$(id)',
    'https://evil.example/acme/widgets/actions/workflows/w.yml',
    'https://github.com/acme',
    'https://github.com/acme/widgets',
    'https://github.com/acme/widgets/actions',
    'https://github.com/acme/widgets/actions/runs/123456',
    'https://github.com/-x/widgets/actions/workflows/w.yml',
    'https://github.com/acme/widgets/actions/workflows/a%20b.yml',
    'http://',
  ]) {
    const r = ciFromAnswer(bad)
    expect(r.ok).toBe(false)
    if (!r.ok) expect(r.error.length > 0).toBe(true)
  }
  const r = ciFromAnswer('w.yml; ls')
  if (!r.ok) expect(r.error).toContain('w.yml; ls')
  // an invalid branch in the query is rejected, never silently dropped
  expect(ciFromAnswer('https://github.com/acme/widgets/actions/workflows/w.yml?query=branch%3A-x').ok).toBe(false)
})

test('config: withConfig leaves ci alone when the patch omits it', async () => {
  expect(JSON.parse(withConfig('{"ci": {"workflow": "old.yml"}, "fillColor": "blue"}', {}))).toEqual({ ci: { workflow: 'old.yml' }, fillColor: 'blue' }) // an old fillColor is kept as it is, never read
  expect(JSON.parse(withConfig('{"ci": {"workflow": "old.yml"}}', { ci: null }))).toEqual({ ci: null })
})

test('config: withConfig writes only ci and version, keeps every other key, stays valid JSON (even from garbage)', async () => {
  expect(JSON.parse(withConfig('{"band": false, "fields": "ctx", "userColor": "red"}', { ci: { workflow: 'w.yml' }, version: true }))).toEqual({ band: false, fields: 'ctx', userColor: 'red', ci: { workflow: 'w.yml' }, version: true })
  expect(JSON.parse(withConfig('{"ci": {"workflow": "old.yml"}, "enabled": false}', { ci: { workflow: 'new.yml' }, version: true }))).toEqual({ ci: { workflow: 'new.yml' }, enabled: false, version: true })
  expect(JSON.parse(withConfig('{"enabled": true}', { ci: null, version: true }))).toEqual({ enabled: true, ci: null, version: true })
  expect(JSON.parse(withConfig('garbage', { ci: { workflow: 'w.yml' }, version: true }))).toEqual({ ci: { workflow: 'w.yml' }, version: true })
  expect(JSON.parse(withConfig(undefined, { ci: null, version: true }))).toEqual({ ci: null, version: true })
})
test('parseHelper: accepts the helper object, rejects garbage and its failure answer', async () => {
  expect(parseHelper(HELPER_AP)?.autopilot?.prefix).toBe('[r]')
  expect(parseHelper('{}')).toBeNull()
  expect(parseHelper('nope')).toBeNull()
  expect(parseHelper('[]')).toBeNull()
  expect(parseHelper('')).toBeNull()
  expect(parseHelper('{"branch":"main","autopilot":null}')?.autopilot).toBeNull()
  expect(parseHelper('{"branch":"m","autopilot":{"status":"running"}}')?.autopilot?.merged).toBe(0)
})

test('parseHelper: ci accepts only the four states; anything else is no ci', async () => {
  expect(parseHelper(HELPER)?.ci).toEqual({ state: 'failing', at: RUN_AT })
  const mk = (ci: unknown) => parseHelper(JSON.stringify({ ...BASE, ci }))?.ci
  expect(mk(null)).toBeNull()
  expect(mk({ state: 'exploded', at: 1 })).toBeNull()
  expect(mk({ state: '<script>', at: 1 })).toBeNull()
  expect(mk('failing')).toBeNull()
  expect(mk({ state: 'passing' })).toEqual({ state: 'passing', at: 0 })
})

test('ctxTone (context LEFT): green above 75, yellow above 50 up to 75, red at 50 or less', async () => {
  const tones = [100, 76, 75, 51, 50, 0].map(n => ctxTone(n, DEFAULTS))
  expect(tones).toEqual(['success', 'success', 'warning', 'warning', 'error', 'error'])
  // Custom thresholds keep the same strict boundaries.
  const custom = { ctxWarn: 40, ctxCrit: 15 }
  expect([41, 40, 16, 15, 0].map(n => ctxTone(n, custom))).toEqual(['success', 'warning', 'warning', 'error', 'error'])
  expect(meter(50)).toBe('▓▓▓▓▓░░░░░')
})

test('band ctx cell carries the tone at every boundary, in the wide and the narrow form', async () => {
  const want: Record<number, string> = { 100: 'success', 76: 'success', 75: 'warning', 51: 'warning', 50: 'error', 0: 'error' }
  for (const [left, color] of Object.entries(want)) {
    for (const cols of [140, 60]) {
      const cell = bandRows(snapAp({ ctxLeft: Number(left) }), NOCI, cols)[0].find(s => s.text.startsWith('ctx '))
      expect(cell?.text).toContain(`ctx ${left}%`)
      expect(cell?.color).toBe(color)
    }
  }
  // The colour follows the percentage shown: 75.4 is displayed as 75, which is yellow.
  expect(bandRows(snapAp({ ctxLeft: 75.4 }), NOCI, 140)[0].find(s => s.text.startsWith('ctx '))?.color).toBe('warning')
})

test('jobState: READY green at 0, WORKING (N) yellow from 1; narrow form drops the count', async () => {
  expect([0, 1, 5].map(n => jobState(n))).toEqual([
    { text: 'READY', color: 'success' },
    { text: 'WORKING (1)', color: 'warning' },
    { text: 'WORKING (5)', color: 'warning' },
  ])
  expect(jobState(5, false)).toEqual({ text: 'WORKING', color: 'warning' })
  expect(jobState(0, false)).toEqual({ text: 'READY', color: 'success' })
})

test('countJobs groups agent statuses', async () => {
  expect(countJobs([{ status: 'running' }, { status: 'pending' }, { status: 'idle' }, { status: 'waiting' }, { status: 'failed' }, { status: 'completed' }])).toEqual({ running: 2, waiting: 2, failed: 1 })
})

test('mode: AP ON while working, backing off, idle or paused; OFF when off, absent or no data', async () => {
  const mk = (prefix: string) => withHelper({ autopilot: { ...AP, prefix } })
  expect([isApOn(mk('[r]')), isApOn(mk('[b]')), isApOn(mk('[i]')), isApOn(mk('[p]'))]).toEqual([true, true, true, true])
  expect([isApOn(mk('[s]')), isApOn(snap()), isApOn(EMPTY)]).toEqual([false, false, false])
})

test('AP OFF row: repo @ branch | task ID + slug | jobs | you HH:MM (CI is its own top row); no AP, no ctx', async () => {
  const both = bandRows(snap(), CI, 160)
  expect(both.length).toBe(2)
  expect(text(both.slice(0, 1))).toMatch(/^CI \(nightly\.yml\) ✗ failing 10-26 \(\d+[dh] ago\)$/)
  const rows = both.slice(1)
  expect(text(rows)).toMatch(/^synxdb-build-pipeline @ t20261021-354035-decouple │ T20261021-354035 Decouple the nightly orchestrator │ WORKING \(1\) │ you \d\d:\d\d$/)
  for (const gone of ['AP', 'ctx']) expect(text(rows)).not.toContain(gone)
  // The repo cell carries the branch, so there is no separate branch cell.
  expect(text(rows).split('t20261021-354035-decouple').length).toBe(2)
})

test('AP ON row: AP elapsed/duration loops n done | ctx % | jobs | you HH:MM (CI is its own top row); no repo, branch or task', async () => {
  const both = bandRows(snapAp(), CI, 160)
  expect(both.length).toBe(2)
  expect(text(both.slice(0, 1))).toMatch(/^CI \(nightly\.yml\) ✗ failing 10-26/)
  const rows = both.slice(1)
  expect(text(rows)).toMatch(/^AP 2\/6h 3 loops ✓ 2 merged │ ctx 64% ▓▓▓▓▓▓░░░░ │ WORKING \(1\) │ you \d\d:\d\d$/)
  for (const gone of ['synxdb', 't20261021', 'T20261021']) expect(text(rows)).not.toContain(gone)
})

test('AP ON: paused is marked and stuck shows; a stopped autopilot gets the OFF row', async () => {
  const paused = text(bandRows(withHelper({ autopilot: { ...AP, prefix: '[p]', status: 'paused', stuck: 2 } }), NOCI, 160))
  expect(paused).toContain('AP ⏸ paused 2/6h ⚠2 3 loops')
  const stopped = text(bandRows(withHelper({ autopilot: { ...AP, prefix: '[s]', status: 'stopped' } }), NOCI, 160))
  expect(stopped).not.toContain('AP')
  expect(stopped).toContain('synxdb-build-pipeline')
})

test('with `ci` the band is never more than TWO rows, CI always the first, every row fits the terminal', async () => {
  for (const s of [snap(), snapAp()]) {
    for (const cols of [10, 20, 30, 40, 50, 60, 69, 70, 80, 99, 100, 120, 160, 300]) {
      const rows = bandRows(s, CI, cols)
      expect(rows.length).toBe(2)
      expect(rows[0].some(x => x.text.startsWith('CI'))).toBe(true)
      expect(rows[1].some(x => x.text.startsWith('CI'))).toBe(false)
      for (const r of rows) expect(r.map(x => x.text).join('').length).toBeLessThanOrEqual(Math.max(20, cols - 2))
    }
  }
})

test('with no `ci`: always ONE row at every width, in both modes, never wider than the terminal', async () => {
  for (const s of [snap(), snapAp()]) {
    for (const cols of [10, 20, 30, 40, 50, 60, 69, 70, 80, 99, 100, 120, 160, 300]) {
      const rows = bandRows(s, NOCI, cols)
      expect(rows.length).toBe(1)
      const line = rows[0].map(x => x.text).join('')
      expect(line.length).toBeLessThanOrEqual(Math.max(20, cols - 2))
      expect(line).not.toContain('\n')
      expect(line).not.toMatch(/│\s*│/)
    }
  }
})

test('tiers only change abbreviation: wide full labels, compact short, tiny minimal', async () => {
  expect(text(bandRows(snapAp(), CI, 140))).toContain('CI (nightly.yml) ✗ failing 10-26')
  expect(text(bandRows(snapAp(), NOCI, 140))).toContain('✓ 2 merged')
  const compact = text(bandRows(snapAp(), NOCI, 80))
  expect(compact).toContain('AP 2/6h 3 loops ✓ 2')
  expect(compact).not.toContain('merged')
  expect(compact).not.toContain('▓')
  const tiny = text(bandRows(snapAp(), NOCI, 60))
  expect(tiny).toContain('AP 2/6h 3L ✓ 2')
  expect(tiny).toContain('ctx 64%')
})

test('CI states: symbol, word, colour; the date shows when known', async () => {
  const cell = (state: string, at = RUN_AT) => bandRows(withHelper({ ci: { state, at } }), { ...CI, fields: ['ci'] }, 140)[0]
  const state = (st: string, at = RUN_AT) => cell(st, at).find(x => x.text.length > 1 && /(passing|failing|running|unknown)/.test(x.text))!
  const mark = (st: string) => cell(st).find(x => x.mark)
  expect([state('passing').text, state('passing').color, mark('passing')]).toEqual([' passing', 'success', { text: '✓', mark: 'ok' }])
  expect([state('failing').text, state('failing').color, mark('failing')?.text]).toEqual([' failing', 'error', '✗'])
  expect([state('running').text, state('running').color]).toEqual(['◐ running', 'warning'])
  expect([state('unknown').text, state('unknown').color]).toEqual(['? unknown', 'inactive'])
  expect(text([cell('passing')])).toMatch(/^CI \(nightly\.yml\) ✓ passing 10-26 \(\d+[dh] ago\)$/)
  expect(text([cell('passing', 0)])).toBe('CI (nightly.yml) ✓ passing')
})

test('CI layout: configured and answered -> two rows, CI alone on top; no `ci` -> exactly one row', async () => {
  for (const s of [snap(), snapAp()]) {
    const two = bandRows(s, CI, 140)
    expect(two.length).toBe(2)
    expect(text(two.slice(0, 1))).toMatch(/^CI \(nightly\.yml\) ✗ failing 10-26/)
    expect(text(two.slice(1))).not.toContain('CI')
    expect(text(two.slice(1))).not.toContain('failing')
    expect(bandRows(s, NOCI, 140).length).toBe(1)
    expect(bandRows(s, { ...CI, fields: ['repo', 'ap', 'ctx', 'jobs'] }, 140).length).toBe(1) // switched off in fields
  }
  expect(text(bandRows(withHelper({ ci: null }, HELPER_AP), CI, 160))).toBe(text(bandRows(snapAp(), NOCI, 160))) // no answer yet: one row
  expect(bandRows(withHelper({ ci: { state: 'failing', at: RUN_AT }, ledger: null, last_input_at: 0 }), { ...CI, fields: ['ci'] }, 140).length).toBe(1) // CI alone
})

test('CI row shrinks by width: workflow, then the state word, then the age, then the date; always fits', async () => {
  const at = (cols: number) => text(bandRows(snapAp(), { ...CI, fields: ['ci'] }, cols))
  expect(at(140)).toMatch(/^CI \(nightly\.yml\) ✗ failing 10-26 \(\d+[dh] ago\)$/)
  expect(at(40)).toMatch(/^CI ✗ failing 10-26 \(\d+[dh] ago\)$/)
  expect(at(24)).toMatch(/^CI ✗ 10-26 \(\d+[dh] ago\)$/)
  expect(at(20)).toMatch(/^CI ✗ 10-26( \(\d+[dh] ago\))?$/)
  for (let cols = 10; cols <= 160; cols++) expect(at(cols).length).toBeLessThanOrEqual(Math.max(20, cols - 2))
})

test('CI colours: green passing, yellow running, grey unknown get no highlight; red (failing) flags every segment of the row', async () => {
  const row = (st: string) => bandRows(withHelper({ ci: { state: st, at: RUN_AT } }), { ...CI, fields: ['ci'] }, 140)[0]
  for (const st of ['passing', 'running', 'unknown']) expect(row(st).some(x => x.alert)).toBe(false)
  expect(row('failing').every(x => x.alert === true && x.bold === true)).toBe(true)
  expect(row('failing').some(x => x.mark === 'fail' && x.text === '✗')).toBe(true)
  // the main row is never highlighted
  expect(bandRows(snapAp(), CI, 140)[1].some(x => x.alert)).toBe(false)
})

test('AP and queue share the second row, queue right after the AP and 24h cells, at wide and narrow widths', async () => {
  const q = { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 0 }
  const s = withHelper({ autopilot: { ...AP, stats: { has_history: true, merged_24h: 8, cycles_24h: 26, avg_merged_24h: 5.2, trend: 'up' } }, queue: q }, HELPER_AP)
  for (const cols of [200, 140]) {
    const rows = bandRows(s, CI, cols)
    expect(rows.length).toBe(2)
    expect(text(rows.slice(0, 1))).not.toContain('📋')
    expect(text(rows.slice(0, 1))).not.toContain('AP')
    const main = text(rows.slice(1))
    expect(main).toMatch(/^AP /)
    expect(main).toContain('📋')
    expect(main.indexOf('📋')).toBeGreaterThan(main.indexOf('/24h'))
    expect(main.indexOf('📋')).toBeLessThan(main.indexOf('ctx'))
  }
  // narrow (no 24h cell): queue still right behind AP, still on the second row
  const plain = withHelper({ queue: q }, HELPER_AP)
  for (const cols of [100, 90, 80, 70]) {
    const rows = bandRows(plain, CI, cols)
    expect(rows.length).toBe(2)
    expect(text(rows.slice(0, 1))).not.toContain('📋')
    expect(text(rows.slice(1))).toMatch(/^AP [^│]*│ 📋\d+/)
  }
  // AP off: queue still on the main row, never on the CI row
  const off = bandRows(withHelper({ queue: q }), CI, 140)
  expect(text(off.slice(0, 1))).not.toContain('📋')
  expect(text(off.slice(1))).toContain('📋')
})

test('narrow drop order, AP OFF: last input first, then task slug, then task ID, then the repo cell loses its branch; repo and jobs stay longest', async () => {
  const at = (cols: number) => text(bandRows(snap(), NOCI, cols))
  const flags = (t: string): Record<string, boolean> => ({
    lastat: /you \d\d:\d\d/.test(t) || /│ \d\d:\d\d/.test(t),
    slug: t.includes('Decou'),
    branch: t.includes('t20261021-35'),
    taskId: t.includes('T20261021-354035'),
  })
  // Within each tier the tier fixes the starting abbreviation; below that fields only go, in this order.
  for (const [hi, lo] of [[200, 100], [99, 70], [69, 22]]) {
    const startFlags = flags(at(hi))
    const gone: Record<string, number> = {}
    for (let cols = hi; cols >= lo; cols--) {
      const f = flags(at(cols))
      for (const k of Object.keys(f)) if (startFlags[k] && !f[k] && gone[k] === undefined) gone[k] = cols
    }
    const order = ['lastat', 'slug', 'taskId', 'branch'].filter(k => gone[k] !== undefined)
    for (let i = 1; i < order.length; i++) expect(gone[order[i - 1]]).toBeGreaterThanOrEqual(gone[order[i]])
  }
  expect(flags(at(200)).lastat).toBe(true)
  expect(flags(at(130)).slug).toBe(true)
  expect(at(40)).toContain('WORKING')
  expect(at(40)).toContain('synxdb')
  expect(at(40)).not.toMatch(/you |\d\d:\d\d/)
})

test('narrow drop order, AP ON: last input first, ctx meter, then ctx; AP and jobs stay', async () => {
  const at = (cols: number) => text(bandRows(snapAp(), NOCI, cols))
  expect(at(100)).toContain('you ')
  const tight = at(30)
  expect(tight).toContain('AP')
  expect(tight).toContain('WORKING')
  expect(tight).not.toContain('you ')
  expect(tight).not.toContain('▓')
})

test('last input: you HH:MM today, date when older, hidden when absent', async () => {
  const f = { ...NOCI, fields: ['lastat' as const] }
  expect(text(bandRows(withHelper({ last_input_at: NOW }), f, 140))).toMatch(/^you \d\d:\d\d$/)
  expect(text(bandRows(withHelper({ last_input_at: RUN_AT }), f, 140))).toMatch(/^you Oct 26 03:00$/)
  expect(bandRows(withHelper({ last_input_at: 0 }), f, 140)).toEqual([])
  const at = new Date(2026, 9, 24, 9, 5).getTime() / 1000
  expect(formatStamp(at, new Date(2026, 9, 24, 23, 0).getTime())).toBe('09:05')
  expect(formatStamp(at, new Date(2026, 9, 25, 8, 0).getTime())).toBe('Oct 24 09:05')
})

test('last input just after midnight: the previous day is named, in the band and in details', async () => {
  const now = new Date(2026, 9, 27, 0, 2).getTime()
  const h = withHelper({ last_input_at: now / 1000 - 300 })
  expect(text(bandRows(h, { ...NOCI, fields: ['lastat' as const] }, 140, now))).toBe('you Oct 26 23:57')
  expect(text(detailRows(h as any, NOCI, 140, now))).toContain('you Oct 26 23:57 (5m ago)')
})

test('band: empty when there is no data; the stale tag shows when the helper failed', async () => {
  expect(bandRows(EMPTY, DEFAULTS, 140)).toEqual([])
  expect(text(bandRows({ ...EMPTY, stale: true }, DEFAULTS, 140))).toBe('stale')
  expect(text(bandRows(snap({ stale: true }), NOCI, 160))).toContain('stale')
})

test('band: an unclaimed task or empty branch leaves no cell at all', async () => {
  const t = text(bandRows(withHelper({ task_id: '', task_title: '', branch: '' }), NOCI, 160))
  expect(t).toMatch(/^synxdb-build-pipeline │ WORKING \(1\) │ you /)
  expect(t).not.toContain('no claimed')
})

test('tier boundaries: tiny below 70, compact below 100, wide from 100', async () => {
  expect([tierOf(40), tierOf(69), tierOf(70), tierOf(99), tierOf(100), tierOf(200)]).toEqual(['tiny', 'tiny', 'compact', 'compact', 'wide', 'wide'])
})

test('truncateWords: whole words only, with an ellipsis; a single long word is hard-cut', async () => {
  expect(truncateWords('Silent drift in the nightly orchestrator', 28)).toBe('Silent drift in the nightly…')
  expect(truncateWords('short', 28)).toBe('short')
  expect(truncateWords('x'.repeat(40), 10)).toBe('xxxxxxxxx…')
  expect(truncateWords('anything', 0)).toBe('')
})

test('compactLine (the VS Code status line has no colour) draws the usage bar like the band: █ fill, no tone glyph swap', () => {
  const resets = Math.floor(Date.now() / 1000) + 18000 - 3660   // 30% used one hour in: red
  const red = { rateUsed: 30, rateResetsAt: resets, rateHistory: [] }
  const line = compactLine({ ...EMPTY, ...red } as any, { ...CI, fields: ['rate'] } as any)
  expect(line).toContain('███░░░░░░$') // 30% used; no usage-mode data: the runout marker sits on cell 10
  expect(line).not.toMatch(/[▓▒]/)
})

// The 5-hour fixture of hooks.test.tsx resets 72 minutes from now, so from 22:48 local the reset clock gains a `MM-DD` date prefix.
// The clock is injected here (local 12:00 and the three clocks around midnight), so this holds at any time of day.
for (const [h, m, crosses] of [[12, 0, false], [22, 50, true], [23, 30, true], [0, 10, false]] as [number, number, boolean][]) {
  test(`usage cell at local ${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}: the form walk holds, the reset clock has a date only past midnight`, () => {
    const now = new Date(2026, 11, 15, h, m).getTime()
    const reset = Math.floor(now / 1000) + 4320 // the hooks fixture: 80% used, 72 minutes left
    const rows = (cols: number) => bandRows({ ...EMPTY, rateUsed: 80, rateResetsAt: reset, rateHistory: [] }, { ...NOCI, fields: ['rate'] }, cols, now)
    const at = formatResetShort(reset, now)!
    const extra = at.when.length - formatResetShort(reset, reset * 1000)!.when.length
    expect(extra).toBe(crosses ? 6 : 0) // `12-16 ` is 6 columns
    expect(text(rows(200))).toMatch(crosses ? /↻12-16 \d\d:\d\d/ : /↻\d\d:\d\d/)
    expect(text(rows(200))).toMatch(/^DAY [▁▂▃▄▅▆▇█·]{5} ████████░\$/) // wide: the strip, then the bar
    const zone = at.zone ? 1 + at.zone.length : 0
    const f1 = 4 + 10 + 1 + 3 + 2 + at.when.length + zone + ' || WEEK --'.length // `DAY bar pct% ↻when zone || WEEK --`
    expect(text(rows(f1 + 6 + 2))).toMatch(/[▁▂▃▄▅▆▇█·]{5} ████████░\$/) // form 0 holds at its own width
    expect(text(rows(f1 + 2))).toMatch(/^DAY ████████░\$/) // mid: no room for the strip, the bar stays
    expect(text(rows(f1 + 2))).not.toMatch(/[▁▂▃▄▅▆▇█·]{5} /)
    expect(text(rows(f1 + 1))).not.toContain('$') // one column short: the bar goes
    if (f1 - 9 > 20) expect(text(rows(f1 - 9 + 1))).toBe('DAY 80% || WEEK --') // narrow: the percent alone (the band is never narrower than 20 columns)
  })
}

test('compactLine is one plain line within the 2,000 character limit', async () => {
  const line = compactLine(snap(), CI)
  expect(line).not.toContain('\n')
  expect(line.length).toBeLessThanOrEqual(2000)
  expect(line).toContain('synxdb-build-pipeline')
})

// --- repo cell: follows the session cwd (owner/name @ branch* (wt X) (account), arrow, root marker) ---

const repoCell = (h: object, extra = {}, cols = 200) => text(bandRows({ ...withHelper(h), ...extra }, { ...NOCI, fields: ['repo'] }, cols))

test('parseHelper: repo identity fields; main\'s `repo` string is untouched, missing fields are null', async () => {
  const h = parseHelper(JSON.stringify({ ...BASE, repo_slug: 'acme/widgets', repo_root: '/w/widgets', head: 'abc1234', dirty: 3, gh_account: 'work-user' }))!
  expect([h.repo, h.repo_slug, h.repo_root, h.head, h.dirty, h.gh_account, h.cwd]).toEqual(['synxdb-build-pipeline', 'acme/widgets', '/w/widgets', 'abc1234', 3, 'work-user', '/work/synxdb-build-pipeline'])
  const old = parseHelper('{"repo":"x","branch":"main"}')!
  expect([old.repo, old.repo_slug, old.repo_root, old.head, old.dirty, old.gh_account, old.cwd]).toEqual(['x', null, null, '', null, null, ''])
  expect(parseHelper(JSON.stringify({ ...BASE, dirty: 'many', gh_account: '', repo_slug: '' }))).toMatchObject({ dirty: null, gh_account: null, repo_slug: null })
})

test('repo cell: owner/name @ branch; the slug wins over the plain name, which is the fallback', async () => {
  expect(repoCell({ repo_slug: 'acme/widgets', branch: 'main' })).toBe('acme/widgets @ main')
  expect(repoCell({ repo_slug: null, repo: 'widgets', branch: 'main' })).toBe('widgets @ main')
})

test('parseHelper: active_repo is the switched clone name, absent or empty means the cwd clone', async () => {
  expect(parseHelper(JSON.stringify({ ...BASE, active_repo: 'synxdb-team' }))!.active_repo).toBe('synxdb-team')
  expect(parseHelper(JSON.stringify(BASE))!.active_repo).toBeNull()
  expect(parseHelper(JSON.stringify({ ...BASE, active_repo: '' }))!.active_repo).toBeNull()
})

test('repo cell: a /repo switch pointer shows the marker, wide forms say (switched), narrow ones keep the glyph', async () => {
  const h = { repo_slug: 'acme/team', branch: 'main', active_repo: 'team' }
  expect(repoCell(h)).toBe('⇄ acme/team (switched) @ main')
  expect(repoCell({ ...h, gh_account: 'work-user' })).toBe('⇄ acme/team (switched) @ main (work-user)')
  expect(repoCell(h, {}, 22)).toMatch(/^⇄ /)
  expect(repoCell({ ...h, active_repo: null })).toBe('acme/team @ main')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main' })).not.toContain('⇄')
})

test('repo cell: * marks a dirty tree (1 and 99 alike), a clean or unknown tree has none', async () => {
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', dirty: 1 })).toBe('a/b @ main*')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', dirty: 99 })).toBe('a/b @ main*')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', dirty: 0 })).toBe('a/b @ main')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', dirty: null })).toBe('a/b @ main')
  const star = bandRows(withHelper({ repo_slug: 'a/b', branch: 'main', dirty: 2 }), { ...NOCI, fields: ['repo'] }, 200)[0].find(s => s.text === '*')
  expect(star?.color).toBe('warning')
})

test('repo cell: detached HEAD, linked worktree and the gh account', async () => {
  expect(repoCell({ repo_slug: 'a/b', branch: '', head: 'abc1234' })).toBe('a/b @ detached abc1234')
  expect(repoCell({ repo_slug: 'a/b', branch: 'wt2', worktree: 'wt2-dir' })).toBe('a/b @ wt2 (wt wt2-dir)')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', gh_account: 'work-user' })).toBe('a/b @ main (work-user)')
  expect(repoCell({ repo_slug: 'a/b', branch: 'wt2', worktree: 'wt2-dir', dirty: 4, gh_account: 'work-user' })).toBe('a/b @ wt2* (wt wt2-dir) (work-user)')
  expect(repoCell({ repo_slug: 'a/b', branch: '', head: '' })).toBe('a/b')
})

test('repo cell: commits behind and ahead the remote sit right after the branch, only when there are some', async () => {
  const b = (behind: number, ahead: number) => ({ behind, ahead, base: 'upstream' as const })
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', behind: b(134, 0) })).toBe('a/b @ main ↓134')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', behind: b(0, 2) })).toBe('a/b @ main ↑2')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', behind: b(134, 2) })).toBe('a/b @ main ↑2 ↓134')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', dirty: 1, behind: b(3, 0) })).toBe('a/b @ main ↓3*')
  expect(repoCell({ repo_slug: 'a/b', branch: 'main', behind: null })).toBe('a/b @ main')
  expect(repoCell({ repo_slug: 'a/b', branch: '', head: 'abc1234', behind: b(5, 0) })).toBe('a/b @ detached abc1234')
})

test('repo cell: behind is neutral under the threshold and warning from it; ahead is always neutral', async () => {
  const seg = (behind: number, text: string) => bandRows(withHelper({ repo_slug: 'a/b', branch: 'main', behind: { behind, ahead: 1, base: 'upstream' } }), { ...NOCI, fields: ['repo'] }, 200)[0].find(x => x.text === text)
  expect(seg(19, ' ↓19')?.color).toBeUndefined()
  expect(seg(20, ' ↓20')?.color).toBe('warning')
  expect(seg(20, ' ↑1')?.color).toBeUndefined()
})

test('parseHelper: behind is read as whole counts, 0/0 or junk means none', async () => {
  const p = (behind: unknown) => parseHelper(JSON.stringify({ ...BASE, behind }))?.behind
  expect(p({ behind: 3, ahead: 1, base: 'origin' })).toEqual({ behind: 3, ahead: 1, base: 'origin' })
  expect(p({ behind: 3, ahead: 'x', base: 'weird' })).toEqual({ behind: 3, ahead: 0, base: 'upstream' })
  expect(p({ behind: 0, ahead: 0, base: 'upstream' })).toBeNull()
  expect(p({ behind: -4 })).toBeNull()
  expect(p('x')).toBeNull()
  expect(p(undefined)).toBeNull()
})

test('repo cell: outside a git repo it is just the folder name, no branch, no marks', async () => {
  expect(repoCell({ repo: 'Downloads', repo_slug: null, repo_root: null, branch: '', dirty: null, gh_account: null, cwd: '/Users/u/Downloads' })).toBe('Downloads')
})

test('repo cell: the arrow shows while the repo just changed, and only then', async () => {
  const h = { repo_slug: 'a/b', branch: 'main' }
  expect(repoCell(h, { moved: true })).toBe('→ a/b @ main')
  expect(repoCell(h, { moved: false })).toBe('a/b @ main')
  const arrow = bandRows({ ...withHelper(h), moved: true }, { ...NOCI, fields: ['repo'] }, 200)[0][0]
  expect([arrow.text, arrow.bold]).toEqual(['→ ', true])
})

test('repo cell: (root: X) only when the cwd is outside the session root', async () => {
  const h = { repo_slug: 'a/b', branch: 'main', cwd: '/other/b' }
  expect(repoCell(h, { sessionRoot: '/proj/launch' })).toBe('a/b @ main (root: launch)')
  expect(repoCell({ ...h, cwd: '/proj/launch' }, { sessionRoot: '/proj/launch' })).toBe('a/b @ main')
  expect(repoCell({ ...h, cwd: '/proj/launch/sub/dir' }, { sessionRoot: '/proj/launch/' })).toBe('a/b @ main')
  expect(repoCell({ ...h, cwd: '/proj/launch-two' }, { sessionRoot: '/proj/launch' })).toBe('a/b @ main (root: launch)') // not a path-prefix match
  expect(repoCell(h, { sessionRoot: null })).toBe('a/b @ main')
  expect(repoCell({ ...h, cwd: '' }, { sessionRoot: '/proj/launch' })).toBe('a/b @ main')
  const root = bandRows({ ...withHelper(h), sessionRoot: '/proj/launch' }, { ...NOCI, fields: ['repo'] }, 200)[0].find(s => s.text.includes('root:'))
  expect(root?.color).toBe('warning')
  expect([baseName('/a/b/'), baseName(''), isWithin('/a/b', '/a/b'), isWithin('/a/bc', '/a/b')]).toEqual(['b', '', true, false])
})

test('repo cell shrinks by width: worktree, then account, then names; the marker survives longest and the row never overflows', async () => {
  const full = { repo_slug: 'xinzweb/ccxp-skills', branch: 'feat/a-rather-long-branch-name', dirty: 2, worktree: 'wt-one', gh_account: 'shine-work', cwd: '/other/ccxp-skills' }
  const at = (cols: number) => text(bandRows({ ...withHelper(full), moved: true, sessionRoot: '/proj/launch' }, { ...NOCI, fields: ['repo'] }, cols))
  expect(at(200)).toBe('→ xinzweb/ccxp-skills @ feat/a-rather-long-branch-name* (wt wt-one) (shine-work) (root: launch)')
  const seen: string[] = []
  for (let cols = 200; cols >= 22; cols--) {
    const t = at(cols)
    expect(t.length).toBeLessThanOrEqual(Math.max(20, cols - 2))
    seen.push(t)
  }
  expect(seen.some(t => !t.includes('(wt ') && t.includes('(shine-work)'))).toBe(true) // worktree goes first
  expect(seen.some(t => !t.includes('(shine-work)') && t.includes('xinzweb/ccxp-skills'))).toBe(true)
  expect(seen.some(t => t.includes('ccxp-skills @') && !t.includes('xinzweb'))).toBe(true) // then the owner
  expect(seen[seen.length - 1]).toContain('ccxp-skills')
})

test('repo cell with the other cells: a narrow row keeps repo and jobs, and the repo cell also fits the compact line', async () => {
  const s = withHelper({ repo_slug: 'acme/widgets', branch: 'main', dirty: 1 })
  expect(text(bandRows(s, NOCI, 160))).toMatch(/^acme\/widgets @ main\* │ T20261021-354035 Decouple the nightly orchestrator │ WORKING \(1\) │ you \d\d:\d\d$/)
  expect(compactLine(s, CI)).toContain('acme/widgets @ main*')
  expect(text(bandRows(s, NOCI, 45))).toMatch(/^widgets\*/)
  expect(text(bandRows(s, NOCI, 45))).toContain('WORKING')
})

test('branch cell: shown on its own when `repo` is not a field; the repo cell otherwise says it once', async () => {
  expect(text(bandRows(snap(), { ...NOCI, fields: ['branch'] }, 200))).toBe(' t20261021-354035-decouple')
  expect(text(bandRows(snap(), { ...NOCI, fields: ['repo', 'branch'] }, 200))).toBe('synxdb-build-pipeline @ t20261021-354035-decouple')
})

// --- jobs cell: green READY when no job runs, yellow WORKING (N) otherwise; hidden without a ledger ---

const ledgerOf = (n: number) => ({ ledger: { running: Array.from({ length: n }, (_, i) => ({ job: 230 + i, title: `job ${i}` })), lifetime_jobs: 230 + n, parked: [], next_job: 231 + n, updated_at: '' } })
const jobsCell = (n: number, base = HELPER, cols = 200) => bandRows(withHelper(ledgerOf(n), base), { ...NOCI, fields: ['jobs'] }, cols)[0]

test('jobs cell: READY green at 0, WORKING (N) yellow at 1 and 5', async () => {
  expect(jobsCell(0).map(s => [s.text, s.color])).toEqual([['READY', 'success']])
  expect(jobsCell(1).map(s => [s.text, s.color])).toEqual([['WORKING (1)', 'warning']])
  expect(jobsCell(5).map(s => [s.text, s.color])).toEqual([['WORKING (5)', 'warning']])
})

test('jobs cell: no ledger means no cell at all (no READY without a source)', async () => {
  expect(bandRows(withHelper({ ledger: null }), { ...NOCI, fields: ['jobs'] }, 200)).toEqual([])
  expect(text(bandRows(withHelper({ ledger: null }), NOCI, 160))).not.toMatch(/READY|WORKING/)
  expect(text(bandRows(withHelper({ ledger: null }, HELPER_AP), NOCI, 160))).not.toMatch(/READY|WORKING/)
})

test('jobs cell sits before the last-input cell in both orderings; `fields` can switch it off', async () => {
  const idle = { ...ledgerOf(0) }
  expect(text(bandRows(withHelper(idle), NOCI, 160))).toMatch(/ │ READY │ you /)
  expect(text(bandRows(withHelper(idle, HELPER_AP), NOCI, 160))).toMatch(/ctx 64% ▓▓▓▓▓▓░░░░ │ READY │ you /)
  expect(text(bandRows(withHelper(idle), { ...NOCI, fields: ['repo', 'ci'] }, 160))).not.toContain('READY')
})

test('jobs cell narrow: the count goes before the word, READY keeps its word; the row stays one line', async () => {
  const work = withHelper(ledgerOf(3), HELPER_AP)
  const idle = withHelper(ledgerOf(0), HELPER_AP)
  expect(text(bandRows(work, NOCI, 140))).toContain('WORKING (3)')
  let seenBare = false
  for (let cols = 140; cols >= 22; cols--) {
    const t = text(bandRows(work, NOCI, cols))
    if (t.includes('WORKING') && !t.includes('WORKING (3)')) seenBare = true
    expect(t.includes('WORKING (3)') && seenBare).toBe(false) // never back to the count once dropped
    expect(bandRows(work, NOCI, cols).length).toBe(1)
  }
  expect(seenBare).toBe(true)
  expect(text(bandRows(idle, NOCI, 60))).toContain('READY')
  expect(text(bandRows(withHelper(ledgerOf(2)), NOCI, 60))).toMatch(/WORKING/)
})

// --- queued jobs (T20261220-268959): jobs the usage-mode gate refused, held by `ledger.sh queue`; `⏳ n` next to WORKING ---

const queuedOf = (running: number, queued: unknown) => ({ ledger: { ...ledgerOf(running).ledger, queued } })
const queuedCell = (running: number, queued: unknown, cols = 200) => bandRows(withHelper(queuedOf(running, queued)), { ...NOCI, fields: ['jobs'] }, cols)[0]

test('queued jobs: the band shows `⏳ n` (yellow) after WORKING or READY, nothing at 0 or without the count', async () => {
  expect(queuedCell(2, 1).map(s => [s.text, s.color])).toEqual([['WORKING (2)', 'warning'], [' ⏳ 1', 'warning']])
  expect(queuedCell(0, 3).map(s => s.text).join('')).toBe('READY ⏳ 3')
  expect(queuedCell(2, 0).map(s => s.text)).toEqual(['WORKING (2)'])
  expect(jobsCell(2).map(s => s.text)).toEqual(['WORKING (2)']) // an older helper sends no count
})

test('queued jobs: narrow forms shrink the count to `⏳n`, the row stays one line, the glyph is never dropped before the cell is', async () => {
  const s = withHelper(queuedOf(3, 2), HELPER_AP)
  expect(text(bandRows(s, NOCI, 140))).toContain('WORKING (3) ⏳ 2')
  let slim = false
  for (let cols = 140; cols >= 36; cols--) {
    const t = text(bandRows(s, NOCI, cols))
    expect(bandRows(s, NOCI, cols).length).toBe(1)
    if (t.includes('WORKING') && !t.includes('⏳ 2')) slim = true
    if (t.includes('WORKING')) expect(t).toMatch(/⏳ ?2/)
  }
  expect(slim).toBe(true)
})

test('queued jobs: the details WORK row reads `WORKING 🔨 2 ⏳ 1 🅿️ 2`, READY keeps the queue, zero adds nothing', async () => {
  expect(workRow(2, 400, { queued: 1 })[0]).toBe('WORK      WORKING 🔨 2 ⏳ 1 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✓ 23/24h ▲ AVG(28d) = 10.3/day')
  expect(workRow(0, 400, { queued: 2 })[0]).toMatch(/^WORK      READY ⏳ 2 🅿️ 2 \| /)
  expect(workRow(2, 400, { queued: 0 })[0]).toBe(workRow(2, 400)[0])
  const segs = detailRows(withHelper(workHelper(2, { queued: 1 })) as any, NOCI, 400, DETAIL_NOW).find(r => r[0]!.text.startsWith('WORK'))!
  expect(segs.find(s => s.text === '⏳ 1')?.color).toBe('warning')
})

test('queued jobs: parseHelper keeps a positive whole count and drops junk', async () => {
  const get = (queued: unknown) => parseHelper(JSON.stringify({ ...BASE, ledger: { running: [], lifetime_jobs: 5, parked: [], next_job: 6, updated_at: '', queued } }))!.ledger!.queued
  expect(get(2)).toBe(2)
  expect(get(2.9)).toBe(2)
  for (const junk of [0, -1, 'x', null, [], {}]) expect(get(junk)).toBeUndefined()
})

test('queued jobs: the legend lists ⏳ in the WORK group', async () => {
  const work = LEGEND.find(g => g.name === 'WORK')!
  expect(work.entries.find(e => e.glyph === '⏳')?.example).toBe('WORKING 🔨 2 ⏳ 1')
})

// --- session view (T20261211-369114): label chip, this session's count, +N other sessions; unchanged with one live session ---

const SESSION = { label: 'ccxp-skills', others: 1, other_labels: ['shop-api'] }
const sessionHelper = (n: number, extra: object = {}) => ({ ...ledgerOf(n), session: SESSION, ...extra })

test('session view: with one live session (no session key) the jobs cell is byte-identical to today', async () => {
  expect(jobsCell(2).map(s => s.text)).toEqual(['WORKING (2)'])
  expect(parseHelper(JSON.stringify({ ...BASE, session: null }))?.session).toBeUndefined()
  expect(parseHelper(JSON.stringify({ ...BASE, session: { label: '', others: 2 } }))?.session).toBeUndefined()
  expect(parseHelper(JSON.stringify({ ...BASE, session: { label: 'a', others: 0 } }))?.session).toBeUndefined()
})

test('session view: two live sessions show the label chip, this session count and +N other sessions', async () => {
  const row = bandRows(withHelper(sessionHelper(2)), { ...NOCI, fields: ['jobs'] }, 200)[0]
  expect(row.map(s => s.text).join('')).toBe('ccxp-skills · WORKING (2) · +1 other session')
  const many = bandRows(withHelper(sessionHelper(0, { session: { ...SESSION, others: 3 } })), { ...NOCI, fields: ['jobs'] }, 200)[0]
  expect(many.map(s => s.text).join('')).toBe('ccxp-skills · READY · +3 other sessions')
})

test('session view: the cell shrinks to the plain jobs cell and the row stays one line', async () => {
  const h = withHelper(sessionHelper(2), HELPER_AP)
  for (let cols = 160; cols >= 22; cols--) expect(bandRows(h, NOCI, cols).length).toBe(1)
  expect(text(bandRows(h, NOCI, 160))).toContain('ccxp-skills')
  expect(text(bandRows(h, NOCI, 30))).not.toContain('other session')
})

test('session view: details show the session line and the profile total next to this session count', async () => {
  const lines = detailRows(withHelper(sessionHelper(1, { ledger: { ...ledgerOf(1).ledger, running_total: 4 } })) as any, NOCI, 140, DETAIL_NOW).map(r => r.map(s => s.text).join(''))
  expect(lines.some(l => l.includes('session ccxp-skills · +1 other session (shop-api)'))).toBe(true)
  expect(lines.some(l => l.includes('WORKING 🔨 1 🅿️ 0 | profile total: 4 running'))).toBe(true)
  const single = detailRows(withHelper(ledgerOf(1)) as any, NOCI, 140, DETAIL_NOW).map(r => r.map(s => s.text).join(''))
  expect(single.join('\n')).not.toMatch(/profile total|other session/)
})

// --- anchor chip (T20261212-121402): the registry record's anchor (+ active repo after /repo switch) leads the jobs cell ---

test('anchor chip: a single session with a registry record shows `anchor · repo` before the jobs state', async () => {
  const jobs = (extra: object, n = 2) => bandRows(withHelper({ ...ledgerOf(n), ...extra }), { ...NOCI, fields: ['jobs'] }, 200)[0].map(s => s.text).join('')
  expect(jobs({ anchor_chip: 'pointer · lsc-pa' })).toBe('pointer · lsc-pa · WORKING (2)')
  expect(jobs({ anchor_chip: 'pointer' })).toBe('pointer · WORKING (2)')
  expect(jobs({ anchor_chip: 'unanchored' }, 0)).toBe('unanchored · READY')
  expect(jobs({})).toBe('WORKING (2)') // no record: unchanged
  expect(parseHelper(JSON.stringify({ ...BASE, anchor_chip: 'pointer' }))?.anchor_chip).toBe('pointer')
  expect(parseHelper(JSON.stringify({ ...BASE, anchor_chip: 5 }))?.anchor_chip).toBeUndefined()
})

test('anchor chip: with two live sessions the anchor replaces the label in the chip', async () => {
  const row = bandRows(withHelper(sessionHelper(2, { anchor_chip: 'ccxp-skills · lsc-pa' })), { ...NOCI, fields: ['jobs'] }, 200)[0]
  expect(row.map(s => s.text).join('')).toBe('ccxp-skills · lsc-pa · WORKING (2) · +1 other session')
})

// --- /hud details: the band expanded to live lines (seven at most, eight with a CI row) ---

const DETAIL_NOW = NOW * 1000
const detail = (s: object, cols = 140, cfg: typeof CI | typeof NOCI = NOCI) => detailRows(s as any, cfg, cols, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
/** The sections of a details render: label -> its lines (label column stripped, continuation lines included). */
const DETAIL_LABELS = ['CI', 'SUPPORT', 'CLONE', 'QUEUE', 'AUTOPILOT', 'SESSION', 'WORK', 'RELEASE', 'LEDGER']
const sections = (lines: string[]): Record<string, string[]> => {
  const out: Record<string, string[]> = {}
  let cur = ''
  for (const l of lines) {
    const lab = DETAIL_LABELS.find(x => l.startsWith(x + ' '))
    if (lab) { cur = lab; out[cur] = [l.slice(10)] } else if (cur && l.startsWith(' '.repeat(10))) out[cur]!.push(l.slice(10))
    else throw new Error(`line outside any section: ${JSON.stringify(l)}`)
  }
  return out
}
/** One section as a single string (wide terminals: no wrapping). */
const sect = (lines: string[], label: string): string => (sections(lines)[label] ?? []).join(' ')
/** The AUTOPILOT section: the autopilot's cells only. */
const apPart = (lines: string[]): string => sect(lines, 'AUTOPILOT')
const fullSnap = (over = {}) => ({
  ...withHelper({
    repo_slug: 'acme/widgets',
    dirty: 2,
    autopilot: { ...AP, next_wake_at: Math.floor(DETAIL_NOW / 1000) + 720 },
    ledger: { running: [{ job: 70, title: 'Redo HUD repo field' }, { job: 73, title: 'Autopilot cycle 2' }], lifetime_jobs: 82, stats: { finished_24h: 8, avg_finished_day: 5.2, window_days: 28, trend: 'up' }, parked: [{ id: 'k1' }, { id: 'k2' }], next_job: 83, updated_at: '', md: '/var/profile/ccxp-sessions/alpha/ledger.md' },
    ci: { state: 'passing', at: Math.floor(DETAIL_NOW / 1000) - 7200 },
    last_input_at: Math.floor(DETAIL_NOW / 1000) - 300,
  }),
  ...over,
})

test('formatAge: just now, minutes, hours, days; a future stamp is just now', async () => {
  const at = 1_000_000
  const age = (secs: number) => formatAge(at, (at + secs) * 1000)
  expect([age(0), age(59), age(60), age(3599), age(3600), age(86399), age(86400), age(259200)]).toEqual(['just now', 'just now', '1m ago', '59m ago', '1h ago', '23h ago', '1d ago', '3d ago'])
  expect(formatAge(at, (at - 50) * 1000)).toBe('just now')
})

test('AP ON (no duration): elapsed shows without a requested window; idle names its state', async () => {
  const on = text(bandRows(withHelper({ autopilot: { ...AP, status: 'on', requested_hr: 0 } }), NOCI, 160))
  expect(on).toContain('AP 2h 3 loops ✓ 2 merged')
  expect(on).not.toContain('/0h')
  const idle = text(bandRows(withHelper({ autopilot: { ...AP, status: 'on', prefix: '[i]', last_outcome: 'idle', requested_hr: 0 } }), NOCI, 160))
  expect(idle).toContain('AP idle 2h')
  // a probe that stopped before its claim (`probed`) leaves the loop quiet, not working: the same quiet word
  const probed = text(bandRows(withHelper({ autopilot: { ...AP, status: 'on', prefix: '[i]', last_outcome: 'probed', requested_hr: 0 } }), NOCI, 160))
  expect(probed).toContain('AP probed 2h')
  const paused = text(bandRows(withHelper({ autopilot: { ...AP, status: 'paused', prefix: '[p]', requested_hr: 0 } }), NOCI, 160))
  expect(paused).toContain('AP ⏸ paused 2h')
})

test('details: the repo group then the session group, no dividers, whatever the width (no queue data, no `ci`: no CI or QUEUE row, no first group)', async () => {
  const lines = detail(fullSnap({ rateUsed: 42 }), 140)
  expect(lines.map(l => l.slice(0, 9).trim())).toEqual(['CLONE', 'AUTOPILOT', 'SESSION', '', '', 'WORK', 'LEDGER'])
  expect(lines[2]).toMatch(/^SESSION {3}CONTEXT ▓▓▓▓▓▓░░░░ {2}64% +│ you \d\d:\d\d \(5m ago\)$/)
  expect(lines[3]).toBe('          DAY  42% used')
  expect(lines[4]).toMatch(/^ {10}WEEK .*-- │ no reading yet$/) // the week has no reading: unknown, not left out
  expect(lines[5]).toBe('WORK      WORKING 🔨 2 🅿️ 2 | ✓ 8/24h ▲ AVG(28d) = 5.2/day')
  expect(lines[0]).toBe('CLONE     acme/widgets @ t20261021-354035-decouple* │ T20261021-354035 Decouple the nightly orchestrator')
  expect(lines[1]).toMatch(/^AUTOPILOT AP on 2\/6h 3 loops ✓ 2 merged$/)
})

test('details: the section order is CI, SUPPORT, then repo (CLONE, QUEUE, AUTOPILOT), then session (SESSION, WORK, RELEASE, LEDGER)', async () => {
  const snap = fullSnap({ rateUsed: 42 }) as any
  snap.helper = { ...snap.helper, queue: { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 0 }, nightly: { red: 14, green: 16, strip: '+-++.-+' }, issues: { open: 12, undelivered: 7 }, plugin: { installed: '5.2.0', latest: '5.2.0' } }
  const lines = detail(snap, 400, CI)
  expect(lines.map(l => l.slice(0, 9).trim()).filter(l => l !== '')).toEqual(DETAIL_LABELS) // the unlabelled one is the DAY line
  expect(lines[0]!.startsWith('CI ')).toBe(true)
  expect(sect(lines, 'CI')).toMatch(/^✓ passing \(nightly, 2h ago\) │ nightly \+-\+\+\.-\+ \(last 7 days\)/)
  expect(sect(lines, 'SUPPORT')).toBe('issues 12 open | 7 not delivered')
  expect(sect(lines, 'QUEUE')).toBe('📋 44 = 🟢30 🔗6 📚3')
})

test('details: colours match the band (ctx tone, READY/WORKING) and the dirty mark is yellow', async () => {
  const rows = detailRows(fullSnap({ ctxLeft: 40 }) as any, NOCI, 140, DETAIL_NOW)
  const row = (label: string) => rows.find(r => r[0]!.text.startsWith(label))!
  expect(row('SESSION').find(s => s.text.startsWith('CONTEXT '))?.color).toBe('error')
  expect(rows.flat().find(s => s.text.startsWith('WORKING'))).toEqual({ text: 'WORKING 🔨 2', color: 'warning' })
  expect(row('CLONE').find(s => s.text === '*')?.color).toBe('warning')
  const idle = detailRows(withHelper({ ledger: { running: [], lifetime_jobs: 82, parked: [], next_job: 83, updated_at: '' } }) as any, NOCI, 140, DETAIL_NOW)
  expect(idle.flat().find(s => s.text === 'READY')).toEqual({ text: 'READY', color: 'success' })
})

test('details: the nightly strip (seven one-character pieces) is never split across lines', async () => {
  const snap = fullSnap() as any
  snap.helper = { ...snap.helper, nightly: { red: 14, green: 16, strip: '+-++.-+' } }
  for (let cols = 60; cols >= 22; cols--) {
    const build = sections(detail(snap, cols, CI)).CI!
    expect(build.join('\n'), `at ${cols}`).toContain('+-++.-+')
  }
})

test('details: sections with nothing to say are left out (no ledger, no CI config, no prompt time, no ctx)', async () => {
  const snapBare = { ...withHelper({ ledger: null, last_input_at: 0 }), ctxLeft: null }
  const lines = detail(snapBare, 140, DEFAULTS)
  expect(lines.length).toBe(2) // CLONE, AUTOPILOT (no ledger: no WORK section, so no session group)
  expect(lines[1]).toBe('AUTOPILOT AP off')
  expect(lines.join('\n')).not.toMatch(/READY|WORKING|you |CI/)
})

// --- AUTOPILOT / WORK split: AUTOPILOT carries only the autopilot, WORK every ledger row without the autopilot flag ---
const apRun = (job: number, flags: string) => ({ job, title: 't' + job, flags })
const splitLines = (helper: object) => detail(withHelper({ ci: null, ...helper }) as any, 400)

test('details split: autopilot cycles (flag autopilot) do not count as WORK; housekeeping jobs without the flag do', async () => {
  const led = (running: object[]) => ({ ledger: { running, lifetime_jobs: 9, parked: [], next_job: 10, updated_at: '' } })
  // only autopilot cycles running: WORK is READY, the cycles are named in AUTOPILOT
  const onlyAp = splitLines({ autopilot: { ...AP, busy: true, busy_slots: 2 }, ...led([apRun(5, 'autopilot'), apRun(6, 'autopilot,x')]) })
  expect(sect(onlyAp, 'WORK')).toMatch(/^READY/)
  expect(sect(onlyAp, 'AUTOPILOT')).toContain('2 cycles running')
  // a non-cycle job the autopilot started (no flag) is WORK
  const mixed = splitLines({ autopilot: { ...AP, busy: true, busy_slots: 1 }, ...led([apRun(5, 'autopilot'), apRun(7, '')]) })
  expect(sect(mixed, 'WORK')).toMatch(/^WORKING 🔨 1/)
  expect(sect(mixed, 'AUTOPILOT')).not.toMatch(/WORKING|READY|parked/)
  expect(sect(mixed, 'AUTOPILOT')).toContain('running')
  expect(sect(mixed, 'AUTOPILOT')).not.toContain('r7')
})

test('details split: AUTOPILOT carries status, max_dop use, working and claimed counts, 24h merged and next wake; WORK none of them', async () => {
  const lines = splitLines({ autopilot: { ...AP, next_wake_at: WAKE, stats: STATS }, ap_config: { max_dop: 6, reserved_slots: null, source: 'override', file: true }, queue: { ...AP_Q, apclaimed: 2 } })
  const ap = sections(lines)['AUTOPILOT']!
  expect(ap[0]).toMatch(/^AP on 2\/6h 3 loops ✓ 2 merged │ max_dop 6 · 0 running$/)
  expect(ap[1]).toBe('✓ 8/24h ▲ 🔁26 AVG = 5.2/day | working 0, claimed 2')
  expect(sect(lines, 'WORK')).toMatch(/^WORKING 🔨 1 🅿️ 3/)
  expect(sect(lines, 'WORK')).not.toMatch(/AP |held|claimed|max_dop|merged|next loop|stalled/)
  // nothing working and nothing claimed: no cell, and the retired hold wording never shows
  expect(sect(splitLines({ autopilot: { ...AP, next_wake_at: WAKE }, queue: AP_Q }), 'AUTOPILOT')).not.toMatch(/held|claimed|working/)
})

test('details split: a paused autopilot still shows its claimed count', async () => {
  const lines = splitLines({ autopilot: { ...AP, prefix: '[p]', status: 'paused' }, queue: { ...AP_Q, apclaimed: 2 } })
  expect(sections(lines)['AUTOPILOT']).toEqual(['AP ⏸ paused 2/6h 3 loops ✓ 2 merged', 'working 0, claimed 2'])
})

test('details split: autopilot off leaves AUTOPILOT as `AP off` only (no running, claimed, wake or 24h cells) and WORK keeps every job', async () => {
  const lines = splitLines({ autopilot: null, queue: { ...AP_Q, apclaimed: 3 } })
  expect(sect(lines, 'AUTOPILOT')).toBe('AP off')
  expect(sect(lines, 'WORK')).toMatch(/^WORKING 🔨 1 🅿️ 3/)
})

// --- AUTOPILOT on two lines: status, then progress ---
test('details AUTOPILOT: two lines, status then progress (on with claimed, paused, off, overdue, running)', async () => {
  const cfg = { max_dop: 6, reserved_slots: null, source: 'override', file: true }
  const lines = (helper: object, cols = 400) => sections(detail(withHelper({ ci: null, ...helper }) as any, cols))['AUTOPILOT']!
  const q = { ...AP_Q, apclaimed: 2 }
  const progress = '✓ 8/24h ▲ 🔁26 AVG = 5.2/day | working 0, claimed 2'
  // on, with claimed tasks: line 1 = state, slots, next loop; line 2 = 24h, average, working and claimed
  const on = lines({ autopilot: { ...AP, next_wake_at: WAKE, stats: STATS }, ap_config: cfg, queue: q })
  expect(on.length).toBe(2)
  expect(on[0]).toMatch(/^AP on 2\/6h 3 loops ✓ 2 merged │ max_dop 6 · 0 running$/)
  expect(on[1]).toBe(progress)
  // paused
  const paused = lines({ autopilot: { ...AP, prefix: '[p]', status: 'paused', stats: STATS }, ap_config: cfg, queue: q })
  expect(paused).toEqual(['AP ⏸ paused 2/6h 3 loops ✓ 2 merged │ max_dop 6 · 0 running', progress])
  // overdue: red, on line 1
  const od = { ...AP, next_wake_at: Math.floor(DETAIL_NOW / 1000) - 3 * 3600, stats: STATS }
  expect(lines({ autopilot: od, queue: q })).toEqual([expect.stringMatching(/│ stalled 3h$/), progress])
  const odRows = detailRows(withHelper({ ci: null, autopilot: od, queue: q }) as any, NOCI, 400, DETAIL_NOW)
  expect(odRows.flat().find(x => x.text.startsWith('stalled'))?.color).toBe('error')
  // running cycles stay on line 1
  expect(lines({ autopilot: { ...AP, busy: true, busy_slots: 3, stats: STATS }, queue: q })[0]).toMatch(/│ 3 cycles running$/)
  // off: one line, `AP off`; nothing for line 2
  expect(lines({ autopilot: null, queue: q })).toEqual(['AP off'])
  // claimed alone (no stats yet) still go on a second line; none and no stats: one line
  expect(lines({ autopilot: { ...AP, next_wake_at: WAKE }, queue: q })).toEqual([expect.stringMatching(/^AP on 2\/6h 3 loops ✓ 2 merged(?!.*next loop)/), 'working 0, claimed 2'])
  expect(lines({ autopilot: { ...AP, next_wake_at: WAKE }, queue: AP_Q }).length).toBe(1)
  // the second line carries a blank label column and the same colours: claimed above working warning, arrow success
  const rows = detailRows(withHelper({ ci: null, autopilot: { ...AP, next_wake_at: WAKE, stats: STATS }, queue: q }) as any, NOCI, 400, DETAIL_NOW)
  const second = rows[rows.findIndex(r => r[0].text.startsWith('AUTOPILOT')) + 1]!
  expect(second[0]!.text).toBe(' '.repeat(10))
  expect(second.find(x => x.text === 'working 0, claimed 2')?.color).toBe('warning')
  expect(second.find(g => /▲/.test(g.text))?.color).toBe('success')
  // a narrow terminal wraps each line on its own; no label is abbreviated
  const narrow = lines({ autopilot: { ...AP, next_wake_at: WAKE, stats: STATS }, ap_config: cfg, queue: q }, 50)
  expect(squash(narrow.join(''))).toBe(squash(on.join('')))
})

test('details: WORK shows thread counts by state after the jobs group, zero parts left out, nothing without threads', async () => {
  const base = { running: [], lifetime_jobs: 82, parked: [{ id: 'k1' }], next_job: 83, updated_at: '' }
  // through parseHelper (the raw helper JSON), so a junk count is normalized the way the HUD sees it
  const row = (threads?: object) => sect(detail(withHelper({}, JSON.stringify({ ...BASE, ledger: { ...base, ...(threads ? { threads } : {}) } })) as any, 140), 'WORK')
  expect(row({ waiting: 2, open: 5, parked: 1 })).toBe('READY 🅿️ 1 | threads 🙋2 📂5 🅿️1')
  expect(row({ waiting: 0, open: 3, parked: 0 })).toBe('READY 🅿️ 1 | threads 📂3')
  expect(row({ waiting: 0, open: 0, parked: 0 })).toBe('READY 🅿️ 1')
  expect(row()).toBe('READY 🅿️ 1') // v3 ledger or an older helper: no threads key
  expect(row({ waiting: 'x', open: -1, parked: 1.9 })).toBe('READY 🅿️ 1 | threads 🅿️1') // junk counts are 0, fractions floor
})

test('details: parked shows the count only, never the parked ids', async () => {
  const ids = ['k5', 'k6', 'k7', 'k8', 'k9', 'k10', 'k11', 'k12', 'k13']
  const ledger = { running: [], lifetime_jobs: 82, parked: ids.map(id => ({ id })), next_job: 83, updated_at: '' }
  const lines = detail(withHelper({ ledger }) as any, 140)
  expect(sect(lines, 'WORK')).toMatch(/READY 🅿️ 9$/)
  expect(lines.join('\n')).not.toMatch(/k\d/)
})

const jobsLine = (stats: unknown, cols = 400) => jobsPart(detail(withHelper({ ledger: { running: [], lifetime_jobs: 782, stats, parked: [], next_job: 783, updated_at: '' } }) as any, cols))
const jobsPart = (lines: string[]): string => sect(lines, 'WORK').replace(/^.*?(?=READY|WORKING)/, '')
const JS = { finished_24h: 8, avg_finished_day: 5.2, window_days: 28, trend: 'up' }

test('details: the jobs cells end with `✓ n/24h AVG(28d) = m/day` and never show a total, lifetime or first-entry figure', async () => {
  expect(jobsLine(JS)).toBe('READY 🅿️ 0 | ✓ 8/24h ▲ AVG(28d) = 5.2/day')
  expect(jobsLine({ ...JS, finished_24h: 3, trend: 'down' })).toBe('READY 🅿️ 0 | ✓ 3/24h ▼ AVG(28d) = 5.2/day')
  expect(jobsLine({ ...JS, finished_24h: 5, avg_finished_day: 5.04, trend: 'flat' })).toBe('READY 🅿️ 0 | ✓ 5/24h AVG(28d) = 5.0/day') // equal at one decimal: no arrow
  expect(jobsLine({ ...JS, finished_24h: 1 })).toBe('READY 🅿️ 0 | ✓ 1/24h ▲ AVG(28d) = 5.2/day') // no singular word any more
  expect(jobsLine({ ...JS, window_days: 9 })).toBe('READY 🅿️ 0 | ✓ 8/24h ▲ AVG(9d) = 5.2/day') // a young journal says its own span
  expect(jobsLine(null)).toBe('READY 🅿️ 0') // no stats, no cell, no total fallback
  expect(jobsLine(undefined)).toBe('READY 🅿️ 0')
  const text = detail(fullSnap(), 140).join('\n') + jobsLine(JS)
  expect(text).not.toMatch(/total jobs|lifetime|jobs started|since |last 24h|tasks finished|28d average/)
})

// --- the WORK row in the owner's form (T20261216-188981): `WORKING 🔨 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✓ 23/24h ▲ AVG(28d) = 10.3/day` ---
const WORK_RUN = (n: number) => Array.from({ length: n }, (_, i) => ({ job: 90 + i, title: `job ${i}` }))
const workHelper = (running: number, over: object = {}) => ({
  ledger: { running: WORK_RUN(running), lifetime_jobs: 99, stats: { finished_24h: 23, avg_finished_day: 10.3, window_days: 28, trend: 'up' }, parked: [{ id: 'k1' }, { id: 'k2' }], next_job: 100, updated_at: '', threads: { waiting: 2, open: 5, parked: 1 }, ...over },
})
const workRow = (running: number, cols: number, over: object = {}) => {
  const rows = detailRows(withHelper(workHelper(running, over)) as any, NOCI, cols, DETAIL_NOW)
  const at = rows.findIndex(r => r[0]!.text.startsWith('WORK'))
  const out = [rows[at]!]
  for (let i = at + 1; i < rows.length && rows[i]![0]!.text.trim() === '' && !/^─/.test(rows[i]![0]!.text); i++) out.push(rows[i]!) // the wrapped lines under the label
  return out.map(r => r.map(s => s.text).join(''))
}

test('WORK row: the owner target at full width, every group in its colour', async () => {
  const lines = workRow(3, 400)
  expect(lines).toEqual(['WORK      WORKING 🔨 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✓ 23/24h ▲ AVG(28d) = 10.3/day'])
  const segs = detailRows(withHelper(workHelper(3)) as any, NOCI, 400, DETAIL_NOW).find(r => r[0]!.text.startsWith('WORK'))!
  expect(segs.find(s => s.text === 'WORKING 🔨 3')?.color).toBe('warning')
  expect(segs.find(s => s.text === '🅿️ 2')?.dim).toBeFalsy()
  expect(segs.find(s => s.text === '🙋2')?.color).toBe('warning') // waiting on the owner stays yellow
  expect(segs.find(s => s.text === '📂5')?.color).toBeUndefined()
  expect(segs.find(s => s.text.includes('▲'))?.color).toBe('success')
  expect(segs.filter(s => s.text === ' | ').length).toBe(2)
  expect(segs.filter(s => s.text === ' | ').every(s => s.dim)).toBe(true)
})

test('WORK row: idle reads READY with no hammer count, parked is dim at 0 and lit above', async () => {
  expect(workRow(0, 400)[0]).toBe('WORK      READY 🅿️ 2 | threads 🙋2 📂5 🅿️1 | ✓ 23/24h ▲ AVG(28d) = 10.3/day')
  const segs = (p: object[]) => detailRows(withHelper(workHelper(0, { parked: p })) as any, NOCI, 400, DETAIL_NOW).find(r => r[0]!.text.startsWith('WORK'))!
  expect(segs([]).find(s => s.text === '🅿️ 0')?.dim).toBe(true)
  expect(segs([{ id: 'k' }]).find(s => s.text === '🅿️ 1')?.dim).toBeFalsy()
  expect(segs([]).find(s => s.text === 'READY')).toEqual({ text: 'READY', color: 'success' })
})

test('WORK row: the profile total cell sits right after the jobs group', async () => {
  const rows = detailRows(withHelper(sessionHelper(1, { ledger: { ...workHelper(3).ledger, running_total: 4 } })) as any, NOCI, 400, DETAIL_NOW)
  const line = rows.find(r => r[0]!.text.startsWith('WORK'))!.map(s => s.text).join('')
  expect(line).toBe('WORK      WORKING 🔨 3 🅿️ 2 | profile total: 4 running | threads 🙋2 📂5 🅿️1 | ✓ 23/24h ▲ AVG(28d) = 10.3/day')
})

test('WORK row: narrow steps shorten only the finished group, first `✓ 23▲ AVG 10.3/d`, then `✓ 23▲`', async () => {
  // the jobs group (17) + 3 + threads (19) + 3 = 42 before the finished group
  const jobs = 'WORKING 🔨 3 🅿️ 2 | threads 🙋2 📂5 🅿️1 | '
  expect(displayWidth(jobs)).toBe(42)
  const full = '✓ 23/24h ▲ AVG(28d) = 10.3/day'
  const mid = '✓ 23▲ AVG 10.3/d'
  const tiny = '✓ 23▲'
  const at = (avail: number) => workRow(3, avail + DETAIL_LABEL_WIDTH + 2) // the row is cols - 2 wide, minus the label column
  expect(at(42 + displayWidth(full))).toEqual(['WORK      ' + jobs + full])
  expect(at(42 + displayWidth(full) - 1)).toEqual(['WORK      ' + jobs + mid])
  expect(at(42 + displayWidth(mid))).toEqual(['WORK      ' + jobs + mid])
  expect(at(42 + displayWidth(mid) - 1)).toEqual(['WORK      ' + jobs + tiny])
  expect(at(42 + displayWidth(tiny))).toEqual(['WORK      ' + jobs + tiny])
  // the window label stays dynamic in every form that has one, and no arrow when equal
  expect(workRow(3, 400, { stats: { finished_24h: 23, avg_finished_day: 10.3, window_days: 9, trend: 'up' } })[0]).toContain('AVG(9d) = 10.3/day')
  expect(workRow(3, 80, { stats: { finished_24h: 23, avg_finished_day: 10.3, window_days: 9, trend: 'flat' } })[0]).toContain('✓ 23 AVG 10.3/d')
  expect(workRow(3, 400, { stats: { finished_24h: 4, avg_finished_day: 10.3, window_days: 28, trend: 'down' } })[0]).toContain('✓ 4/24h ▼ AVG(28d)')
})

test('WORK row: no threads, no thread group; no stats, no finished group', async () => {
  expect(workRow(3, 400, { threads: undefined, stats: undefined })[0]).toBe('WORK      WORKING 🔨 3 🅿️ 2')
  expect(workRow(1, 400, { threads: { waiting: 0, open: 0, parked: 0 } })[0]).toBe('WORK      WORKING 🔨 1 🅿️ 2 | ✓ 23/24h ▲ AVG(28d) = 10.3/day')
})

test('WORK row: no line is ever wider than the terminal, at any width, with or without threads', async () => {
  for (const running of [0, 3, 12]) {
    for (const over of [{}, { threads: undefined }, { stats: undefined, threads: { waiting: 11, open: 22, parked: 33 } }]) {
      for (let cols = 22; cols <= 120; cols++) {
        for (const line of workRow(running, cols, over)) expect(displayWidth(line), `${running} running, ${cols} cols: ${line}`).toBeLessThanOrEqual(cols - 2)
      }
    }
  }
})

test('cutTail: a symbol and its emoji selector go together, a wide character that straddles the cut goes whole', async () => {
  expect(cutTail('ab🅿️', 1)).toBe('ab')
  expect(cutTail('ab🅿️', 2)).toBe('ab')
  expect(cutTail('ab🅿️', 3)).toBe('a')
  expect(cutTail('ab🔨', 1)).toBe('ab')
  expect(cutTail('abc', 2)).toBe('a')
})

test('WORK row: the parking glyph takes two columns like the other WORK emoji, in the width and the wrap', async () => {
  for (const g of ['🔨', '🙋', '📂', '🅿️']) expect(displayWidth(g), g).toBe(2)
  // at 22 columns the groups wrap word by word; a one-column count for 🅿️ would let a wrapped line run past the width
  const lines = workRow(0, 22, { parked: Array.from({ length: 5 }, (_, i) => ({ id: `k${i}` })), threads: { waiting: 1, open: 1, parked: 1 }, stats: undefined })
  expect(lines.length).toBeGreaterThan(1)
  for (const l of lines) expect(displayWidth(l)).toBeLessThanOrEqual(22 - 2)
})

test('details: the jobs 24h arrow is green above, red below, and absent for equal', async () => {
  const arrow = (stats: object) => detailRows(withHelper({ ledger: { running: [], lifetime_jobs: 782, stats, parked: [], next_job: 783, updated_at: '' } }) as any, NOCI, 140, DETAIL_NOW).find(r => r[0]!.text.startsWith('WORK'))!.find(g => /[▲▼]/.test(g.text))
  expect(arrow(JS)?.color).toBe('success')
  expect(arrow({ ...JS, trend: 'down' })?.color).toBe('error')
  expect(arrow({ ...JS, trend: 'flat' })).toBeUndefined()
})

test('parseHelper: ledger.stats is kept when it is an object, otherwise null; only the two figures and the window survive', async () => {
  const get = (stats: unknown) => parseHelper(JSON.stringify({ ...BASE, ledger: { running: [], lifetime_jobs: 5, stats, parked: [], next_job: 6, updated_at: '' } }))!.ledger!.stats
  expect(get(JS)).toEqual(JS)
  expect(get({ finished_24h: 2.7, avg_finished_day: 1, trend: 'sideways', lifetime_jobs: 99, first: '2026-01-01' })).toEqual({ finished_24h: 2, avg_finished_day: 1, window_days: 28, trend: 'flat' })
  for (const bad of [undefined, null, 'x', []]) expect(get(bad)).toBeNull()
})

test('details: every line fits the terminal at every width and the band row is untouched', async () => {
  for (let cols = 140; cols >= 22; cols--) {
    for (const s of [fullSnap(), fullSnap({ stale: true, rateUsed: 99 })]) {
      for (const line of detail(s, cols)) expect(displayWidth(line)).toBeLessThanOrEqual(Math.max(20, cols - 2))
    }
  }
  expect(bandRows(fullSnap() as any, NOCI, 140).length).toBe(1)
})

const squash = (t: string) => t.replace(/[\s│|]+/g, '')

test('details: a narrow terminal wraps a section onto an indented line, never cuts or abbreviates anything', async () => {
  const snap = () => fullSnap({ rateUsed: 42, rate7Used: 34 })
  const wide = sections(detail(snap(), 400))
  expect(wide.SESSION).toEqual([expect.stringMatching(/^CONTEXT ▓▓▓▓▓▓░░░░ {2}64% +│ you /), 'DAY  42% used', 'WEEK 34% used'])
  // 56 columns: the SESSION row no longer fits on one line, so it wraps under the cells (indented by the label width)
  const lines = detail(snap(), 56)
  const sess = lines.filter((l, i) => i < 3 && (l.startsWith('SESSION') || l.startsWith(' '.repeat(10))))
  expect(sess.length).toBeGreaterThan(1)
  expect(sess[1]!.startsWith(' '.repeat(10))).toBe(true)
  expect(sess.join('\n')).not.toContain('…')
  // at every width every section keeps ALL of its text (modulo the blanks the wrapping eats) and every line fits
  for (let cols = 140; cols >= 22; cols--) {
    const narrow = sections(detail(snap(), cols))
    // WORK is the one section with narrower finished forms (`✓ 8▲ AVG 5.2/d`, `✓ 8▲`); its jobs group stays whole at every width
    for (const label of Object.keys(wide).filter(l => l !== 'WORK')) expect(squash(narrow[label]!.join('')), `${label} at ${cols} columns`).toBe(squash(wide[label]!.join('')))
    expect(squash(narrow.WORK!.join('')), `WORK at ${cols} columns`).toMatch(/^WORKING🔨2🅿️2\|?✓8(\/24h▲AVG\(28d\)=5\.2\/day|▲(AVG5\.2\/d)?)$/)
    expect(detail(snap(), cols).join('\n')).not.toContain('…')
    // no shortened forms at any width (the band's ctx / 5h / bare `total` forms never appear in details)
    expect(detail(snap(), cols).join('\n')).not.toMatch(/\bctx\b|5h limit|5-hour limit|API-equivalent|total \d|\bnext in\b/)
  }
  const old = Math.floor(DETAIL_NOW / 1000) - 3 * 86400
  expect(sect(detail(fullSnap({ helper: { ...fullSnap().helper, last_input_at: old } }), 400), 'SESSION')).toMatch(/you \w{3} \d+ \d\d:\d\d \(3d ago\)$/)
})

const RATE_NOW = 1_800_000_000_000
const rateReset = (elapsedSec: number) => RATE_NOW / 1000 + 5 * 3600 - elapsedSec

test('rateRunoutHours: used% / elapsed projects the time to 100%; null when it outlasts the window or data is thin ', () => {
  // 50% in 1h: 1h more to full, 4h still in the window
  expect(Math.round(rateRunoutHours(50, rateReset(3600), RATE_NOW)! * 1000)).toBe(1000)
  // 80% in 2h: 0.5h to full
  expect(Math.round(rateRunoutHours(80, rateReset(7200), RATE_NOW)! * 1000)).toBe(500)
  // 10% in 2h: 18h to full, past the reset
  expect(rateRunoutHours(10, rateReset(7200), RATE_NOW)).toBeNull()
  expect(rateRunoutHours(50, null, RATE_NOW)).toBeNull() // no reset time
  expect(rateRunoutHours(0, rateReset(3600), RATE_NOW)).toBeNull() // nothing used
  expect(rateRunoutHours(50, rateReset(60), RATE_NOW)).toBeNull() // under 2 minutes elapsed: no projection
  expect(rateRunoutHours(50, RATE_NOW / 1000 - 5, RATE_NOW)).toBeNull() // window already reset
  expect(rateRunoutHours(100, rateReset(3600), RATE_NOW)).toBeNull() // already at the limit: no estimate
})

test('formatRunout: 1.5h from an hour, 40m below, never 0m', () => {
  expect([formatRunout(1.5), formatRunout(1), formatRunout(2.04), formatRunout(2 / 3), formatRunout(0.001), formatRunout(0.995)]).toEqual(['1.5h', '1h', '2h', '40m', '1m', '1h'])
})


test('resetEpochSec: epoch seconds, milliseconds, a numeric string or an ISO string; anything else is null', () => {
  expect([resetEpochSec(1_800_000_000), resetEpochSec(1_800_000_000_000), resetEpochSec('1800000000'), resetEpochSec('2027-01-15T08:00:00Z'), resetEpochSec('x'), resetEpochSec(null), resetEpochSec(0)]).toEqual([1_800_000_000, 1_800_000_000, 1_800_000_000, 1_800_000_000, null, null, null])
})

test('rateRunoutSec: seconds to 100% at the burn rate; the window length is a parameter', () => {
  expect(rateRunoutSec(50, rateReset(1800), RATE_NOW)).toBe(1800)
  expect(rateRunoutSec(50, RATE_NOW / 1000 + 6 * 86400, RATE_NOW, 7 * 86400)).toBe(86400)
  expect(rateRunoutSec(10, rateReset(1800), RATE_NOW)).toBeNull() // outlasts the window
})

// --- usage indicator (T20261214-795038): one three-tone rule, strip, bar, the two usage lines ---

const toneAt = (used: number, elapsedSec: number, windowSec = 5 * 3600) => usageTone(used, RATE_NOW / 1000 + windowSec - elapsedSec, RATE_NOW, windowSec)

test('usageTone: projected 79.9 / 80 / 80.1 is green, green, amber; 99.9 / 100 / 100.1 is amber, amber, red (1 h into 5 h, projected = used x 5)', () => {
  expect(RATE_AMBER_PROJECTED_PCT).toBe(80)
  expect([15.98, 16, 16.02].map(u => toneAt(u, 3600))).toEqual(['success', 'success', 'warning'])
  expect([19.98, 20, 20.02].map(u => toneAt(u, 3600))).toEqual(['warning', 'warning', 'error'])
})

test('usageTone: guards (under 1% used, under 2 minutes in), spent limit, no reset time, a reset in the past', () => {
  expect(toneAt(0.99, 3600)).toBe('success') // too little used to project
  expect(toneAt(1, 3600)).toBe('success') // 1% at 1 h projects 5%
  expect(toneAt(50, 119)).toBe('success') // under 2 minutes: no projection, however much is used
  expect(toneAt(50, 120)).toBe('error') // 2 minutes in: 50% projects 750%
  expect(toneAt(100, 3600)).toBe('error')
  expect(toneAt(99.6, 17000)).toBe('error') // rounds to 0% left
  expect(usageTone(100, null, RATE_NOW)).toBe('error')
  expect(usageTone(50, null, RATE_NOW)).toBe('success') // no reset time: nothing to project
  expect(usageTone(50, RATE_NOW / 1000 - 5, RATE_NOW)).toBe('success') // the window already reset
})

test('usageTone: red exactly when rateRunoutSec is non-null (left > 0), for the 5-hour and the 7-day window; amber never has a runout', () => {
  for (const sec of [5 * 3600, 7 * 86400]) {
    for (const used of [0, 0.5, 1, 5, 20, 40, 60, 79, 85, 95, 99, 99.4]) {
      for (const frac of [0.001, 0.01, 0.1, 0.25, 0.5, 0.75, 0.99]) {
        const elapsed = sec * frac
        const resets = RATE_NOW / 1000 + sec - elapsed
        const tone = usageTone(used, resets, RATE_NOW, sec)
        const runout = rateRunoutSec(used, resets, RATE_NOW, sec)
        expect(tone === 'error').toBe(runout !== null)
        if (tone === 'warning') expect(runout).toBeNull()
      }
    }
  }
})

test('usageStrip: level to glyph at the step boundaries, gaps for future cells and cells with no sample, window edges, older window ignored', () => {
  const E = 3 * 3600 + 60 // three hours in: the current cell is 3 of 5 hourly cells
  const resets = RATE_NOW / 1000 + 18000 - E
  const start = resets - 18000
  const at = (i: number, u: number) => ({ t: start + 3600 * i, u })
  expect(usageStrip([at(0, 0), at(1, 12.4), at(2, 12.5)], 50, resets, RATE_NOW)).toBe('▁▁▂▅·')
  expect(usageStrip([at(0, 100)], 100, resets, RATE_NOW)).toBe('█··█·')
  expect(usageStrip([], 7, resets, RATE_NOW)).toBe('···▁·') // no samples: gaps, the current cell is live
  expect(usageStrip(undefined, 7, resets, RATE_NOW)).toBe('···▁·')
  expect(usageStrip([at(1, 30)], 30, resets, RATE_NOW)).toBe('·▃·▃·')
  // samples in the current or a future cell are ignored; the live reading wins for the current cell
  expect(usageStrip([at(3, 99), at(4, 99)], 10, resets, RATE_NOW)).toBe('···▁·')
  // left edge is the last refill, right edge the next: the first cell starts at resets - 5 h, the last ends at resets
  const late = RATE_NOW / 1000 + 5 // 5 seconds before the reset: the last cell
  expect(usageStrip([], 100, late, RATE_NOW)).toBe('····█')
  const first = RATE_NOW / 1000 + 18000 - 10 // 10 seconds into the window: the first cell
  expect(usageStrip([], 0, first, RATE_NOW)).toBe('▁····')
  // unaligned reset time: a sample whose slot straddles the window start goes to cell 0, older windows are ignored
  const odd = resets + 7 * 60 // not on an hour grid
  const s2 = odd - 18000
  expect(usageStrip([{ t: s2 - 300, u: 40 }], 10, odd, RATE_NOW).startsWith('▄')).toBe(true) // straddles the start
  expect(usageStrip([{ t: s2 - 1200, u: 40 }], 10, odd, RATE_NOW).startsWith('·')).toBe(true) // an older window's sample
  // the 15-minute log is finer than the cell: the last sample of an hour is the cell, whatever order they come in
  const quarters = [10, 20, 30, 40].map((u, i) => ({ t: s2 + 900 * i, u }))
  expect(usageStrip(quarters, 10, odd, RATE_NOW).startsWith('▄')).toBe(true)
  expect(usageStrip([...quarters].reverse(), 10, odd, RATE_NOW).startsWith('▄')).toBe(true)
  expect(usageStrip([...quarters, { t: s2 + 3600, u: 60 }], 10, odd, RATE_NOW).startsWith('▄▅')).toBe(true) // the next hour is the next cell
})

// --- the last round behind the strip, the used bar, and rows that stay at a rollover (T20261217-360919) ---

const kinds = (cells: ReadonlyArray<{ glyph: string; kind: string }>) => cells.map(c => c.kind[0]).join('')

test('usageStrip: cells this round reached are its own, cells still to come are the last round, a past cell without a sample stays a gap', () => {
  const resets = RATE_NOW / 1000 + 18000 - (2 * 3600 + 60) // cell 2 of 5 is current
  const start = resets - 18000
  const prevR = start - 600
  const prev = { r: prevR, s: lv([0, 1, 2, 3, 4]).map((u, i) => ({ t: prevR - 18000 + 3600 * i, u })) }
  const cells = usageStripCells([{ t: start, u: lv([7])[0]! }], lv([5])[0]!, resets, RATE_NOW, 18000, prev)
  expect(cells.map(c => c.glyph).join('')).toBe('█·▆▄▅') // hour 1 has no sample this round: a gap, never the last round
  expect(kinds(cells)).toBe('ngnll')
  // no earlier round, or a "previous" one that is really this window: the future is a gap
  expect(usageStrip([], 7, resets, RATE_NOW)).toBe('··▁··')
  expect(usageStrip([], 7, resets, RATE_NOW, 18000, { r: resets - 30, s: prev.s })).toBe('··▁··')
  // a rolled window: nothing reached, every cell is the last round
  const rolled = usageStripCells(undefined, 0, null, RATE_NOW, 18000, prev)
  expect(rolled.map(c => c.glyph).join('')).toBe('▁▂▃▄▅')
  expect(kinds(rolled)).toBe('lllll')
})

test('usageStrip over 7 days: last week fills the days still to come', () => {
  const resets = RATE_NOW / 1000 + HALF_WEEK - 1234 // cell 3 of 7 is current
  const prevR = resets - WEEK_SEC
  const prev = { r: prevR, s: lv([0, 1, 2, 3, 4, 5, 6]).map((u, i) => ({ t: prevR - WEEK_SEC + 86400 * i + 50, u })) }
  const cells = usageStripCells([], 30, resets, RATE_NOW, WEEK_SEC, prev)
  expect(cells.map(c => c.glyph).join('')).toBe('···▃▅▆▇')
  expect(kinds(cells)).toBe('gggnlll')
})

test('usageBar counts USED from the left; `$` is the runout marker: on cell 10 without data, on the helper\'s cell with it', () => {
  const bar = (used: number, p?: number) => {
    const snap = { rateUsed: used, rateResetsAt: RATE_NOW / 1000 + 9000 } as any
    if (p !== undefined) snap.helper = { usage_mode: { mode: 'GREEN', windows: [{ label: 'DAY', known: true, used, p, cell: Math.round(p), fill: used / 10, colour: 'GREEN' }] } }
    return rateBand(snap).flat().find(g => g.text.includes('$'))!.text
  }
  expect(bar(4)).toBe('░░░░░░░░░$') // no data: no projected runout
  expect(bar(42, 6.2)).toBe('████░$░░░░')
  expect(bar(96, 10)).toBe('█████████$')
  expect(bar(80, 5)).toBe('████$███░░'.replace('████$███░░', '████$███░░')) // fill past the marker: running out
})

const EARLIER = (r: number, levels: number[], sec = 18000, cell = 3600) => ({ r, s: lv(levels).map((u, i) => ({ t: r - sec + cell * i, u })) })
const withRounds = (over: object, day: object[] = [], week: object[] = []) => {
  const s = fullSnap(over) as any
  return { ...s, helper: { ...s.helper, rate_rounds: { five_hour: day, seven_day: week } } }
}
const usageText = (s: any, cols = 200, now = RATE_NOW) => clockless(bandRows(s, { ...NOCI, fields: ['rate'] } as any, cols, now))

test('rollover keeps DAY: unknown (`--`, never 0%) behind the strip of the last round; WEEK is untouched', () => {
  const expired = RATE_NOW / 1000 - 5
  const last = EARLIER(expired, [1, 4, 5, 6, 6])
  const week = weekSnap(HALF_WEEK, 30)
  // the engine reports no 5-hour window at all, or still the expired one: the same row
  for (const day of [{ rateUsed: null, rateResetsAt: null }, { rateUsed: 88, rateResetsAt: expired }]) {
    const snap = withRounds({ ...day, ...week }, [last])
    expect(usageText(snap)).toBe('DAY ▂▅▆▇▇ -- || WEEK ···▃··· ███░░░░░░$ 30% ↻CLOCK')
  }
  const [row] = bandRows(withRounds({}, [last]) as any, { ...NOCI, fields: ['rate'] } as any, 200, RATE_NOW)
  expect(row!.find(g => g.text === '▂▅▆▇▇')).toEqual({ text: '▂▅▆▇▇', dim: true, gray: true })
  expect(text([row!])).not.toMatch(/%|↻--:--|░/) // no number, no empty bar: nothing that reads as measured
  // details says it in words
  expect(detailRows(withRounds({}, [last]) as any, NOCI, 200, RATE_NOW).map(r => r.map(g => g.text).join('')).find(l => l.includes('DAY'))).toMatch(/DAY {2}▂▅▆▇▇ +│ +-- │ no reading yet$/)
  // an expired engine reading with no log at all still keeps the row
  expect(usageText(fullSnap({ rateUsed: 20, rateResetsAt: expired }))).toBe('DAY ····· -- || WEEK --')
})

test('before the first engine reading the log stands in: a live window keeps its percent and reset, with the window before behind it', () => {
  const resets = RATE_NOW / 1000 + 18000 - 3660
  const now = EARLIER(resets, [2, 3])
  const prev = EARLIER(resets - 18000 - 900, [1, 4, 5, 6, 6])
  expect(usageText(withRounds({}, [now, prev]))).toBe('DAY ▃▄▆▇▇ ████░░░░░$ 39% ↻CLOCK || WEEK --')
  expect(usageText(withRounds({}, []))).toBe('') // nothing ever seen: API-key login, no row
})

test('the stand-in percent is the newest one known, not the first sample of its log slot', () => {
  const resets = RATE_NOW / 1000 + 18000 - 3660
  expect(usageText(withRounds({}, [{ ...EARLIER(resets, [0, 1]), u: 55 }]))).toMatch(/ 55% ↻CLOCK \|\| WEEK --$/)
  expect(parseHelper(JSON.stringify({ branch: 'main', rate_rounds: { five_hour: [{ r: 1, u: 55, s: [] }, { r: 2, u: 'x', s: [] }] } }))!.rate_rounds!.five_hour).toEqual([{ r: 1, u: 55, s: [] }, { r: 2, s: [] }])
})

test('compactLine draws last-round cells as gaps: plain text cannot show that they are not this round', () => {
  const expired = Math.floor(Date.now() / 1000) - 5
  const s = withRounds({}, [EARLIER(expired, [1, 4, 5, 6, 6])])
  expect(compactLine(s, { ...CI, fields: ['rate'] } as any)).toBe('DAY ····· -- || WEEK --')
})

test('a live window draws the round before it, never its own lines or one inside its window', () => {
  const resets = RATE_NOW / 1000 + 18000 - 3660
  const own = EARLIER(resets, [2, 3])
  const prev = EARLIER(resets - 18000 - 900, [1, 4, 5, 6, 6])
  const snap = withRounds({ ...usageSnap(3660, 30, lv([0])) }, [own, prev])
  expect(usageText(snap)).toBe('DAY ▁▃▆▇▇ ███░░░░░░$ 30% ↻CLOCK || WEEK --')
})

test('parseHelper keeps only finite usage rounds, and drops the key when there are none', () => {
  const base = { branch: 'main', task_id: '' }
  const got = parseHelper(JSON.stringify({ ...base, rate_rounds: { five_hour: [{ r: 10, s: [{ t: 1, u: 2 }, { t: 'x', u: 2 }, null] }, { r: 'x', s: [] }, { r: 5 }], seven_day: 'no' } }))!
  expect(got.rate_rounds).toEqual({ five_hour: [{ r: 10, s: [{ t: 1, u: 2 }] }], seven_day: [] })
  expect(parseHelper(JSON.stringify({ ...base, rate_rounds: { five_hour: [], seven_day: [] } }))!.rate_rounds).toBeUndefined()
  expect(parseHelper(JSON.stringify(base))!.rate_rounds).toBeUndefined()
})

test('usageBar: fill rounding and the marker cell k = clamp(round(p), 1, 10), p = projected runout in cells', () => {
  expect(usageBar(100, 8)).toBe('███████$██')
  expect(usageBar(70, 6)).toBe('█████$█░░░')
  expect(usageBar(64, 6)).toBe('█████$░░░░')
  expect(usageBar(70, 8)).toBe('███████$░░')
  expect(usageBar(0, 4)).toBe('░░░$░░░░░░')
  // clamps: a runout already now puts the marker in cell 1, none before the window end in cell 10
  expect(usageBar(50, 0)).toBe('$████░░░░░')
  expect(usageBar(50, 10)).toBe('█████░░░░$')
  expect(usageBar(50, 0.4)).toBe('$████░░░░░')
  expect(usageBar(54.9, 9.5)).toBe('█████░░░░$')
  expect(usageBar(5, 5)).toBe('█░░░$░░░░░') // 0.5 rounds to 1 cell
})

const detailR = (s: object, cols = 400) => detailRows(fullSnap(s) as any, NOCI, cols, RATE_NOW).map(r => r.map(x => x.text).join(''))
const rateBand = (over: object, cols = 200, cfgOver: object = {}) => bandRows(fullSnap(over) as any, { ...NOCI, fields: ['rate'], ...cfgOver } as any, cols, RATE_NOW)
// the merged band row: `↻` then `HH:MM` or `MM-DD HH:MM`, and the zone after the last clock only (never swallow the ` || ` that follows a clock)
const clockless = (rows: Seg[][]) => text(rows).replace(/↻(\d\d-\d\d )?\d\d:\d\d(?: (?!\|\|)[^\s|]+)?/g, '↻CLOCK')
/** A snapshot `E` seconds into the 5-hour window with `us` as the samples of the hourly cells 0..n-1. */
const usageSnap = (E: number, used: number, us: number[] = []) => {
  const resets = RATE_NOW / 1000 + 18000 - E
  return { rateUsed: used, rateResetsAt: resets, rateHistory: us.map((u, i) => ({ t: resets - 18000 + 3600 * i, u })) }
}
// a cell sample for each strip glyph index
const lv = (idx: number[]) => idx.map(i => i * 12.5 + 1)

// --- the two usage lines, DAY (5-hour) and WEEK (7-day), with aligned columns (T20261214-821921) ---

const WEEK_SEC = 7 * 86400
const HALF_WEEK = WEEK_SEC / 2
/** A snapshot `E` seconds into the 7-day window with `us` as the samples of the daily cells 0..n-1. */
const weekSnap = (E: number, used: number, us: number[] = []) => {
  const resets = RATE_NOW / 1000 + WEEK_SEC - E
  return { rate7Used: used, rate7ResetsAt: resets, rate7History: us.map((u, i) => ({ t: resets - WEEK_SEC + 86400 * i, u })) }
}
const zeros = (n: number) => new Array(n).fill(0)

test('usage row: DAY and WEEK on one row, ` || ` between, `↻` for reset: exact strings at 0%, 30% and 100% used and with red and amber tones (the fill is █ in every tone)', () => {
  const cases: Array<[string, object, string]> = [
    // DAY is 5 hourly cells, WEEK 7 daily ones; nothing is padded or aligned in a merged row; the percent is not padded
    ['0% used', { ...usageSnap(10860, 0, zeros(3)), ...weekSnap(HALF_WEEK, 0, zeros(3)) },
      'DAY ▁▁▁▁· ░░░░░░░░░$ 0% ↻CLOCK || WEEK ▁▁▁▁··· ░░░░░░░░░$ 0% ↻CLOCK'],
    ['30% used', { ...usageSnap(7260, 30, lv([0, 1])), ...weekSnap(HALF_WEEK, 30, lv([0, 1, 2])) },
      'DAY ▁▂▃·· ███░░░░░░$ 30% ↻CLOCK || WEEK ▁▂▃▃··· ███░░░░░░$ 30% ↻CLOCK'],
    ['100% used', { ...usageSnap(10860, 100, lv([0, 3, 6])), ...weekSnap(HALF_WEEK, 100, lv([0, 3, 6])) },
      'DAY ▁▄▇█· █████████$ 100% ↻CLOCK || WEEK ▁▄▇█··· █████████$ 100% ↻CLOCK'],
    ['red fills', { ...usageSnap(3660, 30, lv([0])), ...weekSnap(HALF_WEEK, 60) },
      'DAY ▁▃··· ███░░░░░░$ 30% ↻CLOCK || WEEK ···▅··· ██████░░░$ 60% ↻CLOCK'],
    ['amber fills', { ...usageSnap(7260, 36, lv([0, 1])), ...weekSnap(HALF_WEEK, 45) },
      'DAY ▁▂▃·· ████░░░░░$ 36% ↻CLOCK || WEEK ···▄··· █████░░░░$ 45% ↻CLOCK'],
  ]
  for (const [name, snap, colour] of cases) {
    const rows = rateBand(snap)
    expect([name, rows.length]).toEqual([name, 1]) // one row for both windows
    expect([name, clockless(rows)]).toEqual([name, colour])
  }
})

test('usage row: the typical full row (today DAY reset, 2-digit percent, 3-letter zone) is at most 80 columns', () => {
  const [row] = rateBand({ ...usageSnap(7260, 30, lv([0, 1])), ...weekSnap(HALF_WEEK, 30, lv([0, 1, 2])) })
  const t = text([row!])
  const dayDate = /^DAY [^|]* ↻\d\d-\d\d /.test(t) ? 6 : 0 // only DAY's own clock (WEEK's always has the date) // a zone whose local day differs at the fixed clock
  const zone = formatResetShort(RATE_NOW / 1000 + WEEK_SEC - HALF_WEEK, RATE_NOW)!.zone
  expect(t.length - dayDate - (zone.length - 3)).toBeLessThanOrEqual(80)
  expect(t).toMatch(/^DAY \S{5} \S{10} \d+% ↻(\d\d-\d\d )?\d\d:\d\d \|\| WEEK \S{7} \S{10} \d+% ↻\d\d-\d\d \d\d:\d\d( \S+)?$/)
})

test('usage row: the timezone is named once, after the last clock', () => {
  const both = text(rateBand({ ...usageSnap(7260, 30), ...weekSnap(HALF_WEEK, 30) }))
  expect(both).toMatch(/^DAY .*↻(\d\d-\d\d )?\d\d:\d\d \|\| WEEK .*↻\d\d-\d\d \d\d:\d\d \S+$/)
  expect((both.match(/\d\d:\d\d/g) ?? []).length).toBe(2)
  const zone = both.split(' ').pop()!
  expect(both.split(zone).length - 1).toBe(1) // once
  expect(text(rateBand(usageSnap(7260, 30)))).toMatch(/^DAY .*↻(\d\d-\d\d )?\d\d:\d\d \S+ \|\| WEEK --$/) // one clock: the zone follows it
  expect(text(rateBand({ ...usageSnap(7260, 30), rate7Used: 34 }))).toMatch(/^DAY .*↻(\d\d-\d\d )?\d\d:\d\d \S+ \|\| WEEK 34% used$/) // WEEK has no clock
})

test('usage row: each window carries its own tone; strips and `||` dim, labels and the reset in the default colour; no marker', () => {
  const [row] = rateBand({ ...usageSnap(7260, 30), ...weekSnap(HALF_WEEK, 60) })
  const at = row!.findIndex(g => g.text === ' || ')
  expect(row![at]!.dim).toBe(true)
  for (const [part, tone] of [[row!.slice(0, at), 'success'], [row!.slice(at + 1), 'error']] as const) {
    expect(part.find(g => g.text.includes('$'))?.color).toBe(tone)
    expect(part.find(g => /%$/.test(g.text))?.color).toBe(tone)
    // this round's cells are bright, the gaps dim
    expect(part.find(g => /^[▁▂▃▄▅▆▇█]+$/.test(g.text))).toEqual({ text: expect.any(String) })
    expect(part.find(g => /^·+$/.test(g.text))?.dim).toBe(true)
    expect(part.find(g => g.text.includes('↻'))?.color).toBeUndefined()
    expect(part[0]!.color).toBeUndefined()
  }
  expect([row![0]!.text, row![at + 1]!.text]).toEqual(['DAY ', 'WEEK '])
  expect(text([row!])).not.toMatch(/▲|reset/)
})

test('usage row: the week reset always shows the date (MM-DD), the 5-hour one only when it is not today', () => {
  expect(text(rateBand({ ...usageSnap(17900, 30), ...weekSnap(WEEK_SEC - 100, 30) }))).toMatch(/^DAY .* ↻\d\d:\d\d \|\| WEEK .* ↻\d\d-\d\d \d\d:\d\d \S+$/)
  // DAY resets 30 hours from now: another day whatever the time
  expect(text(rateBand(usageSnap(18000 - 30 * 3600, 30)))).toMatch(/^DAY .* ↻\d\d-\d\d \d\d:\d\d \S+ \|\| WEEK --$/)
  expect(text(rateBand(usageSnap(18000 - 30 * 3600, 30)))).not.toMatch(/\d{4}-\d\d-\d\d/) // never the year
  expect(formatResetShort(1_800_000_000 + 30 * 3600, 1_800_000_000_000, 'Asia/Shanghai')).toEqual({ when: '01-16 22:00', zone: 'CST' })
  expect(formatResetShort(1_800_000_000 + 3600, 1_800_000_000_000, 'Asia/Shanghai')).toEqual({ when: '17:00', zone: 'CST' })
  expect(formatResetShort(1_800_000_000 + 3600, 1_800_000_000_000, 'Asia/Shanghai', true)).toEqual({ when: '01-15 17:00', zone: 'CST' })
  expect(formatResetShort(NaN, 0)).toBeNull()
  // the details form is the long one, still
  expect(formatResetClock(1_800_000_000 + 30 * 3600, 1_800_000_000_000, 'Asia/Shanghai')).toBe('2027-01-16 22:00 CST')
})

test('usage row: `↻` is one column wide, so the row is as wide as its character count', () => {
  expect(displayWidth('↻')).toBe(1)
  expect(charWidth('↻'.codePointAt(0)!)).toBe(1)
  expect(displayWidth('⏰')).toBe(2) // why not the alarm clock: it would overflow the row by a column per use
  const [row] = rateBand({ ...usageSnap(7260, 30), ...weekSnap(HALF_WEEK, 30) })
  expect(displayWidth(text([row!]))).toBe(text([row!]).length)
})

test('usage row: narrowing takes the row through the four forms, each held exactly down to its own width; never dropped', () => {
  const snap = { ...usageSnap(3660, 30, lv([0])), ...weekSnap(HALF_WEEK, 30) }
  const widest = (rows: Seg[][]) => Math.max(...rows.map(r => displayWidth(text([r]))))
  const forms = [rateBand(snap, 200)]
  for (let f = 1; f <= 3; f++) forms.push(rateBand(snap, widest(forms[f - 1]!) + 1)) // one column short of the previous form (the band keeps 2)
  expect(forms.map(clockless)).toEqual([
    'DAY ▁▃··· ███░░░░░░$ 30% ↻CLOCK || WEEK ···▃··· ███░░░░░░$ 30% ↻CLOCK',
    'DAY ███░░░░░░$ 30% ↻CLOCK || WEEK ███░░░░░░$ 30% ↻CLOCK',
    'DAY █ 30% ↻CLOCK || WEEK █ 30% ↻CLOCK',
    'DAY 30% || WEEK 30%',
  ])
  for (const [i, rows] of forms.entries()) {
    expect(rows.length).toBe(1)
    expect([i, rateBand(snap, widest(rows) + 2)]).toEqual([i, rows]) // the form holds exactly down to its own width
    if (i < 3) expect([i, widest(rateBand(snap, widest(rows) + 1))]).toEqual([i, widest(forms[i + 1]!)]) // one column less takes the next form
  }
  expect(forms.map(widest)).toEqual([widest(forms[0]!), widest(forms[1]!), widest(forms[2]!), 19])
  expect(forms[0]!.length).toBe(1)
  expect(rateBand(snap, 5).length).toBe(1) // never dropped
  expect(widest(rateBand(snap, 5))).toBeLessThanOrEqual(20) // only cut, in the band's own minimum width
})

test('usage row: a window with no reset time keeps `42% used` in every form and the other window still takes its form', () => {
  const snap = { rateUsed: 42, ...weekSnap(HALF_WEEK, 30) }
  expect(clockless(rateBand(snap, 200))).toBe('DAY 42% used || WEEK ···▃··· ███░░░░░░$ 30% ↻CLOCK')
  expect(clockless(rateBand(snap, 50))).toBe('DAY 42% used || WEEK █ 30% ↻CLOCK')
  expect(clockless(rateBand(snap, 40))).toBe('DAY 42% used || WEEK 30%')
})

test('usage row: its own row after the main row; only with the rate field on', () => {
  const snap = { ...usageSnap(3660, 30), ...weekSnap(HALF_WEEK, 30), ctxLeft: 64 }
  const rows = rateBand(snap, 200, { fields: ['ctx', 'rate'] })
  expect(rows.map(r => text([r]).slice(0, 4))).toEqual(['ctx ', 'DAY '])
  expect(rows.length).toBe(2)
  expect(text(rateBand(snap, 200, { fields: ['ctx'] }))).not.toMatch(/DAY|WEEK|↻/)
})

test('usage row: a window that is not reported shows `--` beside the one that is; nothing of either shows nothing', () => {
  expect(clockless(rateBand(usageSnap(3660, 30, lv([0]))))).toBe('DAY ▁▃··· ███░░░░░░$ 30% ↻CLOCK || WEEK --')
  expect(clockless(rateBand(weekSnap(HALF_WEEK, 30)))).toBe('DAY -- || WEEK ···▃··· ███░░░░░░$ 30% ↻CLOCK')
  expect(text(rateBand({ ...usageSnap(3660, 30), rate7Used: 34, rate7ResetsAt: RATE_NOW / 1000 - 5 }))).toContain('|| WEEK ······· --') // WEEK's reset has passed: unknown
  expect(text(rateBand({}))).toBe('') // API-key login: nothing
  expect(text(rateBand({ rateUsed: 20, rateResetsAt: RATE_NOW / 1000 - 5 }))).toBe('DAY ····· -- || WEEK --') // past reset: the window existed
})

test('usage row: a window with no reset time is the short text form, tone from usageTone', () => {
  expect(text(rateBand({ rateUsed: 42 }))).toBe('DAY 42% used || WEEK --')
  expect(rateBand({ rateUsed: 42 }).flat().find(g => g.text === '42% used')?.color).toBe('success')
  expect(rateBand({ rateUsed: 100 }).flat().find(g => g.text === '100% used')?.color).toBe('error')
  expect(text(rateBand({ rateUsed: 42, rate7Used: 34 }))).toBe('DAY 42% used || WEEK 34% used')
})

const MODE = (day: any, week?: any) => ({ mode: [day, week].some(w => w?.colour === 'RED') ? 'RED' : [day, week].some(w => w?.colour === 'AMBER') ? 'AMBER' : 'GREEN', windows: [{ label: 'DAY', known: true, ...day }, ...(week ? [{ label: 'WEEK', known: true, ...week }] : [])] })

test('usage mode (T20261217-416803): the window tone is the helper colour, `runs out in` is the helper runout, the MODE line and the band cell follow the mode', () => {
  const day = { used: 50, p: 5, cell: 5, fill: 5, colour: 'RED', runout_h: 1.5 }
  const week = { used: 10, p: 10, cell: 10, fill: 1, colour: 'GREEN' }
  const snap: any = { ...usageSnap(9000, 50), ...weekSnap(HALF_WEEK, 10), helper: { usage_mode: MODE(day, week) } }
  const rows = detailRows(fullSnap(snap) as any, NOCI, 400, RATE_NOW)
  const dayRow = rows.find(r => r.some(g => g.text.startsWith('DAY')))!
  const weekRow = rows.find(r => r.some(g => g.text.startsWith('WEEK')))!
  const runs = dayRow.find(g => /runs out in 1\.5h/.test(g.text))!
  expect(runs.color).toBe('error')
  expect(weekRow.some(g => /runs out/.test(g.text))).toBe(false)
  expect(dayRow.find(g => g.text.includes('$'))!.text).toBe('████$░░░░░'.replace('████$', '████$'))
  expect(dayRow.find(g => g.text.includes('$'))!.color).toBe('error')
  expect(weekRow.find(g => g.text.includes('$'))!.color).toBe('success')
  expect(rows.map(r => r.map(g => g.text).join('')).some(l => /^ *MODE +🔴 RED \(no new jobs\)/.test(l))).toBe(true)
  expect(text(rateBand(snap))).toMatch(/^mode 🔴 R\n/) // the main row, above DAY and WEEK
  expect(text(rateBand(snap))).not.toMatch(/runs out/)
  const amber: any = { ...snap, helper: { usage_mode: MODE({ ...day, colour: 'AMBER' }, week) } }
  expect(text(rateBand(amber))).toMatch(/^mode 🟡 A\n/)
  expect(text(rateBand({ ...snap, helper: { usage_mode: MODE({ ...day, colour: 'GREEN' }, week) } } as any))).toMatch(/^mode 🟢 G\n/)
})

test('usage mode: the traffic-light dot counts as 2 columns, so the MODE row and the band cell keep their width', () => {
  const day = { used: 50, p: 5, cell: 5, fill: 5, colour: 'AMBER', runout_h: 1.5 }
  const snap: any = { ...usageSnap(9000, 50), helper: { usage_mode: MODE(day) } }
  const cell = text(rateBand(snap)).match(/mode (\S+) A\n/)![1]!
  expect(cell).toBe('🟡')
  expect(displayWidth('mode 🟡 A')).toBe(displayWidth('mode xx A'))
  expect(charWidth(0x1f7e2)).toBe(2)
  expect(charWidth(0x1f7e1)).toBe(2)
  expect(charWidth(0x1f534)).toBe(2)
})

test('usage mode: parseHelper keeps a well-formed usage_mode, clamps the marker and drops hostile values', () => {
  const base = { branch: 'main', task_id: '' }
  const parse = (um: unknown) => parseHelper(JSON.stringify({ ...base, usage_mode: um }))!.usage_mode
  expect(parse({ mode: 'AMBER', windows: [{ label: 'DAY', known: true, used: 40, p: 12, fill: 4, colour: 'AMBER', runout_h: 2 }, { label: 'EVIL', known: true, used: 1, p: 1, fill: 1, colour: 'GREEN' }] }))
    .toEqual({ mode: 'AMBER', windows: [{ label: 'DAY', known: true, used: 40, p: 10, cell: 10, fill: 4, colour: 'AMBER', runout_h: 2 }] })
  expect(parse({ mode: 'PURPLE', windows: [] })).toBeUndefined()
  expect(parse('x')).toBeUndefined()
})

test('details: DAY and WEEK are their own rows of SESSION, aligned, narrowing from the space beside the label; no history note', () => {
  const snap = { ...usageSnap(3660, 30, lv([0])), ...weekSnap(HALF_WEEK, 30), ctxLeft: 64 }
  const usage = (cols: number) => detailRows(fullSnap(snap) as any, NOCI, cols, RATE_NOW).map(r => r.map(g => g.text).join('')).filter(l => /^.{10}(DAY |WEEK )/.test(l))
  const [day, week] = usage(400)
  expect(day).toMatch(/^ {10}DAY {2}▁▃··· {3}│ ███░░░░░░\$ {2}30% │ reset (\d{4}-\d\d-\d\d )?\d\d:\d\d \S+$/)
  expect(week).toMatch(/^ {10}WEEK ···▃··· │ ███░░░░░░\$ {2}30% │ reset \d{4}-\d\d-\d\d \d\d:\d\d \S+$/)
  expect([day!.indexOf('│'), day!.indexOf('$') - day!.indexOf('│') > 0, day!.indexOf('reset')]).toEqual([week!.indexOf('│'), true, week!.indexOf('reset')])
  // the strip holds down to the week line plus the 10-column label and the band's 2 columns; one less and both lose it
  const fit = week!.length + 2
  expect(usage(fit)[1]).toMatch(/WEEK ···▃/)
  expect(usage(fit - 1).map(l => l.slice(10, 16))).toEqual(['DAY  █', 'WEEK █'])
  const all = detailR(snap).join('\n')
  expect(all).not.toMatch(/history since|no history/)
  expect(sect(detailR(snap), 'SESSION')).toMatch(/CONTEXT ▓▓▓▓▓▓░░░░ +64%/)
  // alone in SESSION, the first usage line carries the section label
  expect(detailR({ ...usageSnap(3660, 30), ctxLeft: null, helper: null }).map(l => l.slice(0, 15))).toEqual(['SESSION   DAY  ', '          WEEK '])
})

test('usageStrip over 7 days: 7 cells of 1 day, unaligned window start, gaps, the current cell from the live reading', () => {
  const resets = RATE_NOW / 1000 + HALF_WEEK - 1234 // 3.5 days and 20 minutes in: the current cell is 3 of 7
  const start = resets - WEEK_SEC
  const cell = (i: number, u: number, off = 0) => ({ t: start + 86400 * i + off, u })
  const strip = (samples: Array<{ t: number; u: number }>, used: number) => usageStrip(samples, used, resets, RATE_NOW, WEEK_SEC)
  expect(strip([], 30)).toBe('···▃···')
  expect(strip([cell(0, 0), cell(1, 12.5), cell(2, 100), cell(4, 99)], 50)).toBe('▁▂█▅···')
  expect(strip([cell(0, 40, -1800)], 10).startsWith('▄')).toBe(true) // the hourly slot straddles the window start
  expect(strip([cell(0, 40, -7200)], 10).startsWith('·')).toBe(true) // an older window's sample
  // the hourly log is finer than the cell: the last sample of a day is the cell, whatever order they come in
  const hourly = Array.from({ length: 24 }, (_, h) => cell(0, h * 4, 3600 * h)) // 0 .. 92
  expect(strip(hourly, 10).startsWith('█')).toBe(true) // 92 / 12.5 is 7.36
  expect(strip([...hourly].reverse(), 10).startsWith('█')).toBe(true)
  expect(strip([...hourly, cell(1, 20)], 10).startsWith('█▂')).toBe(true) // the next day is the next cell
})

test('formatResetClock: local clock time with the timezone abbreviation, ISO date when not today', () => {
  const at = Date.UTC(2027, 0, 15, 19, 55) / 1000 // 13:55 in Chicago (CST), 20:55 in Paris, 03:55 next day in Shanghai
  const now = Date.UTC(2027, 0, 15, 10, 0)
  expect(formatResetClock(at, now, 'America/Chicago')).toBe('13:55 CST')
  expect(formatResetClock(at, now, 'Asia/Shanghai')).toBe('2027-01-16 03:55 CST')
  expect(formatResetClock(at, now, 'UTC')).toBe('19:55 UTC')
  expect(formatResetClock(at, now, 'Europe/Paris')).toMatch(/^20:55 (CET|GMT\+1)$/)
  expect(formatResetClock(at, now, 'Asia/Tokyo')).toBe('2027-01-16 04:55 JST')
  expect(formatResetClock(Date.UTC(2026, 11, 17, 11, 0) / 1000, Date.UTC(2026, 11, 11, 3, 0), 'Asia/Shanghai')).toBe('2026-12-17 19:00 CST') // the owner's example
  expect(formatResetClock(NaN, now, 'UTC')).toBeNull()
})

const inSec = (sec: number) => RATE_NOW / 1000 + sec

test('rateWindows: a missing percent leaves that window unknown; a reset time already past does too', () => {
  const w = (over: object) => rateWindows({ ...EMPTY, ...over } as any, RATE_NOW).map(x => x.label + (x.unknown ? '?' : ''))
  expect(w({ rateUsed: 20, rateResetsAt: inSec(3600), rate7Used: 30, rate7ResetsAt: inSec(86400) })).toEqual(['5h', '7d'])
  expect(w({ rateUsed: 20, rateResetsAt: inSec(3600) })).toEqual(['5h', '7d?']) // the engine sent no 7-day window
  expect(w({ rate7Used: 30, rate7ResetsAt: inSec(86400) })).toEqual(['5h?', '7d'])
  expect(w({})).toEqual([]) // API-key login: nothing, no error
  expect(w({ rateUsed: 20, rateResetsAt: inSec(-1), rate7Used: 30, rate7ResetsAt: inSec(86400) })).toEqual(['5h?', '7d']) // 5h reset time passed: unknown, kept
  expect(w({ rateUsed: 20, rate7Used: 30 })).toEqual(['5h', '7d']) // percent without a reset time still shows
})

test('details: the CONTEXT row `│` sits under the `│` after the percent of the DAY and WEEK rows (T20261220-343956)', async () => {
  const lines = detail(fullSnap({ rateUsed: 30, ctxLeft: 64, rateResetsAt: Math.floor(DETAIL_NOW / 1000) + 3 * 3600 }), 140)
  const ctx = lines.find((l) => l.includes('CONTEXT'))!
  const day = lines.find((l) => /^ +DAY /.test(l))!
  expect(ctx).toMatch(/^SESSION {3}CONTEXT [▓░]{10} {2}64% +│ you /)
  const col = (l: string, nth: number) => { let i = -1; for (let k = 0; k < nth; k++) i = l.indexOf('│', i + 1); return displayWidth(l.slice(0, i)) }
  expect(col(ctx, 1)).toBe(col(day, 2))
})

test('details: the jobs cells never list the running jobs (the band already shows them); labels are spelled out', async () => {
  const lines = detail(fullSnap({ rateUsed: 4, ctxLeft: 88 }), 400)
  expect(sect(lines, 'SESSION')).toMatch(/^CONTEXT ▓▓▓▓▓▓▓▓▓░ {2}88% +│ you .* DAY {2}4% used .*WEEK .*-- │ no reading yet$/)
  const all = lines.join('\n')
  expect(all).not.toMatch(/r70|r73|Redo HUD|Autopilot cycle|\btot\b|\bctx\b/)
  expect(jobsPart(lines)).toBe('WORKING 🔨 2 🅿️ 2 | ✓ 8/24h ▲ AVG(28d) = 5.2/day')
  // ...but the one-row band keeps its short forms
  expect(text(bandRows(fullSnap({ rateUsed: 4 }) as any, { ...NOCI, fields: [...CI.fields, 'rate'] }, 200))).toContain('ctx 64% ▓▓▓▓▓▓░░░░ │ WORKING (2)')
})

test('formatIn: under a minute, minutes, hours with minutes, days; due or past is now', async () => {
  const at = 1_000_000
  const inn = (secs: number) => formatIn(at, (at - secs) * 1000)
  expect([inn(30), inn(60), inn(720), inn(3599), inn(3600), inn(3900), inn(86400 * 2)]).toEqual(['in <1m', 'in 1m', 'in 12m', 'in 59m', 'in 1h', 'in 1h 5m', 'in 2d'])
  expect([inn(0), inn(-5)]).toEqual(['now', 'now'])
})

test('details: AP line carries no next-loop clock or countdown, whatever the wake time (owner decision d191)', async () => {
  // Local-time construction: the same clock reading in every timezone, never "yesterday".
  const now = new Date(2026, 9, 28, 12, 0, 0).getTime()
  const wake = Math.floor(now / 1000) + 12 * 60
  const apLine = (over: object, cols = 400) => apPart(detailRows(withHelper({ autopilot: { ...AP, ...over }, ci: null }) as any, DEFAULTS, cols, now).map(r => r.map(x => x.text).join('')))
  expect(apLine({ next_wake_at: wake })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(apLine({ next_wake_at: wake + 86400 })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(apLine({ next_wake_at: Math.floor(now / 1000) - 5 })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(apLine({ next_wake_at: 0 })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(apLine({ next_wake_at: wake, status: 'paused', prefix: '[p]' })).toBe('AP ⏸ paused 2/6h 3 loops ✓ 2 merged')
  // a running cycle says `running` (or `N cycles running` with parallel cycles); the ledger job numbers are never shown
  const led = (rows: object[]) => ({ ledger: { running: rows, lifetime_jobs: 600, parked: [], next_job: 700, updated_at: '' } })
  const apWith = (rows: object[], over: object) => apPart(detailRows(withHelper({ autopilot: { ...AP, ...over }, ci: null, ...led(rows) }) as any, DEFAULTS, 400, now).map(r => r.map(x => x.text).join('')))
  const busy = { next_wake_at: wake, busy: true, current_task: 'T20261028-151063' }
  const rows = [{ job: 590, title: 'other', flags: '' }, { job: 596, title: 'autopilot cycle', flags: 'autopilot' }, { job: 599, title: 'x', flags: 'detached' }]
  expect(apWith(rows, busy)).toBe('AP on 2/6h 3 loops ✓ 2 merged │ running')
  expect(apWith(rows, { ...busy, next_wake_at: Math.floor(now / 1000) - 5 })).toMatch(/│ running$/)
  expect(apWith(rows, { ...busy, current_task: '' })).toMatch(/│ running$/)
  expect(apWith(rows, { ...busy, busy_slots: 2 })).toBe('AP on 2/6h 3 loops ✓ 2 merged │ 2 cycles running')
  expect(apWith(rows, { ...busy, busy_slots: 1 })).toBe('AP on 2/6h 3 loops ✓ 2 merged │ running')
  expect(apWith(rows, busy)).not.toMatch(/r\d/)
  expect(apWith([{ job: 599, title: 'x', flags: 'detached' }], busy)).toBe('AP on 2/6h 3 loops ✓ 2 merged │ running')
  expect(apWith([], busy)).toMatch(/│ running$/)
  expect(apWith(rows, { next_wake_at: wake })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(apWith(rows, { next_wake_at: Math.floor(now / 1000) - 5 })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  // paused still wins over a busy mark
  expect(apLine({ next_wake_at: wake, busy: true, current_task: 'T20261028-151063', status: 'paused', prefix: '[p]' })).toBe('AP ⏸ paused 2/6h 3 loops ✓ 2 merged')
  // AP off or no record: no schedule
  expect(detailRows(withHelper({ autopilot: null }) as any, DEFAULTS, 140, now).map(r => r.map(x => x.text).join('')).join('\n')).not.toContain('next')
  // narrow: the row wraps, nothing about the next loop appears
  expect(squash(apLine({ next_wake_at: wake }, 52))).toBe(squash('AP on 2/6h 3 loops ✓ 2 merged'))
})

test('parseHelper: autopilot busy is a boolean and current_task a string, false and empty when missing', async () => {
  const ap = (o: object) => parseHelper(JSON.stringify({ ...JSON.parse(HELPER), autopilot: { status: 'on', prefix: '[r]', ...o } }))!.autopilot!
  expect([ap({ busy: true, current_task: 'T20261028-151063' }).busy, ap({ busy: true, current_task: 'T20261028-151063' }).current_task]).toEqual([true, 'T20261028-151063'])
  expect([ap({}).busy, ap({}).current_task, ap({ busy: 'yes' }).busy]).toEqual([false, '', false])
})

test('parseHelper: autopilot next_wake_at is a number, 0 when missing or not a number', async () => {
  const ap = (v: unknown) => parseHelper(JSON.stringify({ ...JSON.parse(HELPER), autopilot: { status: 'on', prefix: '[r]', next_wake_at: v } }))!.autopilot!.next_wake_at
  expect([ap(1790000000), ap('x'), ap(undefined)]).toEqual([1790000000, 0, 0])
})

test('details: an empty snapshot has no lines; a stale helper keeps its tag', async () => {
  expect(detailRows(EMPTY, DEFAULTS, 140, DETAIL_NOW)).toEqual([])
  expect(detail({ ...EMPTY, stale: true }, 140, DEFAULTS)).toEqual(['CLONE     stale'])
})

const fillWidth = (segs: { text: string }[]) => segs.reduce((n, s) => n + displayWidth(s.text), 0)

test('fillColor and fill are retired keys: never read, never in the defaults, and a file that has them gives the same config', async () => {
  expect('fillColor' in DEFAULTS).toBe(false)
  expect('fill' in DEFAULTS).toBe(false)
  expect(parseConfigText('{"fill": false, "fillColor": "blue"}')).toEqual({})
  expect(mergeConfig(parseConfigText('{"fillColor": "#ABCDEF"}'), {})).toEqual(DEFAULTS)
})

test('fill: displayWidth counts ASCII 1, CJK and emoji 2, marks and joiners 0', async () => {
  expect(displayWidth('abc')).toBe(3)
  expect(displayWidth('')).toBe(0)
  expect(displayWidth('你好')).toBe(4)
  expect(displayWidth('ab你')).toBe(4)
  expect(displayWidth('🚀')).toBe(2)
  expect(displayWidth('⚠\ufe0f')).toBe(2)
  expect(displayWidth('✓ ok')).toBe(4)
  expect(displayWidth('e\u0301')).toBe(1)
  expect(displayWidth('a\u200db')).toBe(2)
  expect(charWidth(0x41)).toBe(1)
  expect([charWidth(0x1f17f), charWidth(0x1f17f), charWidth(0x1f528), charWidth(0x1f528), charWidth(0xfe0f), charWidth(0xfe0f)]).toEqual([1, 1, 2, 2, 0, 0]) // the second call is the memoised one
})

test('fill: ANSI codes are stripped before measuring', async () => {
  const colored = '\u001b[31mred\u001b[0m \u001b[1;38;5;196m你\u001b[0m'
  expect(stripAnsi(colored)).toBe('red 你')
  expect(displayWidth(colored)).toBe(6)
})

test('fill: truncateDisplay cuts to the width with an ellipsis and never splits a wide character', async () => {
  expect(truncateDisplay('hello', 10)).toBe('hello')
  expect(truncateDisplay('hello world', 6)).toBe('hello…')
  expect(truncateDisplay('你好世界', 5)).toBe('你好…')
  expect(displayWidth(truncateDisplay('你好世界', 4))).toBeLessThanOrEqual(4)
  expect(truncateDisplay('abc', 0)).toBe('')
})

test('fill: overflow is cut with an ellipsis and never exceeds the width', async () => {
  const long = [{ text: 'owner/some-very-long-repo-name @ ', bold: true }, { text: 'a-very-long-branch-name-here-' }, { text: '任务标题'.repeat(10), color: 'error' }]
  for (const w of [40, 45, 61]) {
    const row = fitSegs(long, w)
    expect(fillWidth(row)).toBeLessThanOrEqual(w)
    expect(row.map(s => s.text).join('')).toContain('…')
  }
  expect(fitSegs([{ text: 'abcdef' }], 4)).toEqual([{ text: 'abc…' }])
  const fits = [{ text: 'ok' }]
  expect(fitSegs(fits, 10)).toBe(fits)
  // A segment exactly one column over the room must still be cut (no max+1 row).
  const edge = fitSegs([{ text: 'ab' }, { text: 'cde' }, { text: 'x' }], 5)
  expect(fillWidth(edge)).toBeLessThanOrEqual(5)
  expect(edge.map(s => s.text).join('')).toBe('abcd…')
  for (let max = 1; max < 12; max++) expect(fillWidth(fitSegs([{ text: '任务a' }, { text: '标题🚀b' }, { text: 'xyz' }], max))).toBeLessThanOrEqual(max)
  expect(truncateDisplay('你好世界', 4)).toBe('你…')
  for (let max = 1; max < 12; max++) {
    expect(fillWidth(fitSegs([{ text: '⚠\ufe0f'.repeat(4) }], max))).toBeLessThanOrEqual(max)
    expect(displayWidth(truncateDisplay('⚠\ufe0fab⚠\ufe0f'.repeat(3), max))).toBeLessThanOrEqual(max)
  }
})

const PLUGIN_NEW = { installed: '5.0.0', latest: '5.1.0' }
const verSnap = (plugin: object | null, over = {}) => ({ ...withHelper({ plugin }), ...over })

test('version: config defaults to on, `version: false` turns it off, other types are ignored', async () => {
  expect(DEFAULTS.version).toBe(true)
  expect(mergeConfig(parseConfigText('{"version": false}'), {}).version).toBe(false)
  expect(mergeConfig(parseConfigText('{"version": "no"}'), {}).version).toBe(true)
  expect(mergeConfig(parseConfigText('{"version": false}'), parseConfigText('{"version": true}')).version).toBe(true)
})

test('version: isNewer is numeric semver, strict, and rejects junk', async () => {
  expect(isNewer('5.10.0', '5.9.0')).toBe(true)
  expect(isNewer('10.0.0', '9.9.9')).toBe(true)
  expect(isNewer('5.0.0', '5.0.0')).toBe(false)
  expect(isNewer('5.9.0', '5.10.0')).toBe(false)
  expect(isNewer('5.0.0', '5.0.0-rc.1')).toBe(true)
  expect(isNewer('5.0.0-rc.1', '5.0.0')).toBe(false)
  expect(isNewer('x', '5.0.0')).toBe(false)
  expect(isNewer('5.0.0', '')).toBe(false)
})

test('version: parseHelper keeps only valid versions (latest is kept whatever its relation to installed)', async () => {
  const h = (plugin: unknown) => parseHelper(JSON.stringify({ ...BASE, plugin }))?.plugin
  expect(h(PLUGIN_NEW)).toEqual(PLUGIN_NEW)
  expect(h({ installed: '5.0.0', latest: null })).toEqual({ installed: '5.0.0', latest: null })
  expect(h({ installed: '5.1.0', latest: '5.0.0' })).toEqual({ installed: '5.1.0', latest: '5.0.0' })
  expect(h({ installed: '5.0.0', latest: '5.0.0' })).toEqual({ installed: '5.0.0', latest: '5.0.0' })
  expect(h({ installed: '5.0.0', latest: '9.0.0; ls' })).toEqual({ installed: '5.0.0', latest: null })
  expect(h({ installed: 'junk', latest: '9.0.0' })).toBeNull()
  expect(h(null)).toBeNull()
  expect(h('5.0.0')).toBeNull()
  expect(parseHelper(HELPER)?.plugin).toBeNull()
})

test('version: the band shows `ccxp X (latest)`, `ccxp X (Y available)`, or `ccxp X` when latest is unknown, last in the row', async () => {
  const cfg = { ...DEFAULTS }
  const plain = text(bandRows(verSnap({ installed: '5.0.0', latest: null }), cfg, 160))
  expect(plain.endsWith('ccxp 5.0.0')).toBe(true)
  expect(plain).not.toContain('latest')
  const rows = bandRows(verSnap(PLUGIN_NEW), cfg, 160)
  expect(text(rows).endsWith('ccxp 5.0.0 (5.1.0 available)')).toBe(true)
  // The new number stands out (colour), the rest is dim.
  const seg = rows[0].find(s => s.text === '5.1.0')
  expect(seg?.color).toBe('suggestion')
  expect(rows[0].find(s => s.text.startsWith('ccxp 5.0.0'))?.dim).toBe(true)
  // Same version as the latest release: `(latest)` in the success colour.
  const cur = bandRows(verSnap({ installed: '5.1.0', latest: '5.1.0' }), cfg, 160)
  expect(text(cur).endsWith('ccxp 5.1.0 (latest)')).toBe(true)
  expect(cur[0].find(s => s.text === '(latest)')?.color).toBe('success')
  // Installed newer than latest (dev/prerelease): plain, never "latest".
  for (const p of [{ installed: '5.2.0', latest: '5.1.0' }, { installed: '5.1.0-rc.1', latest: '5.0.0' }]) {
    const t = text(bandRows(verSnap(p), cfg, 160))
    expect(t.endsWith(`ccxp ${p.installed}`)).toBe(true)
    expect(t).not.toContain('latest')
  }
})

test('version: versionState classifies latest / available / unknown', async () => {
  expect(versionState({ installed: '5.1.1', latest: '5.1.1' })).toBe('latest')
  expect(versionState({ installed: '5.1.1', latest: '5.2.0' })).toBe('available')
  expect(versionState({ installed: '5.1.1-rc.1', latest: '5.1.1' })).toBe('available')
  expect(versionState({ installed: '5.1.1', latest: null })).toBe('unknown')
  expect(versionState({ installed: '5.2.0', latest: '5.1.1' })).toBe('unknown')
})

test('version: narrow forms are `ccxp X ✓` for latest and `ccxp ↑Y`, `↑Y` for an update', async () => {
  const cur = { installed: '5.1.0', latest: '5.1.0' }
  const widths = (p: object) => {
    const out = new Set<string>()
    for (let c = 20; c <= 140; c++) {
      const t = text(bandRows(verSnap(p), { ...DEFAULTS, fields: ['jobs'] }, c))
      const m = t.match(/(ccxp [^ ]+ \(latest\)|ccxp 5\.1\.0 ✓|ccxp 5\.1\.0 \(5\.2\.0 available\)|ccxp ↑5\.2\.0|↑5\.2\.0)$/)
      if (m) out.add(m[1])
    }
    return out
  }
  const a = widths(cur)
  expect(a.has('ccxp 5.1.0 (latest)')).toBe(true)
  expect(a.has('ccxp 5.1.0 ✓')).toBe(true)
  const b = widths({ installed: '5.1.0', latest: '5.2.0' })
  expect(b.has('ccxp 5.1.0 (5.2.0 available)')).toBe(true)
  expect(b.has('ccxp ↑5.2.0')).toBe(true)
  expect(b.has('↑5.2.0')).toBe(true)
})

test('version: `version: false`, no plugin data, or no helper draws nothing', async () => {
  expect(text(bandRows(verSnap(PLUGIN_NEW), { ...DEFAULTS, version: false }, 140))).not.toContain('ccxp')
  expect(text(bandRows(verSnap(null), DEFAULTS, 140))).not.toContain('ccxp')
  expect(text(bandRows({ ...EMPTY, helper: null }, DEFAULTS, 140))).not.toContain('ccxp')
})

test('version: in AP mode it shows too; narrow rows shrink it, the update outlives the plain version, nothing exceeds the width', async () => {
  expect(text(bandRows({ ...snapAp(), helper: { ...parseHelper(HELPER_AP)!, plugin: PLUGIN_NEW } }, DEFAULTS, 160))).toContain('ccxp 5.0.0 (5.1.0 available)')
  for (const cols of [40, 60, 80, 100, 120]) {
    for (const plugin of [PLUGIN_NEW, { installed: '5.0.0', latest: null }, { installed: '5.0.0', latest: '5.0.0' }]) {
      const row = bandRows(verSnap(plugin), NOCI, cols)
      expect(text(row).length).toBeLessThanOrEqual(Math.max(20, cols - 2))
    }
  }
  // Squeezed: the plain version is dropped before CI, the update arrow survives longer.
  const plainRow = text(bandRows(verSnap({ installed: '5.0.0', latest: null }), NOCI, 70))
  expect(plainRow).not.toContain('ccxp')
  const upd = text(bandRows(verSnap(PLUGIN_NEW), NOCI, 100))
  expect(upd).toMatch(/↑|available/)
})

test('version: /hud details shows it in the RELEASE section (and `you` in SESSION)', async () => {
  const lines = detailRows(verSnap(PLUGIN_NEW), DEFAULTS, 160).map(r => r.map(s => s.text).join(''))
  expect(sect(lines, 'RELEASE')).toContain('ccxp 5.0.0 (5.1.0 available)')
  expect(sect(lines, 'SESSION')).toContain('you ')
  expect(lines.findIndex(l => l.startsWith('RELEASE '))).toBeGreaterThan(lines.findIndex(l => l.startsWith('SESSION ')))
  expect(lines.findIndex(l => l.startsWith('RELEASE '))).toBeGreaterThan(lines.findIndex(l => l.startsWith('CLONE ')))
  const off = detailRows(verSnap(PLUGIN_NEW), { ...DEFAULTS, version: false }, 120).map(r => r.map(s => s.text).join(''))
  expect(off.join('\n')).not.toContain('ccxp')
})

test('details: the LEDGER row shows the absolute ledger.md path, bare (no ~), and only when the helper reports one', async () => {
  const md = '/var/profile/ccxp-sessions/ccxp-skills/ledger.md'
  const led = (extra = {}) => ({ running: [], lifetime_jobs: 1, parked: [], next_job: 2, updated_at: '', ...extra })
  const lines = detail(withHelper({ ledger: led({ md }) }), 160)
  expect(sect(lines, 'LEDGER')).toBe(md)
  expect(sect(lines, 'LEDGER')).not.toContain('~')
  expect(lines.findIndex(l => l.startsWith('LEDGER '))).toBeGreaterThan(lines.findIndex(l => l.startsWith('WORK ')))
  expect(detail(withHelper({ ledger: led() }), 160).join('\n')).not.toContain('LEDGER')
  expect(parseHelper(JSON.stringify({ ...BASE, ledger: led({ md }) }))?.ledger?.md).toBe(md)
  expect(parseHelper(JSON.stringify({ ...BASE, ledger: led({ md: '~/x/ledger.md' }) }))?.ledger?.md).toBeUndefined()
  expect(detail(withHelper({ ledger: null }), 160).join('\n')).not.toContain('LEDGER')
})

const PLUGIN_LATEST = { installed: '5.2.0', latest: '5.2.0' }
const lastLine = (snap: object, cfg = DEFAULTS, cols = 160) => sect(detailRows(snap as any, cfg, cols, DETAIL_NOW).map(r => r.map(x => x.text).join('')), 'RELEASE')

test('version: details show the GitHub URL first, then (latest) or (X available); the manifest URL wins over the fallback', async () => {
  expect(lastLine(verSnap(PLUGIN_LATEST))).toBe('https://github.com/xinzweb/ccxp-skills │ ccxp 5.2.0 (latest)')
  expect(lastLine(verSnap({ installed: '5.2.0', latest: '5.2.1' }))).toBe('https://github.com/xinzweb/ccxp-skills │ ccxp 5.2.0 (5.2.1 available)')
  expect(lastLine(verSnap({ ...PLUGIN_LATEST, url: 'https://github.com/Acme/fork' }))).toMatch(/^https:\/\/github\.com\/Acme\/fork │ ccxp 5\.2\.0 \(latest\)$/)
  // latest unknown: still the link and the installed version
  expect(lastLine(verSnap({ installed: '5.2.0', latest: null }))).toBe('https://github.com/xinzweb/ccxp-skills │ ccxp 5.2.0')
})

test('version: details show only the NUMBER of commits after the installed release (never subjects); the band never does', async () => {
  const u = { count: 5 }
  expect(lastLine(verSnap({ ...PLUGIN_LATEST, unreleased: u }), DEFAULTS, 220)).toMatch(/ccxp-skills │ ccxp 5\.2\.0 \(latest\) │ 5 unreleased$/)
  expect(lastLine(verSnap({ ...PLUGIN_LATEST, unreleased: { count: 1 } }), DEFAULTS, 220)).toMatch(/ │ 1 unreleased$/)
  // silent without data
  expect(lastLine(verSnap(PLUGIN_LATEST))).not.toContain('unreleased')
  expect(text(bandRows(verSnap({ ...PLUGIN_LATEST, unreleased: u }) as any, DEFAULTS, 220))).not.toContain('unreleased')
})

test('version: parseHelper keeps only a positive count of the unreleased commits and drops any subjects', async () => {
  const h = (unreleased: unknown) => parseHelper(JSON.stringify({ ...BASE, plugin: { ...PLUGIN_LATEST, unreleased } }))?.plugin?.unreleased
  expect(h({ count: 2, subjects: ['a', 'b'] })).toEqual({ count: 2 })
  expect(h({ count: 0 })).toBeUndefined()
  expect(h({ count: 'x' })).toBeUndefined()
  expect(h(['a'])).toBeUndefined()
  expect(h(null)).toBeUndefined()
})

test('version: the link is plain text (no escape bytes) and the band stays compact (no URL)', async () => {
  const lines = text(detailRows(verSnap(PLUGIN_LATEST) as any, DEFAULTS, 160, DETAIL_NOW))
  expect(lines).not.toContain('\u001b')
  expect(text(bandRows(verSnap(PLUGIN_LATEST), DEFAULTS, 160))).not.toContain('github.com')
  expect(text(bandRows(verSnap(PLUGIN_LATEST), DEFAULTS, 160))).toContain('ccxp 5.2.0 (latest)')
})

test('version: narrow details wrap the RELEASE row (the link is never dropped and nothing is cut)', async () => {
  const wide = squash(lastLine(verSnap({ ...PLUGIN_LATEST, unreleased: { count: 3 } }), DEFAULTS, 400))
  for (const cols of [160, 90, 70, 50, 40, 30, 22]) {
    const rows = detailRows(verSnap({ ...PLUGIN_LATEST, unreleased: { count: 3 } }) as any, DEFAULTS, cols, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
    expect(squash(sect(rows, 'RELEASE')), `at ${cols} columns`).toBe(wide)
    expect(rows.join('\n')).not.toContain('…')
    for (const l of rows) expect(displayWidth(l)).toBeLessThanOrEqual(Math.max(20, cols - 2))
  }
  expect(wide).toContain('github.com/xinzweb/ccxp-skills')
  expect(wide).toContain('3unreleased')
})

test('version: details with `version: false` or no plugin data show neither label nor link', async () => {
  expect(text(detailRows(verSnap(PLUGIN_LATEST) as any, { ...DEFAULTS, version: false }, 160, DETAIL_NOW))).not.toContain('github.com')
  expect(text(detailRows(verSnap(null) as any, DEFAULTS, 160, DETAIL_NOW))).not.toContain('github.com')
})

test('version: parseHelper keeps only a plain github.com/<owner>/<repo> url', async () => {
  const h = (url: unknown) => parseHelper(JSON.stringify({ ...BASE, plugin: { installed: '5.2.0', latest: '5.2.0', url } }))?.plugin
  expect(h('https://github.com/Acme/w')?.url).toBe('https://github.com/Acme/w')
  for (const bad of ['http://github.com/a/b', 'https://evil.example/a/b', 'https://github.com/a/b/c', 'https://github.com/./..', 'https://github.com/a/b\u001b]8;;x', 'javascript:alert(1)', 42, null]) {
    expect(h(bad)).toEqual({ installed: '5.2.0', latest: '5.2.0' })
  }
})

const BLOB = 'https://github.com/Synx-Data-Labs/synxdb-build-pipeline/blob/main/.github/workflows/nightly-orchestrator.yml'
const ACTIONS = 'https://github.com/Synx-Data-Labs/synxdb-build-pipeline/actions/workflows/nightly-orchestrator.yml'
const REPO = 'Synx-Data-Labs/synxdb-build-pipeline'

test('ciFromAnswer: blob, tree, raw and actions URLs name the workflow; query branch is kept', () => {
  const wf = 'nightly-orchestrator.yml'
  expect(ciFromAnswer(BLOB)).toEqual({ ok: true, ci: { workflow: wf, repo: REPO, branch: 'main' } })
  expect(ciFromAnswer(BLOB.replace('/blob/', '/tree/'))).toEqual({ ok: true, ci: { workflow: wf, repo: REPO, branch: 'main' } })
  expect(ciFromAnswer(BLOB.replace('/blob/', '/raw/'))).toEqual({ ok: true, ci: { workflow: wf, repo: REPO, branch: 'main' } })
  expect(ciFromAnswer(BLOB.replace('/main/', '/release/4.8/') + '#L10')).toEqual({ ok: true, ci: { workflow: wf, repo: REPO, branch: 'release/4.8' } })
  expect(ciFromAnswer(ACTIONS)).toEqual({ ok: true, ci: { workflow: wf, repo: REPO } })
  expect(ciFromAnswer(ACTIONS + '?query=branch%3Amain')).toEqual({ ok: true, ci: { workflow: wf, repo: REPO, branch: 'main' } })
  expect(ciFromAnswer(ACTIONS + '?query=event%3Aschedule+branch%3Adev')).toEqual({ ok: true, ci: { workflow: wf, repo: REPO, branch: 'dev' } })
  expect(ciFromAnswer(ACTIONS.replace('https://', ''))).toEqual({ ok: true, ci: { workflow: wf, repo: REPO } })
})

test('ciFromAnswer: surrounding quotes, backticks, angle brackets, whitespace and newlines are tolerated', () => {
  for (const u of [BLOB, ACTIONS]) {
    const want = ciFromAnswer(u)
    expect(want.ok).toBe(true)
    for (const w of [`"${u}"`, `'${u}'`, `\`${u}\``, `<${u}>`, `  ${u}\n`, `\n"${u}"\n`, `\u201c${u}\u201d`, `"'${u}'"`, `${u} `, `${u}\nsomething else`, `(${u})`]) {
      expect(ciFromAnswer(w)).toEqual(want)
    }
  }
  expect(ciFromAnswer('"nightly.yml"')).toEqual({ ok: true, ci: { workflow: 'nightly.yml' } })
  expect(ciFromAnswer('"none"')).toEqual({ ok: true, ci: null })
})

test('ciFromAnswer / cleanAnswer: non-string answers are coerced, never thrown', () => {
  expect(ciFromAnswer(undefined)).toEqual({ ok: true, ci: null })
  expect(ciFromAnswer(null)).toEqual({ ok: true, ci: null })
  expect(ciFromAnswer({ answer: ACTIONS })).toEqual(ciFromAnswer(ACTIONS))
  expect(ciFromAnswer({ text: ` "${BLOB}" ` })).toEqual(ciFromAnswer(BLOB))
  expect(ciFromAnswer([ACTIONS])).toEqual(ciFromAnswer(ACTIONS))
  expect(ciFromAnswer({ weird: 1 })).toEqual({ ok: true, ci: null })
  expect(ciFromAnswer(42)).toEqual({ ok: true, ci: { workflow: '42' } })
  expect(cleanAnswer(`  "x"\n`)).toBe('x')
  expect(cleanAnswer(7)).toBe('7')
})

test('ciFromAnswer: non-workflow URLs are still refused with a reason', () => {
  expect(ciFromAnswer('https://github.com/a/b/actions/runs/9').ok).toBe(false)
  expect(ciFromAnswer('https://example.com/a/b/actions/workflows/x.yml').ok).toBe(false)
  expect(ciFromAnswer('https://github.com/a/b/blob/main/README.md').ok).toBe(false)
})

// --- queue breakdown (dev/TODO/queue.md) ---

const QUEUE = { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 0, apclaimed: 0, needs: 0 }
// Short names: the queue cell is dropped early on a tight row (before repo/task shrink), so the long BASE names would crowd it out.
const SHORT = { repo: 'r', branch: 'b', task_id: 'T1', task_title: 't' }

test('queue: parseHelper clamps the counts and a missing or malformed queue is null', async () => {
  expect(parseHelper(HELPER)!.queue).toBeNull()
  expect(parseHelper(JSON.stringify({ ...BASE, queue: 'x' }))!.queue).toBeNull()
  expect(parseHelper(JSON.stringify({ ...BASE, queue: { total: 5, ready: -2, blocked: 1.9, revisited: 7, decision: 4 } }))!.queue).toEqual({ total: 5, ready: 0, blocked: 1, epic: 0, claimed: 0, apclaimed: 0, needs: 0 })
})

test('chain: details show the claimed task\'s dependency chain with depth, parseHelper keeps only task ids, no chain draws nothing', async () => {
  const chain = { ids: ['T20261124-158321', 'T20261126-213289', 'T20261126-100001'], depth: 2, capped: false, cycle: false }
  const parsed = parseHelper(JSON.stringify({ ...BASE, chain: { ...chain, ids: [...chain.ids, 'rm -rf', 7] } }))!
  expect(parsed.chain).toEqual(chain)
  expect(detail(withHelper({ chain }) as any, 160).join('\n')).toContain('chain T20261124-158321 -> T20261126-213289 -> T20261126-100001 (depth 2)')
  expect(detail(withHelper({ chain: { ...chain, cycle: true } }) as any, 160).join('\n')).toContain('(depth 2, cycle)')
  expect(parseHelper(JSON.stringify({ ...BASE, chain: { ids: ['T20261124-158321'], depth: 0 } }))!.chain).toBeNull()
  expect(parseHelper(JSON.stringify(BASE))!.chain).toBeNull()
  expect(detail(withHelper({ chain: null }) as any, 160).join('\n')).not.toContain('chain ')
})

test('queue: needs-a-human count shows only above 0, as its own part, apart from waiting on deps', async () => {
  const s = withHelper({ ...SHORT, queue: { ...QUEUE, needs: 3 } })
  expect(detail(s as any, 200).join('\n')).toContain('🔗6 📚3 🙋3')
  expect(detail(withHelper({ queue: { ...QUEUE, needs: 1 } }) as any, 200).join('\n')).toContain('📚3 🙋1')
  expect(text(bandRows(s as any, NOCI, 160))).toContain('🙋3')
  expect(detail(withHelper({ queue: QUEUE }) as any, 200).join('\n')).not.toContain('🙋')
})

test('queue: the band and details use the same glyphs, claimed only when above 0, no revisited count', async () => {
  const s = withHelper({ ...SHORT, queue: QUEUE })
  expect(text(bandRows(s as any, NOCI, 140))).toContain('📋44 🟢30 🔗6 📚3')
  expect(detail(s as any, 140).join('\n')).toContain('📋 44 = 🟢30 🔗6 📚3')
  expect(detail(withHelper({ queue: { ...QUEUE, claimed: 2 } }) as any, 160).join('\n')).toContain('📚3 🔒2')
  // the auto-parked token is gone: a stray `autoparked` in an old helper answer draws nothing
  const ap = { ...QUEUE, autoparked: 2 }
  expect(detail(withHelper({ queue: ap }) as any, 160).join('\n')).not.toContain('auto-parked')
  expect(text(bandRows(withHelper({ ...SHORT, queue: ap }) as any, NOCI, 140))).not.toMatch(/\b2a\b/)
  // a count of 0 stays (dim), whatever the singular or plural
  const one = detail(withHelper({ queue: { ...QUEUE, epic: 1, blocked: 0 } }) as any, 160).join('\n')
  expect(one).toContain('🔗0 📚1')
  expect(text(bandRows(s as any, NOCI, 140))).not.toContain('🔒')
  expect(text(bandRows(s as any, NOCI, 140))).not.toContain('revisited')
  // the old words are gone from both views
  expect(detail(s as any, 140).join('\n')).not.toMatch(/decision|external|ready|epics|waiting on deps/)
})

test('queue: the autopilot\'s own claims are not in the queue cell (band or details); AUTOPILOT shows them next to the working count', async () => {
  const hd = { ...QUEUE, apclaimed: 2, claimed: 1 }
  expect(text(bandRows(withHelper({ ...SHORT, queue: hd }) as any, NOCI, 160))).toContain('📋44 🟢30 🔗6 📚3 🔒1')
  expect(text(bandRows(withHelper({ ...SHORT, queue: hd }) as any, NOCI, 160))).not.toContain('apclaimed')
  const lines = detailRows(withHelper({ autopilot: AP, queue: hd }) as any, DEFAULTS, 200, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
  expect(lines.join('\n')).toContain('📋 44 = 🟢30 🔗6 📚3 🔒1')
  expect(sect(lines, 'QUEUE')).not.toMatch(/working|apclaimed/)
  expect(sect(lines, 'AUTOPILOT')).toContain('working 0, claimed 2')
  expect(sect(lines, 'AUTOPILOT')).not.toMatch(/held|hold/)
  // the helper's count is clamped; a missing or non-numeric one is 0
  expect(parseHelper(JSON.stringify({ ...BASE, queue: { ...QUEUE, apclaimed: 4.7 } }))!.queue!.apclaimed).toBe(4)
  expect(parseHelper(JSON.stringify({ ...BASE, queue: { ...QUEUE, apclaimed: 'x' } }))!.queue!.apclaimed).toBe(0)
})

test('details AUTOPILOT: working (busy slots) and claimed (the autopilot clones claims) are shown separately; claimed above working is the warning', async () => {
  const cell = (ap: object, apclaimed?: number) => {
    const rows = detailRows(withHelper({ ci: null, autopilot: { ...AP, next_wake_at: WAKE, ...ap }, queue: { ...AP_Q, ...(apclaimed === undefined ? {} : { apclaimed }) } }) as any, NOCI, 400, DETAIL_NOW)
    return rows.flat().find(x => /^working \d+, claimed \d+$/.test(x.text))
  }
  // 7 claimed, 1 working: the stale-claim signal the cell exists for
  expect(cell({ busy: true, busy_slots: 1 }, 7)?.text).toBe('working 1, claimed 7')
  expect(cell({ busy: true, busy_slots: 1 }, 7)?.color).toBe('warning')
  // as many working as claimed: plain; more working than claimed (an interactive claim not counted): plain
  expect(cell({ busy: true, busy_slots: 3 }, 3)?.text).toBe('working 3, claimed 3')
  expect(cell({ busy: true, busy_slots: 3 }, 3)?.color).toBeUndefined()
  expect(cell({ busy: true, busy_slots: 2 }, 1)?.color).toBeUndefined()
  // nothing claimed shows no cell (the running cycles are on line 1); no `apclaimed` in an older helper answer reads as 0
  expect(cell({ busy: true, busy_slots: 2 })).toBeUndefined()
  expect(cell({})).toBeUndefined()
  expect(cell({ busy: true, busy_slots: 2 }, 0)).toBeUndefined()
  // no autopilot record (off): no cell whatever the queue says
  const off = detailRows(withHelper({ ci: null, autopilot: null, queue: { ...AP_Q, apclaimed: 4 } }) as any, NOCI, 400, DETAIL_NOW).flat()
  expect(off.find(x => /claimed \d/.test(x.text))).toBeUndefined()
})

test('queue: no queue, no cell and no line; a tight band shrinks it to ready/total before dropping it', async () => {
  expect(text(bandRows(withHelper({ queue: null }) as any, NOCI, 140))).not.toContain('queue')
  expect(detail(withHelper({ queue: null }) as any, 140).join('\n')).not.toContain('queue')
  const tight = text(bandRows(withHelper({ ...SHORT, task_title: '', queue: QUEUE, ledger: null, ci: null }) as any, NOCI, 34))
  expect(tight).toMatch(/📋(30\/44|44 🟢30)/)
})

// --- queue maxima: removed (owner decision d190, the TREND one-liner replaces them) ---

test('queue max: a helper answer that still carries `hwm` draws no maxima, in the band or in details, and parseHelper drops it', async () => {
  const q = { ...QUEUE, hwm: { lm: 61, lw: 74, tw: 83 } }
  expect((parseHelper(JSON.stringify({ ...BASE, queue: q }))!.queue as any).hwm).toBeUndefined()
  const s = withHelper({ ...SHORT, queue: q })
  expect(text(bandRows(s as any, NOCI, 160))).toContain('📋44 🟢30 🔗6 📚3')
  expect(text(bandRows(s as any, NOCI, 160))).not.toMatch(/max|last month|last week|this week/)
  expect(detail(s as any, 200).join('\n')).toContain('📋 44 = 🟢30 🔗6 📚3')
  expect(detail(s as any, 200).join('\n')).not.toMatch(/max|last month|last week|this week/)
})

// --- autopilot 24h progress and lifetime average -------------------------------------------------
const STATS = { has_history: true, approx: false, merged_24h: 8, cycles_24h: 26, avg_merged_24h: 5.2, trend: 'up' }
const apStats = (over = {}) => withHelper({ autopilot: { ...AP, stats: { ...STATS, ...over } } })

test('AP stats: parseHelper keeps a valid stats object; absent or malformed is null', async () => {
  expect(parseHelper(JSON.stringify({ ...BASE, autopilot: { ...AP, stats: STATS } }))?.autopilot?.stats).toEqual(STATS)
  expect(parseHelper(HELPER_AP)?.autopilot?.stats).toBeNull()
  expect(parseHelper(JSON.stringify({ ...BASE, autopilot: { ...AP, stats: [1] } }))?.autopilot?.stats).toBeNull()
  expect(parseHelper(JSON.stringify({ ...BASE, autopilot: { ...AP, stats: { trend: 'sideways', merged_24h: 'x' } } }))?.autopilot?.stats).toEqual({ has_history: false, approx: false, merged_24h: 0, cycles_24h: 0, avg_merged_24h: 0, trend: 'flat' })
})

test('AP stats: the wide band shows ✓ merged in 24h, the arrow right after the count, 🔁 loops and the average', async () => {
  const wide = text(bandRows(apStats(), NOCI, 200))
  expect(wide).toContain('AP 2/6h 3 loops ✓ 2 merged │ ✓ 8/24h ▲ 🔁26 AVG = 5.2/day │ ctx')
})

// The arrow: green up when the last 24 h beat the average, red down when slower, none when equal or when there is nothing to compare.
const arrowSeg = (rows: Seg[][]) => rows.flat().find(x => x.text.includes('▲') || x.text.includes('▼'))

test('AP stats: 24h above the average shows a green up arrow next to the 24h count', async () => {
  const rows = bandRows(apStats({ merged_24h: 8, avg_merged_24h: 5.2, trend: 'up' }), NOCI, 200)
  expect(arrowSeg(rows)).toMatchObject({ text: ' ▲', color: 'success' })
  expect(text(rows)).toContain('✓ 8/24h ▲ 🔁26')
})

test('AP stats: 24h below the average shows a red down arrow (the error token, not yellow)', async () => {
  const rows = bandRows(apStats({ merged_24h: 3, avg_merged_24h: 5.2, trend: 'down' }), NOCI, 200)
  expect(arrowSeg(rows)).toMatchObject({ text: ' ▼', color: 'error' })
  expect(text(rows)).toContain('✓ 3/24h ▼ 🔁26 AVG = 5.2/day')
})

test('AP stats: 24h equal to the average (flat) shows no arrow and no `=`', async () => {
  const rows = bandRows(apStats({ merged_24h: 5, avg_merged_24h: 5.0, trend: 'flat' }), NOCI, 200)
  expect(arrowSeg(rows)).toBeUndefined()
  expect(text(rows)).toContain('✓ 5/24h 🔁26 AVG = 5.0/day')
  expect(text(rows)).not.toMatch(/[▲▼]/)
})

test('AP stats: no stats object (no average / no history anywhere) shows no cell and no arrow', async () => {
  const rows = bandRows(withHelper({ autopilot: AP }), NOCI, 200)
  expect(arrowSeg(rows)).toBeUndefined()
  expect(text(rows)).not.toMatch(/24h|avg|average/)
})

test('AP stats: the arrow is a theme token plus a glyph, so NO_COLOR drops only the colour and the glyph stays in every width form', async () => {
  for (const cols of [200, 100, 90, 80, 60, 48]) {
    const rows = bandRows(apStats({ trend: 'up' }), NOCI, cols)
    const seg = arrowSeg(rows)!
    expect(['success', 'error']).toContain(seg.color)
    // What a colour-less terminal draws: the text without any colour, the glyph intact.
    expect(rows.flat().map(x => x.text).join('')).toContain('▲')
  }
  expect(arrowSeg(bandRows(apStats({ trend: 'down' }), NOCI, 48))).toMatchObject({ color: 'error' })
})

test('AP stats: with no history the 24h count still shows; `~` marks an estimate from the calendar-day counters (no arrow), none marks an exact zero', async () => {
  const noHist = { has_history: false, cycles_24h: 0, merged_24h: 0, trend: 'down' }
  const exact = text(bandRows(apStats(noHist), NOCI, 200))
  expect(exact).toContain('✓ 0/24h ▼ 🔁0 AVG = 5.2/day')
  const approx = bandRows(apStats({ ...noHist, approx: true, merged_24h: 3, cycles_24h: 4 }), NOCI, 200)
  expect(text(approx)).toContain('✓ ~3/24h 🔁4 AVG = 5.2/day')
  expect(text(bandRows(apStats({ ...noHist, approx: true, merged_24h: 9, trend: 'up' }), NOCI, 60))).toContain('✓ ~9/🔁0 AVG 5.2/d')
  // an estimate carries no arrow whatever the trend says
  expect(arrowSeg(bandRows(apStats({ ...noHist, approx: true, merged_24h: 9, trend: 'up' }), NOCI, 200))).toBeUndefined()
  expect(arrowSeg(approx)).toBeUndefined()
})

test('AP stats: the 24h merged count and the average survive 100-140 columns; the ctx bar shrinks first', async () => {
  const at = (cols: number) => text(bandRows(apStats(), NOCI, cols))
  for (const cols of [100, 110, 120, 130, 140]) {
    expect(at(cols)).toContain('✓ 8/24h')
    expect(at(cols)).toContain('AVG = 5.2/day')
  }
  expect(at(120)).toContain('✓ 8/24h ▲ 🔁26 AVG = 5.2/day')
  expect(at(100)).toContain('│ ✓ 8/24h ▲ 🔁26 AVG = 5.2/day │')
  expect(at(90)).toContain('│ ✓')
})

test('AP stats: narrow rows shrink the stats late and keep `avg` only in the narrowest forms; the row always fits', async () => {
  const at = (cols: number) => text(bandRows(apStats(), NOCI, cols))
  expect(at(80)).toContain('✓ 8▲/🔁26 AVG 5.2/d')
  expect(at(60)).toContain('✓ 8▲/🔁26 AVG 5.2/d')
  expect(at(60)).not.toContain('AVG =')
  for (const cols of [30, 50, 70, 90, 110, 140, 200]) expect(displayWidth(at(cols))).toBeLessThanOrEqual(cols)
  expect(at(48)).toContain('AP')
  expect(at(48)).toContain('✓ 8▲')
  expect(text(bandRows(apStats(), { ...NOCI, fields: ['ap'] }, 69))).toContain('✓ 8▲/🔁26 AVG 5.2/d')
})

test('AP stats: `ap` switched off hides the stats too; details show them on the AP line', async () => {
  expect(text(bandRows(apStats(), { ...NOCI, fields: ['ci'] }, 200))).not.toContain('24h')
  const line = apPart(detailRows(apStats() as any, DEFAULTS, 400).map(r => r.map(x => x.text).join('')))
  expect(line).toContain('✓ 8/24h ▲ 🔁26 AVG = 5.2/day')
})

test('AP stats: the details WORK row keeps the 24h cell in full and, when narrow, wraps it (never abbreviated, never cut)', async () => {
  const full = { ...AP, next_wake_at: NOW + 720, stats: STATS }
  const rows = (cols: number) => detailRows(withHelper({ autopilot: full }) as any, DEFAULTS, cols, NOW * 1000).map(r => r.map(x => x.text).join(''))
  const wide = squash(apPart(rows(400)))
  expect(wide).toContain(squash('✓ 8/24h ▲ 🔁26 AVG = 5.2/day'))
  for (const cols of [200, 140, 100, 80, 60, 40]) {
    expect(squash(apPart(rows(cols))), `at ${cols}`).toBe(wide)
    for (const l of rows(cols)) expect(l.length).toBeLessThanOrEqual(cols - 2)
    expect(rows(cols).join('\n')).not.toMatch(/…|24h: ✓|avg|\bnext in\b/)
  }
})

// --- CI top row: detail view, highlight, NO_COLOR ---

test('details: CI first, then the repo group with the queue on its own row, then the session group', async () => {
  const q = { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 0 }
  const lines = detail(withHelper({ ...fullSnap().helper, queue: q }), 400, CI)
  expect(lines.map(l => l.slice(0, 9).trim())).toEqual(['CI', 'CLONE', 'QUEUE', 'AUTOPILOT', 'SESSION', 'WORK', 'LEDGER'])
  expect(sect(lines, 'CI')).toBe('✓ passing (nightly, 2h ago)')
  expect(sect(lines, 'CLONE')).toContain('acme/widgets')
  expect(sect(lines, 'AUTOPILOT') + sect(lines, 'WORK')).not.toContain('📋')
  expect(sect(lines, 'QUEUE')).toBe('📋 44 = 🟢30 🔗6 📚3')
  expect(lines.filter(l => l.includes('📋')).length).toBe(1)
  expect(lines.filter(l => l.includes('CI')).length).toBe(1) // never `CI CI`
  for (let cols = 200; cols >= 22; cols--) for (const l of detail(withHelper({ ...fullSnap().helper, queue: q }), cols, CI)) expect(displayWidth(l)).toBeLessThanOrEqual(Math.max(20, cols - 2))
})

// --- details: the AP line (AP, 24h average) and the queue on its own line right after it ---

const AP_Q = { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 0 }
const QLINE = '📋 44 = 🟢30 🔗6 📚3'
const linesOf = (helper: object, cols = 240, now = DETAIL_NOW) => detailRows(withHelper({ ci: null, ...helper }) as any, DEFAULTS, cols, now).map(r => r.map(x => x.text).join(''))
const apLineOf = (helper: object, cols = 400) => apPart(linesOf(helper, cols))
const WAKE = Math.floor(DETAIL_NOW / 1000) + 720

test('details: AP on + queue data: queue (QUEUE) and AP (AUTOPILOT) are separate consecutive rows in that order, no `||`', async () => {
  const lines = linesOf({ autopilot: { ...AP, next_wake_at: WAKE, stats: STATS }, queue: AP_Q }, 400)
  expect(apPart(lines)).toMatch(/^AP on 2\/6h 3 loops ✓ 2 merged ✓ 8\/24h ▲ 🔁26 AVG = 5\.2\/day$/)
  const at = lines.findIndex(l => l.startsWith('QUEUE '))
  expect([lines[at], lines[at + 1]!.startsWith('AUTOPILOT ')]).toEqual(['QUEUE     ' + QLINE, true])
  expect(lines.join('\n')).not.toContain('||')
  expect(lines.filter(l => l.includes('📋')).length).toBe(1)
  // the queue row keeps its colours: ready is green, the other counts plain, zero counts dim
  const rows = detailRows(withHelper({ ci: null, autopilot: { ...AP, next_wake_at: WAKE }, queue: { ...AP_Q, epic: 0 } }) as any, DEFAULTS, 400, DETAIL_NOW)
  const q = rows.find(r => r[0].text.startsWith('QUEUE'))!
  expect(q.find(x => x.text === '🟢30')?.color).toBe('success')
  expect(q.find(x => x.text === '📚0')?.dim).toBe(true)
  expect(q.find(x => x.text === '🔗6')?.dim).toBe(false)
})

test('details: the QUEUE row sits right before AUTOPILOT in every AP state (due, paused, running, no stats, AP off) and is omitted without queue data', async () => {
  const due = linesOf({ autopilot: { ...AP, next_wake_at: Math.floor(DETAIL_NOW / 1000) - 5, stats: STATS }, queue: AP_Q }, 400)
  expect(apPart(due)).toBe('AP on 2/6h 3 loops ✓ 2 merged ✓ 8/24h ▲ 🔁26 AVG = 5.2/day') // two lines (status, progress), joined by sect
  expect(sections(due)['AUTOPILOT']).toEqual(['AP on 2/6h 3 loops ✓ 2 merged', '✓ 8/24h ▲ 🔁26 AVG = 5.2/day'])
  expect(sect(due, 'QUEUE')).toBe(QLINE)
  const at = (helper: object) => { const l = linesOf(helper, 400); return [apPart(l), sect(l, 'QUEUE'), l.findIndex(x => x.startsWith('AUTOPILOT ')) - l.findIndex(x => x.startsWith('QUEUE '))] }
  expect(at({ autopilot: AP, queue: AP_Q })).toEqual(['AP on 2/6h 3 loops ✓ 2 merged', QLINE, 1])
  expect(at({ autopilot: { ...AP, status: 'paused', prefix: '[p]', next_wake_at: WAKE }, queue: AP_Q })).toEqual(['AP ⏸ paused 2/6h 3 loops ✓ 2 merged', QLINE, 1])
  expect(at({ autopilot: { ...AP, busy: true, next_wake_at: WAKE }, queue: AP_Q })).toEqual(['AP on 2/6h 3 loops ✓ 2 merged │ running', QLINE, 1])
  expect(at({ autopilot: null, queue: AP_Q })).toEqual(['AP off', QLINE, 1])
  // no queue data: no queue row and no empty row
  const none = linesOf({ autopilot: { ...AP, next_wake_at: WAKE, stats: STATS } }, 400)
  expect(none.join('\n')).not.toContain('queue')
  expect(none.every(l => l.trim() !== '')).toBe(true)
  expect(apLineOf({ autopilot: null })).toBe('AP off')
  expect(detailRows(EMPTY as any, DEFAULTS, 240, DETAIL_NOW).map(r => r.map(x => x.text).join('')).join('\n')).not.toContain('queue')
})

test('details: the queue row wraps at its spaces and is never cut; the band keeps the shorter forms', async () => {
  const helper = { autopilot: { ...AP, next_wake_at: WAKE, stats: STATS }, queue: AP_Q }
  for (let cols = 240; cols >= 22; cols--) {
    const lines = linesOf(helper, cols)
    for (const l of lines) expect(displayWidth(l)).toBeLessThanOrEqual(Math.max(20, cols - 2))
    const q = sections(lines).QUEUE
    expect(q).toBeDefined()
    // wrapped at its spaces, never cut: the same words in full, so no r/h/x or `30/44` form ever appears
    expect(squash(q!.join(''))).toBe(squash(QLINE))
    expect(lines.join('\n')).not.toContain('…')
  }
  expect(sections(linesOf(helper, 70)).QUEUE).toEqual(['📋 44 = 🟢30 🔗6 📚3'])
  expect(sections(linesOf(helper, 26)).QUEUE!.length).toBeGreaterThan(1)
  // the single-line band is where the short forms live
  expect(text(bandRows(withHelper({ ...helper, ci: null }) as any, NOCI, 240))).toContain('📋44 🟢30 🔗6 📚3')
  expect(text(bandRows(withHelper({ ...helper, ci: null }) as any, NOCI, 90))).not.toContain('📋 44')
})

// --- no next-loop text (d191); beyond a grace a red stalled cell is the only schedule signal ---

const STALL_NOW = new Date(2026, 10, 2, 12, 0, 0).getTime()
const secs = (n: number) => Math.floor(STALL_NOW / 1000) + n
const stallLines = (ap: object, cols = 400) => apPart(linesOf({ autopilot: { ...AP, ...ap }, queue: AP_Q }, cols, STALL_NOW))

test('stalled: not yet due and due within the 10-minute grace show nothing (no next-loop text)', async () => {
  expect(stallLines({ next_wake_at: secs(300) })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(stallLines({ next_wake_at: secs(-1) })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(stallLines({ next_wake_at: secs(-STALL_GRACE_SEC) })).toBe('AP on 2/6h 3 loops ✓ 2 merged') // exactly the grace: still due
})

test('stalled: beyond the grace the details row shows `stalled <span>` in red, how late (minutes, hours, days), no next-loop text', async () => {
  const at = (late: number) => stallLines({ next_wake_at: secs(-late) })
  expect(at(STALL_GRACE_SEC + 1)).toBe('AP on 2/6h 3 loops ✓ 2 merged │ stalled 10m')
  expect(at(25 * 60)).toBe('AP on 2/6h 3 loops ✓ 2 merged │ stalled 25m')
  expect(at(3 * 3600 + 5 * 60)).toBe('AP on 2/6h 3 loops ✓ 2 merged │ stalled 3h 5m')
  expect(at(2 * 86400 + 16 * 3600 + 120)).toBe('AP on 2/6h 3 loops ✓ 2 merged │ stalled 2d 16h')
  expect(at(2 * 86400)).toBe('AP on 2/6h 3 loops ✓ 2 merged │ stalled 2d')
  expect(at(2 * 86400)).not.toMatch(/due$|\d\d:\d\d|\(in /)
  const rows = detailRows(withHelper({ ci: null, autopilot: { ...AP, next_wake_at: secs(-86400) } }) as any, DEFAULTS, 200, STALL_NOW)
  expect(rows.flat().find(x => x.text.startsWith('stalled'))?.color).toBe('error')
  // the queue row still follows
  expect(sect(linesOf({ autopilot: { ...AP, next_wake_at: secs(-86400) }, queue: AP_Q }, 400, STALL_NOW), 'QUEUE')).toBe(QLINE)
})

test('stalled: paused and a running cycle are unaffected by how old the stored wake time is', async () => {
  const old = secs(-3 * 86400)
  expect(stallLines({ next_wake_at: old, status: 'paused', prefix: '[p]' })).toBe('AP ⏸ paused 2/6h 3 loops ✓ 2 merged')
  expect(stallLines({ next_wake_at: old, busy: true })).toBe('AP on 2/6h 3 loops ✓ 2 merged │ running')
  expect(stallLines({ next_wake_at: 0 })).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  expect(text(bandRows(withHelper({ autopilot: { ...AP, next_wake_at: old, status: 'paused', prefix: '[p]' } }) as any, NOCI, 200, STALL_NOW))).not.toContain('stalled')
  expect(text(bandRows(withHelper({ autopilot: { ...AP, next_wake_at: old, busy: true } }) as any, NOCI, 200, STALL_NOW))).not.toContain('stalled')
})

test('stalled: a wake less than a second away shows nothing; the band drops the stalled cell after the version', async () => {
  const wake = secs(0) // wake at the whole second, `nowMs` half a second before it
  const line = apPart(linesOf({ autopilot: { ...AP, next_wake_at: wake }, queue: AP_Q }, 400, STALL_NOW - 500))
  expect(line).toBe('AP on 2/6h 3 loops ✓ 2 merged')
  // drop order on the band: ver goes before stalled, so whenever the version shows the stalled cell shows too
  const snap = withHelper({ autopilot: { ...AP, next_wake_at: secs(-2 * 86400) }, plugin: { installed: '5.2.0', latest: '5.2.0' } })
  let sawStalledAlone = false
  for (let cols = 240; cols >= 22; cols--) {
    const t = text(bandRows(snap as any, NOCI, cols, STALL_NOW))
    if (t.includes('ccxp')) expect(t).toContain('stalled 2d')
    if (t.includes('stalled 2d') && !t.includes('ccxp')) sawStalledAlone = true
  }
  expect(sawStalledAlone).toBe(true)
})

test('stalled: formatSpan and stalledFor; the single-line band shows a short red `stalled 2d` only beyond the grace', async () => {
  expect([formatSpan(59, true), formatSpan(600, true), formatSpan(3900, true), formatSpan(7200, true), formatSpan(2 * 86400 + 16 * 3600, true), formatSpan(2 * 86400 + 16 * 3600, false), formatSpan(3900, false)]).toEqual(['0m', '10m', '1h 5m', '2h', '2d 16h', '2d', '1h'])
  expect(stalledFor({ ...AP, next_wake_at: secs(-STALL_GRACE_SEC) } as any, STALL_NOW)).toBe(0)
  expect(stalledFor({ ...AP, next_wake_at: secs(-STALL_GRACE_SEC - 1) } as any, STALL_NOW)).toBe(STALL_GRACE_SEC + 1)
  const band = (ap: object, cols = 200) => bandRows(withHelper({ autopilot: { ...AP, ...ap } }) as any, NOCI, cols, STALL_NOW)
  expect(text(band({ next_wake_at: secs(-2 * 86400 - 16 * 3600) }))).toContain('AP 2/6h 3 loops ✓ 2 merged │ stalled 2d │')
  expect(band({ next_wake_at: secs(-2 * 86400) }).flat().find(x => x.text.startsWith('stalled'))).toEqual({ text: 'stalled 2d', color: 'error', bold: true })
  expect(text(band({ next_wake_at: secs(-120) }))).not.toContain('stalled')
  expect(text(band({ next_wake_at: secs(300) }))).not.toContain('stalled')
  expect(text(band({ next_wake_at: secs(-STALL_GRACE_SEC - 60) }))).toContain('stalled 11m')
  for (const cols of [200, 140, 100, 80, 60, 40, 30]) for (const r of band({ next_wake_at: secs(-86400) }, cols)) expect(r.map(x => x.text).join('').length).toBeLessThanOrEqual(Math.max(20, cols - 2))
})

test('details: a red CI cell is flagged for highlight (only the cell, not its label or the nightly beside it); a green one is not; no `ci` means no CI cell', async () => {
  const helper = { ...fullSnap().helper, nightly: { red: 1, green: 2, strip: '+-++.-+' } }
  const red = detailRows(withHelper({ ...helper, ci: { state: 'failing', at: RUN_AT } }) as any, CI, 140, DETAIL_NOW)
  const build = red.find(r => r[0].text.startsWith('CI '))!
  expect(build[0].alert).toBeFalsy() // the label
  const ciSegs = build.slice(1, build.findIndex(x => x.text.startsWith('nightly')))
  expect(ciSegs.length).toBeGreaterThan(1)
  expect(ciSegs.filter(x => x.text.trim() !== '' && x.text !== ' │ ').every(x => x.alert)).toBe(true)
  expect(build.filter(x => x.text.startsWith('nightly') || x.text.includes('green')).some(x => x.alert)).toBe(false)
  expect(red.filter(r => r !== build).some(r => r.some(x => x.alert))).toBe(false)
  expect(build.some(x => x.alert)).toBe(true)
  expect(detailRows(withHelper({ ...helper, ci: { state: 'passing', at: RUN_AT } }) as any, CI, 140, DETAIL_NOW).some(r => r.some(x => x.alert))).toBe(false)
  expect(detail(fullSnap(), 140, NOCI).join('\n')).not.toContain('CI')
})

// --- queue source (T20261104-420419, default flipped by T20261109-338243): the default branch (default) or the working tree (opt-in) ---

test('queue source: config parses {source} or a bare string; unknown means unset; a project value replaces the user value like ci', async () => {
  expect(parseConfigText('{"queue": {"source": "default-branch"}}').queue).toEqual({ source: 'default-branch' })
  expect(parseConfigText('{"queue": "Default-Branch"}').queue).toEqual({ source: 'default-branch' })
  expect(parseConfigText('{"queue": {"source": "working-tree"}}').queue).toEqual({ source: 'working-tree' })
  for (const bad of ['{"queue": {"source": "nope"}}', '{"queue": 3}', '{"queue": null}', '{"queue": {}}']) expect(parseConfigText(bad).queue).toBeUndefined()
  expect(mergeConfig({}, {}).queue).toBeUndefined()
  expect(mergeConfig(parseConfigText('{"queue": {"source": "default-branch"}}'), {}).queue).toEqual({ source: 'default-branch' })
  expect(mergeConfig(parseConfigText('{"queue": {"source": "default-branch"}}'), parseConfigText('{"queue": {"source": "working-tree"}}')).queue).toEqual({ source: 'working-tree' })
  // `"queue": null` in a project file drops a user-level source for that project (like `ci: null`): the HUD then uses the default, default-branch.
  expect(mergeConfig(parseConfigText('{"queue": {"source": "default-branch"}}'), parseConfigText('{"queue": null}')).queue).toBeUndefined()
})

test('queue source: withConfig writes the queue key and keeps the rest', async () => {
  expect(JSON.parse(withConfig('{"band": true}', { queue: { source: 'default-branch' } }))).toEqual({ band: true, queue: { source: 'default-branch' } })
  expect(JSON.parse(withConfig('{"queue": {"source": "default-branch"}}', { version: false }))).toEqual({ queue: { source: 'default-branch' }, version: false })
})

test('queue source: parseHelper keeps a plain branch name only for source default-branch, and a fallback flag', async () => {
  const q = (extra: object) => parseHelper(JSON.stringify({ ...BASE, queue: { ...QUEUE, ...extra } }))!.queue
  expect(q({ source: 'default-branch', branch: 'main' })).toEqual({ ...QUEUE, branch: 'main' })
  expect(q({ source: 'default-branch', branch: 'release/4.8' })!.branch).toBe('release/4.8')
  expect(q({ source: 'default-branch', branch: 'bad branch; ls' })).toEqual(QUEUE)
  expect(q({ source: 'working-tree', branch: 'main' })).toEqual(QUEUE)
  expect(q({ source: 'working-tree', fallback: true })).toEqual({ ...QUEUE, fallback: true })
})

test('queue source: the band drops the default branch, details name it as @main; working tree is unchanged; a fallback is marked @wt', async () => {
  const main = withHelper({ ...SHORT, queue: { ...QUEUE, branch: 'main' } })
  expect(text(bandRows(main as any, NOCI, 140))).toContain('📋44 🟢30 🔗6 📚3')
  expect(text(bandRows(main as any, NOCI, 140))).not.toContain('@main')
  expect(detail(main as any, 160).join('\n')).toContain('📋 44 @main = 🟢30 🔗6 📚3')
  // another branch is named in both
  const rel = withHelper({ ...SHORT, queue: { ...QUEUE, branch: 'release/4.8' } })
  expect(text(bandRows(rel as any, NOCI, 140))).toContain('📋44@release/4.8 🟢30')
  expect(detail(rel as any, 160).join('\n')).toContain('📋 44 @release/4.8 = 🟢30')
  const wt = withHelper({ ...SHORT, queue: QUEUE })
  expect(text(bandRows(wt as any, NOCI, 140))).toContain('📋44 🟢30 🔗6 📚3')
  expect(text(bandRows(wt as any, NOCI, 140))).not.toContain('📋44@')
  expect(detail(wt as any, 160).join('\n')).toContain('📋 44 = 🟢30')
  const fb = withHelper({ ...SHORT, queue: { ...QUEUE, fallback: true } })
  expect(text(bandRows(fb as any, NOCI, 140))).toContain('📋44@wt 🟢30 🔗6 📚3')
  expect(detail(fb as any, 200).join('\n')).toContain('📋 44 @wt = 🟢30')
})

test('nightly cell: parseHelper keeps whole red and optional green counts and a 7-character +-. strip, hides anything else', async () => {
  const n = (x: unknown) => parseHelper(JSON.stringify({ ...BASE, nightly: x }))!.nightly
  expect(n({ red: 7, green: 16, strip: '++-++-+' })).toEqual({ red: 7, green: 16, strip: '++-++-+' })
  expect(n({ red: 7, strip: '++-++-+' })).toEqual({ red: 7, strip: '++-++-+' }) // an older cache without green still renders
  expect(n({ red: 0, green: 0, strip: '.....++' })).toEqual({ red: 0, green: 0, strip: '.....++' })
  expect(n({ red: 7, green: 'x', strip: '++-++-+' })).toEqual({ red: 7, strip: '++-++-+' })
  expect(n({ red: 7, green: -1, strip: '++-++-+' })).toEqual({ red: 7, strip: '++-++-+' })
  expect(n({ red: '7', strip: '++-++-+' })).toBeNull()
  expect(n({ red: 7, strip: '++-++-' })).toBeNull()
  expect(n({ red: 7, strip: '++x++-+' })).toBeNull()
  expect(n({ red: -1, strip: '++-++-+' })).toBeNull()
  expect(n(null)).toBeNull()
})

test('nightly cell: `nightly ++-++-+ · 30d: ✓ 16 ✗ 14`, coloured per character, hidden without data or when switched off', async () => {
  const rows = bandRows(withHelper({ nightly: { red: 14, green: 16, strip: '++-.+-+' } }) as any, NOCI, 200)
  expect(text(rows)).toContain('nightly ++-.+-+ · 30d: ✓ 16 ✗ 14')
  const segs = rows.flat()
  expect(segs.filter(x => x.text === '-').every(x => x.color === 'error')).toBe(true)
  expect(segs.filter(x => x.text === '+').every(x => x.color === 'success')).toBe(true)
  expect(segs.find(x => x.text === '.')!.dim).toBe(true)
  expect(segs.find(x => x.text === ' 14')!.color).toBe('error')
  expect(segs.find(x => x.text === ' 16')!.color).toBe('success')
  const zero = bandRows(withHelper({ nightly: { red: 0, green: 0, strip: '.......' } }) as any, NOCI, 200).flat()
  expect(zero.find(x => x.text === ' 0')!.dim).toBe(true)
  expect(zero.some(x => x.text === '✗')).toBe(false) // no failure, no cross
  // an older cache without green: only the red count, as before
  expect(text(bandRows(withHelper({ nightly: { red: 7, strip: '++-.+-+' } }) as any, NOCI, 200))).toContain('nightly ++-.+-+ · 30d: ✗ 7')
  expect(text(bandRows(withHelper({ nightly: null }) as any, NOCI, 200))).not.toMatch(/nightly [-+.]/)
  expect(text(bandRows(withHelper({ nightly: { red: 7, green: 16, strip: '++-++-+' } }) as any, { ...NOCI, fields: ['repo'] }, 200))).not.toContain('nightly ++')
})

test('nightly cell: shrinks strip+counts, then strip alone, and is dropped only after the queue cell', async () => {
  const s = withHelper({ nightly: { red: 14, green: 16, strip: '++-++-+' }, queue: { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 0 } })
  const rows: string[] = []
  for (let w = 200; w >= 20; w -= 1) rows.push(text(bandRows(s as any, NOCI, w)))
  expect(rows.some(t => t.includes('nightly ++-++-+ ✓ 16 ✗ 14') && !t.includes('30d:'))).toBe(true)
  expect(rows.some(t => t.includes('nightly ++-++-+') && !t.includes('✓'))).toBe(true)
  // never dropped while the queue cell is still there; once the counts are gone the strip is
  for (const t of rows) if (t.includes('queue')) expect(t).toContain('nightly ++')
  // the counts stay as long as the strip is wider than the bare cell would be
  for (const t of rows) if (t.includes('✓')) expect(t).toContain('nightly ++-++-+')
  expect(rows.some(t => !t.includes('nightly ++') && !t.includes('queue'))).toBe(true)
})

test('details: the nightly cell spells out the 7-day strip and the 30-day green and red days', async () => {
  const lines = (n: object | null) => linesOf({ nightly: n }, 400)
  expect(sect(lines({ red: 14, green: 16, strip: '+-++.-+' }), 'CI')).toBe('nightly +-++.-+ (last 7 days) · last 30 days: ✓ 16 green / ✗ 14 red')
  expect(sect(lines({ red: 14, strip: '+-++.-+' }), 'CI')).toBe('nightly +-++.-+ (last 7 days) · last 30 days: ✗ 14 red')
  expect(lines(null).join('\n')).not.toMatch(/nightly [-+.]{7}/)
  const segs = detailRows(withHelper({ ci: null, nightly: { red: 14, green: 16, strip: '+-++.-+' } }) as any, DEFAULTS, 240, DETAIL_NOW).flat()
  expect(segs.find(x => x.text === ' 16 green')!.color).toBe('success')
  expect(segs.find(x => x.text === ' 14 red')!.color).toBe('error')
})

test('details: the nightly cell sits right after the CI cell in the CI row (first when there is no CI), never in the queue row', async () => {
  const q = { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 0 }
  const helper = { ...fullSnap().helper, queue: q, nightly: { red: 14, green: 16, strip: '+-++.-+' } }
  const ciOn = detail(withHelper(helper), 400, CI)
  expect(sect(ciOn, 'CI')).toMatch(/^✓ passing \(nightly, 2h ago\) │ nightly \+-\+\+\.-\+ \(last 7 days\) · last 30 days: ✓ 16 green \/ ✗ 14 red$/)
  expect(ciOn.filter(l => /nightly [-+.]{7}/.test(l)).length).toBe(1)
  expect(sect(ciOn, 'QUEUE')).not.toMatch(/nightly [-+.]{7}/)
  const noCi = detail(withHelper({ ...helper, ci: null }), 400, NOCI)
  expect(sect(noCi, 'CI')).toMatch(/^nightly /)
})

// --- /hud details is a SUPERSET of /hud: every cell the band can show has a counterpart in details ---
// A new Field (or band-only cell) added without a details counterpart fails here, so cells cannot be forgotten.
const SUPERSET_MARK: Record<string, RegExp> = {
  local: /^LOCAL +stub/,
  repo: /acme\/widgets @ /,
  branch: /t20261021-354035-decouple/, // the branch rides on the repo line
  task: /T20261021-354035 /,
  ap: /AP on /,
  apstats: /✓ \d+\/24h/,
  stall: /stalled/,
  ctx: /CONTEXT [▓░]{10} +\d+%/,
  jobs: /READY|WORKING/,
  queue: /📋 \d+ = /,
  nightly: /nightly [-+.]{7}.*last 30 days: ✓ \d+ green \/ ✗ \d+ red/,
  issues: /issues \d+ open \| \d+ not delivered \| max open \d+ in 180 days/,
  kpi: /CI 6\/7 · SUP 4 open · TTFR 1\.2d! · TTR 5d/,
  bus: /BUS 2 unread notes · newest from "home"/,
  ci: /^CI +(\S+ · )?\S \w+ .*\(/,
  rate: /\d+% │ reset (\d{4}-\d\d-\d\d )?\d\d:\d\d/, // the details form; the band draws `60% ↻HH:MM` (checked below)
  rca: /RCA \d+\/\d+/,
  hub: /hub acme-hub · 12 open tasks · 3 pins · top alpha:T20261203-000001 alpha third/,
  lastat: /you \d/,
  ver: /ccxp \d/,
  stale: /stale/,
}

test('details is a superset of the band: every band cell has a details counterpart', async () => {
  const stalled = Math.floor(DETAIL_NOW / 1000) - 86400
  const s = {
    ...fullSnap({ rateUsed: 40, rateResetsAt: Math.floor(DETAIL_NOW / 1000) + 3600, stale: true }),
  } as any
  s.helper = {
    ...s.helper,
    autopilot: { ...AP, next_wake_at: stalled, stats: STATS },
    queue: AP_Q,
    nightly: { red: 14, green: 16, strip: '+-++.-+' },
    rca: { total: 5, done: 3, unhandled: 1, items: [] },
    hub: { hub: 'acme-hub', open: 12, pins: 3, top: { repo: 'alpha', id: 'T20261203-000001', title: 'alpha third' } },
    kpi: { at: 1, ciGreen: 6, backlog: 4, ttfrH: 28.8, ttrH: 120 },
    issues: { open: 12, undelivered: 7, hwm: { d180: 18, d30: 15, d7: 12 } },
    bus: { unread: 2, from: 'home' },
    plugin: PLUGIN_NEW,
    ci: { state: 'passing', at: Math.floor(DETAIL_NOW / 1000) - 7200 },
    local: { up: true, model: 'stub:1b', memory: null, others: 0, pressure: null, running: [{ job: 9, title: 'find it', minutes: 1 }], queued: [], doneToday: 0, claudeToday: 0, failedToday: 0, tokensToday: 0, failedRecent: false },
  }
  const cfgAll = { ...CI, fields: [...ALL_FIELDS] }
  const det = detailRows(s, cfgAll, 400, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
  // The band's own cell ids, in both modes, must all be covered by a marker (a new one has to be added above).
  const band = (snapOver: any) => bandRows(snapOver, cfgAll, 500, DETAIL_NOW) // wide enough for every cell incl. hub, so nothing is dropped
  const bandIds = new Set<string>()
  const apOff = { ...s, helper: { ...s.helper, autopilot: null } }
  for (const f of ALL_FIELDS) bandIds.add(f)
  for (const f of ['apstats', 'stall', 'ver', 'stale']) bandIds.add(f)
  for (const id of bandIds) {
    expect(SUPERSET_MARK[id], `no details marker registered for band cell "${id}"`).toBeDefined()
    expect(det.some(l => SUPERSET_MARK[id].test(l)), `/hud details lacks the "${id}" cell`).toBe(true)
  }
  // And the band really does draw these cells with this fixture (so the check above is not vacuous).
  const bandText = text(band(s)) + '\n' + text(band(apOff))
  for (const w of ['AP ', '✓', '📋', 'nightly +-++.-+', 'issues 12 open / 7 undelivered', 'BUS ✉2 "home"', 'ctx', 'stalled', 'stale', 'CI (', '40% ↻', 'acme/widgets', 'T20261021-354035', '🦙 1']) expect(bandText, `band does not show ${w}`).toContain(w)
})

// --- the old details-on output, cell by cell (#1508): every one must still be in the sectioned layout ---
// INVENTORY (old line -> cell -> new section). Marker texts are what the OLD details view drew, verbatim.
//   0 CI                CI (workflow) state, run date, age, ETA, red run URL      -> CI
//   0b nightly          7-day strip, last 30 days green/red                       -> CI
//   0c issues           open, not delivered, max open 180/30/7 days               -> SUPPORT
//   0e bus              unread notes, newest from                                 -> SESSION
//   1 where             repo @ branch*, worktree, account, root, task, stale      -> CLONE
//   2 usage             context left, limit left + reset time (cost cell retired by the owner 2026-11-24) -> SESSION
//   3 jobs              READY/WORKING 🔨 N, 🅿️ N, ✓ n/24h AVG(28d) = m/day       -> WORK
//   4 autopilot         AP state/hours/loops/merged, running cycles / stalled, 24h merged/average -> AUTOPILOT
//   5 queue             queue (branch) N = ready | blocked | epics | claimed -> QUEUE
//   6 you               you HH:MM (age)                                           -> SESSION
//   6 version           ccxp X (latest | Y available)                             -> RELEASE
//   6 url               plugin GitHub URL                                         -> RELEASE
//   6 unreleased        N unreleased (subjects removed by owner decision, count kept) -> RELEASE
const OLD_CELLS: Array<[string, string, RegExp]> = [
  ['CI', 'CI', /✓ passing .*\(nightly, /],
  ['nightly', 'CI', /nightly \+-\+\+\.-\+ \(last 7 days\) · last 30 days: ✓ 16 green \/ ✗ 14 red/],
  ['issues', 'SUPPORT', /issues 12 open \| 7 not delivered \| max open 18 in 180 days \/ 15 in 30 days \/ 12 in 7 days/],
  ['bus', 'SESSION', /BUS 2 unread notes · newest from "home"/],
  ['repo', 'CLONE', /acme\/widgets @ t20261021-354035-decouple\*/],
  ['task', 'CLONE', /T20261021-354035 Decouple the nightly orchestrator/],
  ['stale', 'CLONE', /stale$/],
  ['context', 'SESSION', /CONTEXT ▓▓▓▓▓▓░░░░ +64%/],
  ['limit', 'SESSION', /90% │ ·?reset (\d{4}-\d\d-\d\d )?\d\d:\d\d \S+/],
  ['you', 'SESSION', /you \d\d:\d\d \(5m ago\)/],
  ['jobs state', 'WORK', /WORKING 🔨 2/],
  ['parked', 'WORK', /🅿️ 2/],
  ['jobs 24h', 'WORK', /✓ 8\/24h ▲ AVG\(28d\) = 5\.2\/day|✓ 8▲ AVG 5\.2\/d/], // the narrow step drops the 24h and 28d labels
  ['AP', 'AUTOPILOT', /AP on 2\/6h 3 loops ✓ 2 merged/],
  ['stalled', 'AUTOPILOT', /stalled \d/],
  ['AP 24h', 'AUTOPILOT', /✓ 8\/24h ▲ 🔁26 AVG = 5\.2\/day/],
  ['queue', 'QUEUE', /📋 44 @main = 🟢30 🔗6 📚3 🔒2/],
  ['version', 'RELEASE', /ccxp 5\.0\.0 \(5\.1\.0 available\)/],
  ['plugin URL', 'RELEASE', /https:\/\/github\.com\/xinzweb\/ccxp-skills/],
  ['unreleased', 'RELEASE', /4 unreleased/],
]

test('details sections: every cell of the old details-on output is still present, in its section, at a wide and at a narrow terminal', async () => {
  const s = fullSnap({ rateUsed: 90, rateResetsAt: Math.floor(DETAIL_NOW / 1000) + 3600, stale: true }) as any
  s.helper = {
    ...s.helper,
    autopilot: { ...AP, next_wake_at: Math.floor(DETAIL_NOW / 1000) - 3600, stats: STATS },
    queue: { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 2, branch: 'main' },
    nightly: { red: 14, green: 16, strip: '+-++.-+' },
    issues: { open: 12, undelivered: 7, hwm: { d180: 18, d30: 15, d7: 12 } },
    bus: { unread: 2, from: 'home' },
    plugin: { ...PLUGIN_NEW, unreleased: { count: 4 } },
    ci: { state: 'passing', at: Math.floor(DETAIL_NOW / 1000) - 7200 },
  }
  for (const cols of [400, 120, 60, 30]) {
    const secs_ = sections(detail(s, cols, CI))
    expect(Object.keys(secs_)).toEqual(DETAIL_LABELS)
    for (const [name, label, re] of OLD_CELLS) {
      // a cell may wrap across lines of its section (and the wrap eats blanks and separators): compare without them
      const flat = squash(secs_[label]!.join(''))
      const want = new RegExp(re.source.replace(/\\\||\\?[ │]/g, ''))
      expect(want.test(flat), `old cell "${name}" missing from ${label} at ${cols} columns`).toBe(true)
    }
    // Retired by the owner on 2026-11-24: the API-equivalent cost cell is gone from the details, in every section.
    expect(Object.values(secs_).flat().join('\n'), `the retired cost cell is back at ${cols} columns`).not.toMatch(/API-equivalent|cost \$/)
  }
})

// ---- CI ETA --------------------------------------------------------------------------------------
// Fixtures only: the helper's history logic is tested in tests/hud_ci.bats; here the display of its answer.

const START = new Date(2026, 9, 26, 3, 0).getTime() / 1000 // local 03:00
const hhmm = (sec: number) => {
  const d = new Date(sec * 1000)
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
}
const H = 3600
const run = (eta?: object, state = 'running') => ({ state, at: START, ...(eta ? { eta } : {}) }) as any
const NARROW = { start: START, typ: 2 * H, min: 1.8 * H, max: 2.2 * H, n: 5 }
const WIDE = { start: START, typ: 4 * H, min: 2 * H, max: 9 * H, n: 5 }

test('ciEta: a narrow spread shows one time, the start plus the median, in local time', async () => {
  expect(ciEta(run(NARROW), (START + 600) * 1000)).toBe(`ETA ${hhmm(START + 2 * H)}`)
  expect(ciEta(run(NARROW), (START + 2 * H) * 1000)).toBe(`ETA ${hhmm(START + 2 * H)}`) // exactly on time is not overdue
})

test('ciEta: a wide spread (max - min > half the median) shows the fastest-slowest range', async () => {
  expect(ciEta(run(WIDE), (START + 1 * H) * 1000)).toBe(`ETA ${hhmm(START + 2 * H)}-${hhmm(START + 9 * H)}`)
  // past the median but within the slowest recent run: still the range, not overdue
  // past the fastest run (and the median) but within the slowest: still a range, not overdue; the first time is clamped to now, never a time that has already passed
  expect(ciEta(run(WIDE), (START + 6 * H) * 1000)).toBe(`ETA ${hhmm(START + 6 * H)}-${hhmm(START + 9 * H)}`)
})

test('ciEta: the spread boundary (max - min exactly half the median) is still narrow; now == start + typ is not overdue', async () => {
  const edge = { start: START, typ: 4 * H, min: 3 * H, max: 5 * H, n: 5 }
  expect(ciEta(run(edge), (START + 1 * H) * 1000)).toBe(`ETA ${hhmm(START + 4 * H)}`)
  expect(ciEta(run({ ...WIDE, max: 9 * H }), (START + 9 * H) * 1000)).toBe(`ETA ${hhmm(START + 9 * H)}-${hhmm(START + 9 * H)}`) // now == start + max is not overdue
})

test('ciEta: overdue shows the usual duration, never a negative time', async () => {
  expect(ciEta(run(NARROW), (START + 2 * H + 60) * 1000)).toBe('over usual (2h)')
  expect(ciEta(run(WIDE), (START + 9 * H + 60) * 1000)).toBe('over usual (4h)')
  expect(ciEta(run({ ...NARROW, typ: 45 * 60, min: 40 * 60, max: 50 * 60 }), (START + 3 * H) * 1000)).toBe('over usual (45m)')
  expect(ciEta(run({ start: START, typ: 3590, min: 3500, max: 3650, n: 5 }), (START + 2 * H) * 1000)).toBe('over usual (1h)') // 59.8 minutes reads 1h, not 60m
  expect(ciEta(run({ ...NARROW, typ: 4.5 * H, min: 4 * H, max: 5 * H }), (START + 6 * H) * 1000)).toBe('over usual (4.5h)')
})

test('ciEta: nothing when not running or without an eta; +Nd when it lands on another day', async () => {
  expect(ciEta(run(NARROW, 'passing'), START * 1000)).toBe('')
  expect(ciEta(run(), START * 1000)).toBe('')
  const night = new Date(2026, 9, 26, 22, 0).getTime() / 1000
  expect(ciEta(run({ start: night, typ: 5 * H, min: 4.8 * H, max: 5.2 * H, n: 5 }), (night + 60) * 1000)).toBe('ETA 03:00 +1d')
})

test('CI row: a running run with an eta carries it after the state; no eta, no extra text; it is dropped when narrow', async () => {
  const started = NOW - 600 // the run started ten minutes before the band's clock
  const row = (eta: object | undefined, cols: number) => text(bandRows(withHelper({ ci: { ...run(eta), at: started } }), { ...CI, fields: ['ci'] }, cols).slice(0, 1))
  expect(row({ ...NARROW, start: started }, 140)).toMatch(/^CI \(nightly\.yml\) ◐ running ETA \d\d:\d\d(?: \+\dd)? \d\d-\d\d /)
  expect(row(undefined, 140)).toMatch(/^CI \(nightly\.yml\) ◐ running \d\d-\d\d /)
  expect(row({ ...NARROW, start: started }, 20)).not.toContain('ETA')
})

test('parseHelper: eta survives only on a running run with sane numbers and >= 3 runs of history', async () => {
  const eta = (ci: unknown) => parseHelper(JSON.stringify({ ...BASE, ci }))?.ci?.eta
  const good = { start: START, typ: 7200, min: 6000, max: 8000, n: 5 }
  expect(eta({ state: 'running', at: START, eta: good })).toEqual(good)
  expect(eta({ state: 'passing', at: START, eta: good })).toBeUndefined()
  expect(eta({ state: 'running', at: START, eta: { ...good, n: 2 } })).toBeUndefined()
  expect(eta({ state: 'running', at: START, eta: { ...good, typ: 'x' } })).toBeUndefined()
  expect(eta({ state: 'running', at: START, eta: { ...good, max: 1 } })).toBeUndefined()
  expect(eta({ state: 'running', at: START, eta: [1, 2, 3] })).toBeUndefined()
})

test('config: ci.eta is on unless explicitly false; withConfig keeps a hand-set false across /hud config', async () => {
  expect(parseCi({ workflow: 'w.yml' })).toEqual({ workflow: 'w.yml' })
  expect(parseCi({ workflow: 'w.yml', eta: true })).toEqual({ workflow: 'w.yml' })
  expect(parseCi({ workflow: 'w.yml', eta: false })).toEqual({ workflow: 'w.yml', eta: false })
  expect(parseCi({ workflow: 'w.yml', eta: 'no' })).toEqual({ workflow: 'w.yml' })
  const old = '{"ci": {"workflow": "old.yml", "eta": false}}'
  expect(JSON.parse(withConfig(old, { ci: { workflow: 'new.yml' } })).ci).toEqual({ workflow: 'new.yml', eta: false })
  expect(JSON.parse(withConfig(old, { ci: null })).ci).toBeNull()
  expect(JSON.parse(withConfig('{"ci": {"workflow": "old.yml"}}', { ci: { workflow: 'new.yml' } })).ci).toEqual({ workflow: 'new.yml' })
})

// ---- customer-issue stats cell (opt-in; the helper's lookups are tested in tests/hud_issues.bats) ----------------

test('issues: opt-in config, validated; the cell is off until a repo is set', async () => {
  expect(DEFAULTS.issues).toBeUndefined()
  expect(parseConfigText('{"issues": {"repo": "acme/support", "ghConfigDir": "~/.config/gh-acme"}}').issues).toEqual({ repo: 'acme/support', ghConfigDir: '~/.config/gh-acme' })
  expect(parseIssues('acme/support')).toEqual({ repo: 'acme/support' })
  for (const bad of [null, 5, {}, { repo: 'nope' }, { repo: 'a/b c' }, { repo: 'a/b;rm' }]) expect(parseIssues(bad)).toBeUndefined()
  expect(parseIssues({ repo: 'a/b', ghConfigDir: 'relative/dir' })).toEqual({ repo: 'a/b' })
  expect(parseIssues({ repo: 'a/b', ghConfigDir: '/x\ny' })).toEqual({ repo: 'a/b' })
  // no helper data (not configured): no cell
  expect(text(bandRows(withHelper({}), { ...DEFAULTS }, 200))).not.toContain('issues')
})

test('issues: parseHelper keeps whole counts, caps undelivered at open and nests the windows', async () => {
  const h = parseHelper(JSON.stringify({ ...BASE, issues: { open: 5, undelivered: 9, hwm: { d180: 1, d30: 2, d7: 3 } } }))!
  expect(h.issues).toEqual({ open: 5, undelivered: 5, hwm: { d180: 5, d30: 5, d7: 5 } })
  expect(parseHelper(JSON.stringify({ ...BASE, issues: { open: 'x', undelivered: 1 } }))!.issues).toBeNull()
  expect(parseHelper(JSON.stringify({ ...BASE, issues: { open: 4, undelivered: 2 } }))!.issues).toEqual({ open: 4, undelivered: 2 })
  expect(parseHelper(JSON.stringify({ ...BASE, issues: null }))!.issues).toBeNull()
})

test('issues: band forms shrink, details spell it out', async () => {
  const i = { open: 12, undelivered: 7, hwm: { d180: 18, d30: 15, d7: 12 } }
  const forms = issuesVariants(i, false).map(v => v.map(x => x.text).join(''))
  expect(forms).toEqual(['issues 12 open / 7 undelivered · max 18 180d / 15 30d / 12 7d', 'issues 12 open / 7 undeliv. · max 18/15/12', 'issues 12/7', 'issues 12'])
  expect(issuesVariants(i, true)[0].map(x => x.text).join('')).toBe('issues 12 open | 7 not delivered | max open 18 in 180 days / 15 in 30 days / 12 in 7 days')
  expect(issuesVariants({ open: 3, undelivered: 0 }, false).map(v => v.map(x => x.text).join(''))[0]).toBe('issues 3 open / 0 undelivered')
  // at the 180-day high the max block is warning-coloured
  expect(issuesVariants({ open: 18, undelivered: 1, hwm: { d180: 18, d30: 18, d7: 18 } }, false)[0].some(x => x.color === 'warning' && x.text.includes('max'))).toBe(true)
  const cfg = { ...DEFAULTS, issues: { repo: 'acme/support' } }
  expect(text(bandRows(withHelper({ issues: i }), cfg, 200))).toContain('issues 12 open / 7 undelivered')
  expect(text(bandRows(withHelper({ issues: i }), { ...cfg, fields: ['repo'] }, 200))).not.toContain('issues')
})

const RUN_URL = 'https://github.com/Synx-Data-Labs/synxdb-build-pipeline/actions/runs/123456'

test('CI url: a failing run keeps only an exact github.com run address; other states and addresses are dropped', async () => {
  const ci = (state: string, url: unknown) => parseHelper(JSON.stringify({ ...BASE, ci: { state, at: RUN_AT, url } }))!.ci
  expect(ci('failing', RUN_URL)).toEqual({ state: 'failing', at: RUN_AT, url: RUN_URL })
  expect(ci('passing', RUN_URL)).toEqual({ state: 'passing', at: RUN_AT })
  for (const bad of ['http://github.com/o/r/actions/runs/1', 'https://evil.example/o/r/actions/runs/1', `${RUN_URL}\u001b[31m`, `${RUN_URL}/x`, 5, null]) expect(ci('failing', bad)).toEqual({ state: 'failing', at: RUN_AT })
})

test('CI row: red ends with the run address (no scheme), it survives the workflow-name and state-word shrinks and is gone at 60 columns; green shows none; no other workflow is drawn (d143)', async () => {
  const row = (state: string, cols: number) => text(bandRows(withHelper({ ci: { state, at: RUN_AT, ...(state === 'failing' ? { url: RUN_URL } : {}) } }) as any, { ...CI, fields: ['ci'] }, cols).slice(0, 1))
  expect(row('failing', 200)).toMatch(/^CI \(nightly\.yml\) ✗ failing 10-26 \(\d+[dh] ago\) github\.com\/Synx-Data-Labs\/synxdb-build-pipeline\/actions\/runs\/123456$/)
  expect(row('failing', 60)).not.toContain('github.com')
  expect(row('passing', 200)).not.toContain('github.com')
  const rows = bandRows(withHelper({ ci: { state: 'failing', at: RUN_AT, url: RUN_URL }, redci: { n: 3, items: [{ wf: 'Upstream Sync', at: RUN_AT, repo: 'r' }] } }) as any, { ...CI, fields: ['ci'] }, 200)
  expect(text(rows)).not.toContain('unhandled')
  expect(text(rows)).not.toContain('Upstream Sync')
  for (const cols of [20, 30, 50, 80, 120, 200]) {
    for (const r of bandRows(withHelper({ ci: { state: 'failing', at: RUN_AT, url: RUN_URL } }) as any, CI, cols)) expect(r.reduce((n, x) => n + x.text.length, 0)).toBeLessThanOrEqual(Math.max(20, cols - 2))
  }
})

test('parseHelp / helpText: sections, aliases, index, unknown topic, missing source', () => {
  const src = 'intro\n## overview\nRead it.\n\n## redci | unhandled, red-ci\nFirst line.\nMore.\n'
  const t = parseHelp(src)
  expect(t.map(x => x.name)).toEqual(['overview', 'redci'])
  expect(findTopic(t, '/hud help Unhandled')?.name).toBe('redci')
  expect(helpText(src, '')).toContain('redci')
  expect(helpText(src, 'red-ci')).toContain('More.')
  expect(helpText(src, 'zzz')).toMatch(/no topic "zzz"/)
  expect(helpText(undefined, '')).toMatch(/could not be read/)
  expect(parseHelp(null)).toEqual([])
})

// --- /hud help legend: one table in hud/legend.ts, never hand-written text (T20261216-143335) ---

test('legend: the groups cover every row, each glyph has a meaning and an example, and the text has one line per glyph', () => {
  expect(LEGEND.map(g => g.name)).toEqual(['WORK', 'QUEUE', 'AUTOPILOT', 'BUS', 'USAGE', 'CONTEXT', 'CI AND NIGHTLY', 'FAILURE', 'REPO', 'LOCAL', 'LAYOUT AND TREND'])
  const text = legendText()
  const lines = text.split('\n')
  for (const g of LEGEND) {
    expect(lines.filter(l => l.startsWith(`${g.name}: `)).length, g.name).toBe(1)
    for (const x of g.entries) {
      expect(x.glyph.trim(), g.name).not.toBe('')
      expect(x.meaning.trim(), `${g.name} ${x.glyph}`).not.toBe('')
      expect(x.example.trim(), `${g.name} ${x.glyph}`).not.toBe('')
      expect(lines.filter(l => l === `  ${x.glyph}  ${x.meaning}, e.g. ${x.example}`).length, `${g.name} ${x.glyph}`).toBe(1)
    }
  }
  // the glyphs the rows are known for, in the group they are drawn in
  const has = (group: string, glyph: string) => LEGEND.find(g => g.name === group)!.entries.some(x => x.glyph === glyph)
  for (const g of ['🔨', '🅿️', '🙋', '📂', '✓']) expect(has('WORK', g), g).toBe(true)
  for (const g of ['📋', '🟢', '🔗', '📚', '🔒', '🙋']) expect(has('QUEUE', g), g).toBe(true)
  for (const g of ['✓', '🔁', '▲', '▼', '~']) expect(has('AUTOPILOT', g), g).toBe(true)
  for (const g of ['⏳', '⏰']) expect(has('BUS', g), g).toBe(true)
  for (const g of ['↻', '$', '█', '░', '▁▂▃▄▅▆▇█']) expect(has('USAGE', g), g).toBe(true)
  for (const g of ['✓', '✗', '+', '-', '.']) expect(has('CI AND NIGHTLY', g), g).toBe(true)
  expect(text).toMatch(/bold and underlined/)
})

test('legend: /hud help legend prints the table, and the topic is listed in the index', () => {
  const src = 'intro\n## overview\nRead it.\n\n## legend | glyphs, emoji\nEvery glyph the HUD draws.\n'
  expect(helpText(src, 'legend')).toContain(legendText())
  expect(helpText(src, 'glyphs')).toContain(legendText())
  expect(helpText(src, '/hud help emoji')).toContain('WORK: ')
  expect(helpText(src, '')).toMatch(/legend +Every glyph the HUD draws/)
  expect(helpText(src, 'legend')).not.toContain('Every glyph the HUD draws.\n')
})

test('legend: every glyph a rendered band or details screen draws is in the legend (the table cannot drift)', () => {
  const s = fullSnap({ rateUsed: 42, rate7Used: 61 }) as any
  s.helper = { ...s.helper, queue: { ...AP_Q, claimed: 2, needs: 1 }, ci: { state: 'failing', at: RUN_AT }, nightly: { red: 14, green: 16, strip: '+-++.-+' }, plugin: PLUGIN_NEW, autopilot: { ...AP, stuck: 3, stats: STATS }, trend: { rows: TREND_ROWS }, bus: { ...BUSSET, name: 'home', unread: 2, from: 'home', sent: 3, received: 5, queued: 2, queued_late: 1 } }
  const drawn = new Set<string>()
  const collect = (rows: Seg[][]) => { for (const r of rows) for (const ch of r.map(x => x.text).join('')) if (ch.codePointAt(0)! > 127) drawn.add(ch) }
  for (const cols of [200, 100, 60, 40]) {
    collect(bandRows(s, { ...CI, fields: [...ALL_FIELDS] } as any, cols))
    collect(detailRows(s, CI, cols))
  }
  expect(drawn.size).toBeGreaterThan(15)
  // each drawn glyph must be the glyph of an entry itself, not merely appear in an example or a meaning
  const listed = new Set(LEGEND.flatMap(g => g.entries.flatMap(x => [...x.glyph])))
  const missing = [...drawn].filter(ch => ch !== '\ufe0f' && !listed.has(ch))
  expect(missing).toEqual([])
})

test('configReport: the terminal bell shows its switch and what counts as quick', () => {
  const report = (env: Record<string, string>) => configReport({ paths: { user: '/u/c.json' }, env })
  expect(report({})).toContain('Terminal bell: on; a turn under 60 s is quick (CCXP_BELL=0 turns it off, CCXP_BELL_SECONDS sets the seconds)')
  expect(report({ CCXP_BELL_SECONDS: '120' })).toContain('Terminal bell: on; a turn under 120 s is quick')
  expect(report({ CCXP_BELL_SECONDS: 'soon' })).toContain('a turn under 60 s is quick')
  for (const off of ['0', 'off', 'no', 'false']) expect(report({ CCXP_BELL: off })).toContain(`Terminal bell: off (CCXP_BELL=${off})`)
})

test('configReport: missing files mean defaults; values, sources, invalid and unknown keys are named', () => {
  const none = configReport({ paths: { user: '/u/ccxp-hud.json', project: '/p/ccxp-hud.json' }, env: { HOME: '/h' } })
  expect(none).toContain('/u/ccxp-hud.json  missing, so defaults apply')
  expect(none).toContain('/h/.claude/state/hud-ci')
  const some = configReport({
    paths: { user: '/u/c.json' },
    userText: '{"version": false, "pollSeconds": 30, "ci": {"workflow": "n.yml", "repo": "a/b"}, "bogus": 1, "ctxWarn": "x"}',
    env: { CLAUDE_CONFIG_DIR: '/cfg' },
  })
  expect(some).toMatch(/version\s+false; default true; user file/)
  expect(some).toMatch(/pollSeconds\s+30;/)
  expect(some).toContain('n.yml in a/b')
  expect(some).toContain('unknown keys (ignored): bogus')
  expect(some).toContain('invalid value (ignored, default used): ctxWarn')
  expect(some).toContain('/cfg/state/hud-ci')
  expect(configReport({ paths: { user: '/u/c.json' }, userText: '{nope', env: {} })).toContain('not valid JSON')
})

// ---- cross-account bus cell ----
const ANOW = Date.UTC(2026, 10, 20, 12, 0, 0)

test('parseHelper: bus keeps a positive whole count and a plain agent name; anything else is no cell or no name', async () => {
  const b = (x: unknown) => parseHelper(JSON.stringify({ ...BASE, bus: x }))!.bus
  expect(b({ unread: 2, from: 'home' })).toEqual({ unread: 2, from: 'home' })
  expect(b({ unread: 2.7, from: 'work-2' })).toEqual({ unread: 2, from: 'work-2' })
  expect(b({ unread: 5000, from: 'home' })!.unread).toBe(999)
  expect(b({ unread: 2, from: 'Home\u001b[31m' })).toEqual({ unread: 2, from: '' })
  expect(b({ unread: 0, from: 'home' })).toBeNull()
  expect(b({ unread: -1, from: 'home' })).toBeNull()
  expect(b({ unread: 'x' })).toBeNull()
  expect(b('home')).toBeNull()
  expect(b(null)).toBeNull()
  expect(parseHelper(JSON.stringify(BASE))!.bus).toBeNull()
})

const btext = (v: Seg[][]) => v.map((r) => r.map((s) => s.text).join(''))

test('bus cell: warning colour, narrows to the count, details spells it out (older helper, no name)', async () => {
  expect(busVariants({ unread: 2, from: 'home' })).toEqual([[{ text: 'BUS ✉2 ', color: 'warning' }, { text: '"home"', color: 'cyan' }], [{ text: 'BUS ✉2', color: 'warning' }]])
  expect(btext(busVariants({ unread: 1, from: '' }))[0]).toBe('BUS ✉1')
  expect(btext(busVariants({ unread: 1, from: 'home' }, true))[0]).toBe('BUS 1 unread note · newest from "home"')
  expect(btext(busVariants({ unread: 3, from: 'home' }, true))[0]).toBe('BUS 3 unread notes · newest from "home"')
  // several live sessions on one profile: the details row names this session's address; one session keeps the plain name; the band never names it
  expect(btext(busVariants({ unread: 0, from: '', name: 'home', address: 'home/ccxp-skills', sessions: 2, sent: 1, received: 2 }, true))[0]).toBe('BUS "home/ccxp-skills" · ↑1 ↓2')
  expect(btext(busVariants({ unread: 0, from: '', name: 'home', address: 'home/ccxp-skills', sessions: 1, sent: 1, received: 2 }, true))[0]).toBe('BUS "home" · ↑1 ↓2')
  expect(btext(busVariants({ unread: 0, from: '', name: 'home', address: 'home/ccxp-skills', sessions: 2, sent: 1, received: 2 }))).toEqual(['BUS ↑1 ↓2'])
})

const BUSSET = { unread: 0, from: '', name: 'work', label: 'work', profile: 'p', owner: 'me', clash: false, sent: 3, received: 5, window_days: 14, truncated: false, others: [] } as any

test('bus cell (set up): idle shows only the counts, unread shows the count and sender, a clash hides the counts (T20261216-423454)', async () => {
  expect(btext(busVariants(BUSSET))).toEqual(['BUS ↑3 ↓5'])
  expect(busVariants(BUSSET)[0].every((s) => s.color === undefined)).toBe(true)
  expect(btext(busVariants({ ...BUSSET, unread: 2, from: 'home' }))).toEqual(['BUS ✉2 "home" ↑3 ↓5', 'BUS ✉2'])
  expect(busVariants({ ...BUSSET, unread: 2, from: 'home' })[1]).toEqual([{ text: 'BUS ✉2', color: 'warning' }])
  expect(btext(busVariants({ ...BUSSET, unread: 1 }))[0]).toBe('BUS ✉1 ↑3 ↓5')
  expect(btext(busVariants({ ...BUSSET, truncated: true }))[0]).toBe('BUS ↑~3 ↓~5')
  const clash = busVariants({ ...BUSSET, clash: true, owner: 'other' })
  expect(btext(clash)).toEqual(['BUS "work" ⚠ name shared', 'BUS "work" ⚠'])
  expect(clash[0][0].color).toBe('warning')
  expect(btext(busVariants({ ...BUSSET, clash: true, owner: 'none', unread: 2 }))[0]).toBe('BUS "work" ⚠ name shared ✉2')
  // several live sessions: the band still names the profile, never the session address
  expect(btext(busVariants({ ...BUSSET, clash: true, owner: 'other', address: 'work/pointer', sessions: 2 }))).toEqual(['BUS "work" ⚠ name shared', 'BUS "work" ⚠'])
})

test('bus cell (set up): queued notes add ⏳N, yellow once late; the narrow form is the queue (or unread) alone', async () => {
  expect(btext(busVariants({ ...BUSSET, delivered: 1, queued: 2, queued_late: 0 }))).toEqual(['BUS ↑3 ↓5 ⏳2', 'BUS ⏳2'])
  expect(busVariants({ ...BUSSET, delivered: 1, queued: 2, queued_late: 0 })[0].every((s) => s.color === undefined)).toBe(true)
  const late = busVariants({ ...BUSSET, delivered: 1, queued: 2, queued_late: 1 })
  expect(late[0]).toEqual([{ text: 'BUS ↑3 ↓5' }, { text: ' ⏳2', color: 'warning' }])
  expect(late[1]).toEqual([{ text: 'BUS ⏳2', color: 'warning' }])
  expect(btext(busVariants({ ...BUSSET, unread: 2, from: 'home', queued: 1 }))).toEqual(['BUS ✉2 "home" ↑3 ↓5 ⏳1', 'BUS ✉2'])
  expect(btext(busVariants({ ...BUSSET, clash: true, owner: 'other', queued: 3 }))).toEqual(['BUS "work" ⚠ name shared', 'BUS "work" ⚠'])
  expect(btext(busVariants({ ...BUSSET, queued: 0, delivered: 0 }))).toEqual(['BUS ↑3 ↓5'])
  expect(btext(busVariants({ ...BUSSET, delivered: 1, queued: 2, queued_late: 1 }, true, ANOW))[0]).toBe('BUS "work" · ↑3 ↓5 · ⏳2 ⏰1')
  expect(btext(busVariants({ ...BUSSET, delivered: 0, queued: 1, queued_late: 1 }, true, ANOW))[0]).toBe('BUS "work" · ↑3 ↓5 · ⏳1 ⏰1')
  const b = (x: unknown) => parseHelper(JSON.stringify({ ...BASE, bus: x }))!.bus
  const got = b({ name: 'work', unread: 0, from: '', delivered: 4.8, queued: -2, queued_late: 'x' })!
  expect([got.delivered, got.queued, got.queued_late]).toEqual([4, 0, 0])
})

test('bus cell (set up): details is one short row with address, counts, queue and the other agents; a clash says send --to is ambiguous', async () => {
  const set = { ...BUSSET, label: 'home-box', others: [{ name: 'home', seen: ANOW / 1000 - 3 * 3600 }] }
  expect(btext(busVariants(set, true, ANOW))[0]).toBe('BUS "work" (home-box) · ↑3 ↓5 · "home" 3h')
  expect(btext(busVariants({ ...set, label: 'work' }, true, ANOW))[0]).toBe('BUS "work" · ↑3 ↓5 · "home" 3h')
  expect(btext(busVariants({ ...set, unread: 1, from: 'home', owner: 'live' }, true, ANOW))[0]).toBe('BUS "work" (home-box) · ✉1 from "home" · ↑3 ↓5 · "home" 3h')
  expect(btext(busVariants({ ...set, others: [{ name: 'home', seen: 0 }, { name: 'ops', seen: ANOW / 1000 - 20 }] }, true, ANOW))[0]).toContain('· "home", "ops" now')
  expect(btext(busVariants({ ...set, truncated: true }, true, ANOW))[0]).toContain('↑~3 ↓~5')
  const c = btext(busVariants({ ...set, clash: true, owner: 'other' }, true, ANOW))[0]
  expect(c).toContain('name shared with another profile: send --to "work" is ambiguous')
  expect(c).not.toContain('↑3')
  expect(busVariants({ ...set, clash: true }, true, ANOW)[0][0].color).toBe('warning')
  // none of the owner words or the retention window is drawn any more (HELP and README explain them)
  for (const w of ['live receiver', 'registered session', 'another profile holds', 'no live session', 'session id unknown', 'last 14 days', 'delivered']) expect(c + btext(busVariants(set, true, ANOW))[0]).not.toContain(w)
})

test('bus cell: the 2-session example is short (band at most 15 chars, details row at most 60)', async () => {
  const two = { ...BUSSET, name: 'home', label: 'home', address: 'home/pointer', sessions: 2, sent: 9, received: 14, delivered: 0, queued: 1, queued_late: 1, others: [{ name: 'work', seen: ANOW / 1000 - 3 * 3600 }] }
  const band = btext(busVariants(two))[0]
  const row = btext(busVariants(two, true, ANOW))[0]
  expect(band).toBe('BUS ↑9 ↓14 ⏳1')
  expect(row).toBe('BUS "home/pointer" · ↑9 ↓14 · ⏳1 ⏰1 · "work" 3h')
  expect(displayWidth(band)).toBeLessThanOrEqual(15)
  expect(displayWidth(row)).toBeLessThanOrEqual(60)
  expect(btext(busVariants({ ...two, queued: 0, queued_late: 0 }, true, ANOW))[0]).toBe('BUS "home/pointer" · ↑9 ↓14 · "work" 3h')
  expect(btext(busVariants({ ...two, unread: 2, from: 'work', queued: 0, queued_late: 0 }))[0]).toBe('BUS ✉2 "work" ↑9 ↓14')
  expect(btext(busVariants({ ...two, unread: 2, from: 'work', queued: 0, queued_late: 0 }, true, ANOW))[0]).toBe('BUS "home/pointer" · ✉2 from "work" · ↑9 ↓14 · "work" 3h')
})

// Bus names (a profile, a `profile/session` address, a sender) are drawn in one colour that differs from the cell's other text (T20261216-270759).
const cyans = (v: Seg[][]) => v.map((row) => row.filter((s) => s.color === 'cyan').map((s) => s.text.replace(/"/g, '')))

test('bus names: the details row draws the address and every other agent in cyan, the rest keeps its own colour', async () => {
  const two = { ...BUSSET, name: 'home', label: 'home', address: 'home/pointer', sessions: 2, sent: 9, received: 14, delivered: 0, queued: 1, queued_late: 1, others: [{ name: 'work', seen: ANOW / 1000 - 3 * 3600 }, { name: 'ops', seen: 0 }] }
  const row = busVariants(two, true, ANOW)[0]
  expect(btext([row])[0]).toBe('BUS "home/pointer" · ↑9 ↓14 · ⏳1 ⏰1 · "work" 3h, "ops"')
  expect(cyans([row])).toEqual([['home/pointer', 'work', 'ops']])
  expect(row.filter((s) => s.color !== 'cyan' && s.color !== undefined && s.color !== 'warning')).toEqual([])
  // the late glyph is the warning colour, the queued glyph and the counts are plain
  expect(row.find((s) => s.text.includes('⏰'))?.color).toBe('warning')
  expect(row.find((s) => s.text.includes('↑9'))?.color).toBeUndefined()
  // an unread row stays warning-coloured around the cyan names (the sender too)
  const unread = busVariants({ ...two, unread: 2, from: 'work', queued: 0, queued_late: 0 }, true, ANOW)[0]
  expect(btext([unread])[0]).toBe('BUS "home/pointer" · ✉2 from "work" · ↑9 ↓14 · "work" 3h, "ops"')
  expect(cyans([unread])).toEqual([['home/pointer', 'work', 'work', 'ops']])
  expect(unread.find((s) => s.text.includes('✉2'))?.color).toBe('warning')
  // a clash names the shared profile in cyan and keeps the warning colour for the sentence
  const clash = busVariants({ ...BUSSET, clash: true, owner: 'other' }, true, ANOW)[0]
  expect(cyans([clash])).toEqual([['work', 'work']])
  expect(clash.find((s) => s.text.includes('ambiguous'))?.color).toBe('warning')
  // the old helper (no `name`) names the newest sender in cyan
  const old = busVariants({ unread: 2, from: 'home' } as any, true, ANOW)[0]
  expect(btext([old])[0]).toBe('BUS 2 unread notes · newest from "home"')
  expect(cyans([old])).toEqual([['home']])
})

test('bus details: each other agent is `"name" ♥|✗ age`, the age fresh (green), quiet (default) or stale (amber); no alive flag keeps the age alone (T20261220-343956)', async () => {
  const at = (sec: number) => ANOW / 1000 - sec
  const set = { ...BUSSET, others: [{ name: 'work', seen: at(3 * 60), alive: true }, { name: 'home', seen: at(20), alive: true }, { name: 'ops', seen: at(2 * 3600), alive: false }, { name: 'old', seen: at(2 * 86400), alive: true }, { name: 'bare', seen: at(3 * 60) }] }
  const row = busVariants(set, true, ANOW)[0]
  expect(btext([row])[0]).toBe('BUS "work" · ↑3 ↓5 · "work" ♥ 3m, "home" ♥ now, "ops" ✗ 2h, "old" ♥ 2d, "bare" 3m')
  const colorOf = (t: string) => row.find((x) => x.text === t)?.color
  expect(colorOf('♥')).toBe('success')
  expect(row.filter((x) => x.text === '✗')[0]!.mark).toBe('fail')
  expect(row.filter((x) => x.text === '3m')[0]!.color).toBe('success') // fresh
  expect(row.filter((x) => x.text === '2h')[0]!.color).toBeUndefined() // quiet
  expect(row.filter((x) => x.text === '2d')[0]!.color).toBe('warning') // stale
  // a peer never seen: the glyph alone
  expect(btext(busVariants({ ...BUSSET, others: [{ name: 'home', seen: 0, alive: false }] }, true, ANOW))[0]).toBe('BUS "work" · ↑3 ↓5 · "home" ✗')
  // parseHelper keeps a boolean alive and drops anything else
  const got = parseHelper(JSON.stringify({ ...BASE, bus: { name: 'work', unread: 0, from: '', others: [{ name: 'home', seen: '', alive: true }, { name: 'ops', seen: '', alive: 'yes' }] } }))!.bus!
  expect(got.others).toEqual([{ name: 'home', seen: 0, alive: true }, { name: 'ops', seen: 0 }])
})

test('bus names: the band cell draws the sender and a clashing name in cyan inside the warning cell', async () => {
  const un = busVariants({ ...BUSSET, unread: 2, from: 'home' })
  expect(btext(un)).toEqual(['BUS ✉2 "home" ↑3 ↓5', 'BUS ✉2'])
  expect(cyans(un)).toEqual([['home'], []])
  expect(un[0].filter((s) => s.color !== 'cyan').every((s) => s.color === 'warning')).toBe(true)
  const clash = busVariants({ ...BUSSET, clash: true, owner: 'other' })
  expect(btext(clash)).toEqual(['BUS "work" ⚠ name shared', 'BUS "work" ⚠'])
  expect(cyans(clash)).toEqual([['work'], ['work']])
  // a quiet cell has no name at all, so nothing is cyan
  expect(cyans(busVariants({ ...BUSSET }))).toEqual([[]])
  const old = busVariants({ unread: 1, from: 'home' } as any)
  expect(btext(old)).toEqual(['BUS ✉1 "home"', 'BUS ✉1'])
  expect(cyans(old)).toEqual([['home'], []])
})

test('bus queue glyphs: wide emoji count two columns in the width math, so the cell shrinks before it overflows', async () => {
  expect(displayWidth('⏳2 ⏰1')).toBe(7)
  const set = { ...BUSSET, delivered: 1, queued: 2, queued_late: 1 }
  const wide = btext(busVariants(set))[0]
  expect(wide).toBe('BUS ↑3 ↓5 ⏳2')
  // the model's row width is the display width: a band row that carries the glyph never exceeds the columns, whatever the width
  const q = withHelper({ ci: null, bus: { ...BUSSET, name: 'home', sent: 9, received: 14, queued: 1, queued_late: 1 } }) as any
  for (let w = 200; w >= 22; w -= 2) for (const row of bandRows(q, NOCI, w, ANOW)) expect(displayWidth(row.map((s: Seg) => s.text).join('')), `width ${w}`).toBeLessThanOrEqual(Math.max(20, w - 2))
  for (const w of ['queued', '(late)', ' late)']) expect(btext(busVariants(set, true, ANOW))[0]).not.toContain(w)
})

test('bus queue glyphs: a details row that wraps or is cut counts the wide glyphs as two columns', async () => {
  const q = withHelper({ ci: null, bus: { ...BUSSET, name: 'home', sent: 9, received: 14, queued: 11, queued_late: 11 } }) as any
  for (let w = 40; w >= 22; w--) for (const row of detailRows(q, NOCI, w, ANOW)) expect(displayWidth(row.map((s: Seg) => s.text).join('')), `width ${w}`).toBeLessThanOrEqual(Math.max(20, w - 2))
})

test('parseHelper: a set-up bus keeps validated names, counts, owner and times; hostile values are replaced', async () => {
  const b = (x: unknown) => parseHelper(JSON.stringify({ ...BASE, bus: x }))!.bus
  const got = b({ name: 'work', label: 'x\u001b[31m', owner: 'root', clash: 'yes', unread: 0, from: 'Bad', sent: -4, received: 99999999, truncated: 1, others: [{ name: 'Bad Name', seen: 'x' }, { name: 'home', seen: '2026-12-07T09:00:00Z' }] })!
  expect(got.name).toBe('work')
  expect(got.label).toBe('work')
  expect(got.owner).toBe('unknown')
  expect(got.clash).toBeNull()
  expect(got.from).toBe('')
  expect(got.sent).toBe(0)
  expect(got.received).toBe(999999)
  expect(got.truncated).toBe(false)
  expect(got.others).toEqual([{ name: 'home', seen: Date.UTC(2026, 11, 7, 9) / 1000 }])
  expect(b({ name: 'Work', unread: 0 })).toBeNull()
  expect(b({ name: 'work', unread: 0, clash: true, owner: 'other' })!.clash).toBe(true)
})

test('bus cell: drawn in the band when the helper has it, off with `bus` out of fields, absent without data', async () => {
  const s = withHelper({ ci: null, bus: { unread: 2, from: 'home' } }) as any
  expect(text(bandRows(s, NOCI, 200, ANOW))).toContain('BUS ✉2 "home"')
  expect(text(bandRows(s, { ...NOCI, fields: ['repo'] }, 200, ANOW))).not.toContain('BUS ✉2')
  expect(text(bandRows(withHelper({ ci: null, bus: null }) as any, NOCI, 200, ANOW))).not.toContain('BUS ')
})

test('bus cell: shrinks to the count in a narrow band, and is dropped before the band is cut', async () => {
  const s = withHelper({ ci: null, bus: { unread: 2, from: 'home' } }) as any
  const wide = text(bandRows(s, NOCI, 200, ANOW))
  expect(wide).toContain('BUS ✉2 "home"')
  let shrunk = false
  let dropped = false
  for (let w = 200; w >= 22; w--) {
    const t = text(bandRows(s, NOCI, w, ANOW))
    if (t.includes('BUS ✉2') && !t.includes('BUS ✉2 "home"')) shrunk = true
    if (shrunk && !t.includes('bus')) dropped = true
  }
  expect(shrunk, 'BUS never narrows to `bus ✉2`').toBe(true)
  expect(dropped, 'BUS is never dropped as the band narrows').toBe(true)
})

test('bus cell (set up): narrows to the queue alone, then is dropped; a quiet cell has no narrow form and is dropped', async () => {
  const q = withHelper({ ci: null, bus: { ...BUSSET, name: 'home', sent: 9, received: 14, queued: 1, queued_late: 0 } }) as any
  expect(text(bandRows(q, NOCI, 200, ANOW))).toContain('BUS ↑9 ↓14 ⏳1')
  let narrow = false
  let dropped = false
  for (let w = 200; w >= 22; w--) {
    const t = text(bandRows(q, NOCI, w, ANOW))
    if (t.includes('BUS ⏳1') && !t.includes('BUS ↑9')) narrow = true
    if (narrow && !t.includes('bus')) dropped = true
  }
  expect(narrow, 'BUS never narrows to `bus ⏳1`').toBe(true)
  expect(dropped, 'BUS is never dropped as the band narrows').toBe(true)
  const quiet = withHelper({ ci: null, bus: { ...BUSSET, name: 'home', sent: 9, received: 14 } }) as any
  const seen = new Set<string>()
  for (let w = 200; w >= 22; w--) for (const m of text(bandRows(quiet, NOCI, w, ANOW)).matchAll(/bus[^│]*/g)) seen.add(m[0].trim())
  expect([...seen].every((x) => x === 'BUS ↑9 ↓14'), `quiet bus forms: ${[...seen].join(' | ')}`).toBe(true)
})

// ---- AP max_dop cell (T20261124-239428) ----
const dopSnap = (apc: object | null, ap: object | null = {}) => withHelper({ autopilot: ap === null ? null : { ...AP, ...ap }, ap_config: apc }) as any
const CFG16 = { max_dop: 16, reserved_slots: 2, source: 'override', file: true }
const dopLine = (s: object) => (detail(s).find(l => l.startsWith('AUTOPILOT ')) ?? '').replace(/^AUTOPILOT\s+/, '')
const dopBand = (s: object, cols = 160) => text(bandRows(s as any, NOCI, cols))

test('parseHelper: ap_config is kept when well formed, null when absent or malformed', async () => {
  expect(parseHelper(JSON.stringify({ ...BASE, ap_config: CFG16 }))?.ap_config).toEqual(CFG16)
  expect(parseHelper(JSON.stringify({ ...BASE, ap_config: { max_dop: 8, reserved_slots: null, source: 'default', file: false } }))?.ap_config?.reserved_slots).toBeNull()
  for (const bad of [null, [], 'x', { max_dop: 0 }, { max_dop: 'a' }, {}]) expect(parseHelper(JSON.stringify({ ...BASE, ap_config: bad }))?.ap_config).toBeNull()
  expect(parseHelper(HELPER)?.ap_config).toBeNull()
})

test('quota steering (opt-in): ap_config.quota shows the effective value in the band and the details cell, absent otherwise', async () => {
  const q = { state: 'floor', effective: 3 }
  expect(parseHelper(JSON.stringify({ ...BASE, ap_config: { ...CFG16, quota: q } }))?.ap_config?.quota).toEqual(q)
  for (const bad of [{ state: 'ok', effective: 3 }, { state: 'floor', effective: 0 }, { state: 'floor' }, 'x', null]) {
    expect(parseHelper(JSON.stringify({ ...BASE, ap_config: { ...CFG16, quota: bad } }))?.ap_config?.quota).toBeUndefined()
  }
  const s = dopSnap({ ...CFG16, quota: q }, { busy_slots: 1 })
  expect(dopBand(s)).toContain('dop 1/3')
  expect(bandRows(s, NOCI, 160)[0]!.find(g => g.text === 'dop 1/3')?.color).toBe('warning')
  expect(dopLine(s)).toContain('quota floor, new dispatch paused: effective 3')
  expect(dopLine(dopSnap({ ...CFG16, quota: { state: 'reduced', effective: 8 } }, { busy_slots: 1 }))).toContain('quota reduced: effective 8')
  expect(dopLine(dopSnap(CFG16, { busy_slots: 1 }))).not.toContain('quota')
})

test('parseHelper: busy_routine is kept, and falls back to busy_slots for a helper without the split', async () => {
  expect(parseHelper(JSON.stringify({ ...BASE, autopilot: { ...AP, busy_slots: 3, busy_routine: 2 } }))?.autopilot?.busy_routine).toBe(2)
  expect(parseHelper(JSON.stringify({ ...BASE, autopilot: { ...AP, busy_slots: 3 } }))?.autopilot?.busy_routine).toBe(3)
})

test('band: AP on shows `dop running/max_dop` (config present), neutral colour below the routine limit', async () => {
  const s = dopSnap(CFG16, { busy_slots: 8 })
  expect(dopBand(s)).toContain('dop 8/16')
  expect(bandRows(s, NOCI, 160)[0]!.find(g => g.text === 'dop 8/16')?.color).toBeUndefined()
  expect(dopBand(dopSnap({ ...CFG16, reserved_slots: null, max_dop: 8 }, {}))).toContain('dop 0/8') // idle, reserved key absent
})

test('band: warning colour at the routine limit (max_dop less reserved), also with the reserved key absent', async () => {
  const color = (s: object) => bandRows(s as any, NOCI, 160)[0]!.find(g => g.text.startsWith('dop '))?.color
  expect(color(dopSnap(CFG16, { busy_slots: 14 }))).toBe('warning') // 14 routine + 2 reserved: routine full
  expect(color(dopSnap(CFG16, { busy_slots: 13 }))).toBeUndefined()
  expect(color(dopSnap({ ...CFG16, reserved_slots: null }, { busy_slots: 16 }))).toBe('warning')
  expect(color(dopSnap({ ...CFG16, reserved_slots: null }, { busy_slots: 15 }))).toBeUndefined()
  expect(color(dopSnap({ ...CFG16, max_dop: 1, reserved_slots: null }, { busy_slots: 0 }))).toBeUndefined() // nothing running is never capped
  // urgent cycles run in the reserved slots and do not use up the routine limit (as `autopilot-state.sh routine-free`)
  expect(color(dopSnap(CFG16, { busy_slots: 14, busy_routine: 12 }))).toBeUndefined() // 12 routine + 2 urgent: 2 routine slots still free
  expect(color(dopSnap(CFG16, { busy_slots: 14, busy_routine: 14 }))).toBe('warning')
  expect(color(dopSnap(CFG16, { busy_slots: 16, busy_routine: 14 }))).toBe('warning')
  expect(color(dopSnap(CFG16, { busy_slots: 16, busy_routine: 10 }))).toBe('warning') // 10 routine + 6 urgent: every slot is taken, routine-free is 0
  expect(color(dopSnap({ max_dop: 6, reserved_slots: 2, source: 'override', file: true }, { busy_slots: 8, busy_routine: 0 }))).toBe('warning') // lowered under 8 urgent cycles
})

test('band: max_dop lowered below the running count (running 8, max_dop 6) reads 8/6 in warning colour', async () => {
  const s = dopSnap({ max_dop: 6, reserved_slots: null, source: 'override', file: true }, { busy_slots: 8 })
  const g = bandRows(s, NOCI, 160)[0]!.find(x => x.text.startsWith('dop '))
  expect(g).toEqual({ text: 'dop 8/6', color: 'warning' })
})

test('band: silent without a config answer, and with the autopilot off (the band shows no AP cell then)', async () => {
  expect(dopBand(dopSnap(null, {}))).not.toContain('dop ')
  expect(dopBand(dopSnap(CFG16, null))).not.toContain('dop ')
  expect(dopBand(dopSnap(CFG16, { prefix: '[s]', status: 'stopped' }))).not.toContain('dop ')
})

test('band: dop sits right after the AP cell and is the one cell this feature drops on a narrow row, AP stays', async () => {
  const s = dopSnap(CFG16, { busy_slots: 8, stats: { has_history: true, merged_24h: 8, cycles_24h: 26, avg_merged_24h: 5.2, trend: 'up' } })
  expect(dopBand(s, 200)).toMatch(/^AP [^│]*│ dop 8\/16 │ /)
  // shrinking order: dop is dropped after the AP cell has taken its shortest form and before the ctx cell goes
  const widths = [160, 120, 100, 90, 80, 70, 60, 50, 40].map(w => dopBand(s, w))
  const gone = widths.findIndex(t => !t.includes('dop '))
  expect(gone).toBeGreaterThan(0) // present while wide
  for (const t of widths.slice(gone)) expect(t).not.toContain('dop ') // once dropped, it stays dropped
  expect(widths[gone]).toContain('AP 2/6h 3L ✓ 2') // the AP cell is at its shortest form by then
})

test('details: AP line carries `max_dop 16 (14 routine + 2 reserved) · 8 running`; without reserved, max_dop alone', async () => {
  expect(dopLine(dopSnap(CFG16, { busy_slots: 8 }))).toMatch(/^AP on [^│]*│ max_dop 16 \(14 routine \+ 2 reserved\) · 8 running(?: │ |$)/)
  expect(detail(dopSnap({ ...CFG16, reserved_slots: null }, { busy_slots: 8 })).join('\n')).toContain('│ max_dop 16 · 8 running')
  expect(detail(dopSnap(CFG16, { busy_slots: 0 })).join('\n')).toContain('max_dop 16 (14 routine + 2 reserved) · 0 running')
})

test('details: running above a lowered max_dop is called out; warning colour at the routine limit', async () => {
  const rows = detailRows(dopSnap({ max_dop: 6, reserved_slots: 2, source: 'override', file: true }, { busy_slots: 8 }), NOCI, 200, DETAIL_NOW)
  const ap = rows.find(r => r.some(g => g.text.startsWith('max_dop')))!
  expect(ap.map(g => g.text).join('')).toContain('max_dop 6 (4 routine + 2 reserved) · 8 running (limit lowered)')
  expect(ap.find(g => g.text.includes('running'))?.color).toBe('warning')
})

test('details: AP off shows the configured max_dop dim only when a config exists; silent with none', async () => {
  expect(dopLine(dopSnap({ max_dop: 8, reserved_slots: null, source: 'override', file: true }, null))).toMatch(/^AP off │ max_dop 8(?: │ |$)/)
  expect(dopLine(dopSnap(null, null))).toMatch(/^AP off(?: │ WORKING| │ READY|$)/)
  expect(dopLine(dopSnap(null, null))).not.toContain('max_dop')
})

// ---- the weekly trends (hud-trend.sh, T20261126-122285; blended into their cells, T20261221-292787) ----

const TREND_ROWS = [
  { key: 'queue', label: 'Queue', short: 'Queue 172 ▇▇▆▆▅▅* -9', full: 'Queue   172 ▇▇▆▆▅▅*  -9 vs last wk   (in 14 / out 23)' },
  { key: 'support', label: 'Support', short: 'Support 5 ▃▅▆▄▃▂* -1', full: 'Support   5 ▃▅▆▄▃▂*  -1 vs last wk   (opened 2 / delivered 3)' },
  { key: 'ap', label: 'AP', short: 'AP 32 ▂▃▅▆▇▅* merged/wk', full: 'AP       32 ▂▃▅▆▇▅*  merged/wk' },
]
const trendSnap = (rows: object[] = TREND_ROWS) => snap({}, JSON.stringify({ ...BASE, trend: { rows } }))

// The band of T20261221-292787: the owner's mockup, `repo │ jobs │ queue + sparkline │ mode │ you`, with three running jobs.
const BLEND_ROWS = [
  { key: 'queue', label: 'Queue', short: 'Queue 27 ▄▅▇▆██* ±0', full: 'x' },
  { key: 'support', label: 'Support', short: 'Support 5 ▃▅▆▄▃▂* -1', full: 'x' },
  { key: 'ap', label: 'AP', short: 'AP 32 ▂▃▅▆▇▅* merged/wk', full: 'x' },
]
const GREEN_DAY = { used: 50, p: 10, cell: 10, fill: 5, colour: 'GREEN' }
const MAIN_QUEUE = { total: 27, ready: 12, blocked: 6, epic: 0, claimed: 0, apclaimed: 0, needs: 0, branch: 'main' }
const RUNNING = { running: [{ job: 1, title: 'a' }, { job: 2, title: 'b' }, { job: 3, title: 'c' }], lifetime_jobs: 3, parked: [], next_job: 4, updated_at: '' }
const LAST_INPUT = RATE_NOW / 1000 - 60
const blend = (h: object = {}, over: object = {}) => ({
  ...EMPTY, ctxLeft: 64, ...over,
  helper: { ...parseHelper(HELPER)!, repo_slug: 'acme/proj', branch: 'main', task_id: '', dirty: 2, ledger: RUNNING, queue: MAIN_QUEUE, ci: null, last_input_at: LAST_INPUT, trend: { rows: BLEND_ROWS }, usage_mode: MODE(GREEN_DAY), ...h },
}) as any
const blendAp = (h: object = {}) => blend({ autopilot: { ...AP, stats: STATS }, ...h })
const band = (s: object, cols: number, cfg: object = NOCI) => text(bandRows(s as any, cfg as any, cols, RATE_NOW))
const YOU = `you ${formatStamp(LAST_INPUT, RATE_NOW)}`
const SPARK = /[▁▂▃▄▅▆▇]|±0|\/wk/
const count = (s: string, part: string) => s.split(part).length - 1

test('blend: AP off with the default config is one row, the queue sparkline after the queue numbers, then the mode', () => {
  expect(DEFAULTS.fields).not.toContain('rate')
  const main = 'acme/proj @ main* │ WORKING (3) │ 📋27 🟢12 🔗6 📚0 ▄▅▇▆██* ±0 │ mode 🟢 G │ '
  expect(band(blend(), 160)).toBe(main + YOU)
  expect(band(blend(), 100)).toBe(main + YOU)
  // at 80 the sparkline goes first; the last-input cell still fits
  expect(band(blend(), 80)).toBe(`acme/proj @ main* │ WORKING (3) │ 📋27 🟢12 🔗6 📚0 │ mode 🟢 G │ ${YOU}`)
})

test('blend: AP on rows at 80, 100 and 160 columns; the AP trend sits in the 24h cell', () => {
  const day = '✓ 8/24h ▲ 🔁26 AVG = 5.2/day'
  const ap = 'AP 2/6h 3 loops ✓ 2 merged'
  const queue = '📋27 🟢12 🔗6 📚0'
  const ctx = 'ctx 64% ▓▓▓▓▓▓░░░░'
  expect(band(blendAp(), 200)).toBe(`${ap} │ ${day} ▂▃▅▆▇▅* 32/wk │ ${queue} ▄▅▇▆██* ±0 │ mode 🟢 G │ ${ctx} │ WORKING (3) │ ${YOU}`)
  // the row is full at 160: the autopilot sparkline is the first to go, the queue one stays
  expect(band(blendAp(), 160)).toBe(`${ap} │ ${day} │ ${queue} ▄▅▇▆██* ±0 │ mode 🟢 G │ ${ctx} │ WORKING (3) │ ${YOU}`)
  expect(band(blendAp(), 100)).toBe(`${ap} │ ${day} │ mode 🟢 G │ ctx 64% │ WORKING (3)`)
  expect(band(blendAp(), 80)).toBe('AP 2/6h 3 loops ✓ 2 │ ✓ 8▲/🔁26 AVG 5.2/d │ mode 🟢 G │ ctx 64% │ WORKING (3)')
})

test('blend: the AP trend needs autopilot on, and goes into the AP cell when there is no 24h cell', () => {
  expect(band(blend(), 200)).not.toContain('/wk')
  expect(band(blend({ autopilot: AP }), 200)).toContain('AP 2/6h 3 loops ✓ 2 merged ▂▃▅▆▇▅* 32/wk │ 📋27')
  expect(count(band(blendAp(), 200), '/wk')).toBe(1)
})

test('blend: the support trend ends the issues cell, and is not drawn without that cell', () => {
  const issues = { issues: { open: 12, undelivered: 7 } }
  expect(band(blend(issues), 200)).toContain('issues 12 open / 7 undelivered ▃▅▆▄▃▂* -1')
  expect(band(blend(), 200)).not.toContain('▃▅▆▄▃▂*')
  expect(band(blend(issues), 200, { ...NOCI, fields: ['repo', 'jobs'] })).not.toContain('▃▅▆▄▃▂*')
})

test('blend: sparklines go before any cell, the autopilot one first and the queue one last', () => {
  const s = blendAp({ issues: { open: 12, undelivered: 7 } })
  const seen: string[] = []
  for (let cols = 240; cols >= 100; cols--) {
    const t = band(s, cols)
    const got = ['▂▃▅▆▇▅*', '▃▅▆▄▃▂*', '▄▅▇▆██*'].map(x => (t.includes(x) ? '1' : '0')).join('')
    if (seen.at(-1) !== got) seen.push(got)
    if (got !== '000') expect([cols, count(t, 'you '), t.includes('issues 12 open / 7 undelivered')]).toEqual([cols, 1, true]) // nothing else has gone yet
  }
  expect(seen).toEqual(['111', '011', '001', '000'])
})

test('blend: the mode cell is GREEN, AMBER or RED, with rate off', () => {
  const cell = (colour: string) => bandRows(blend({ usage_mode: MODE({ ...GREEN_DAY, colour }) }), NOCI, 160, RATE_NOW).flat().find(g => g.text.startsWith('mode '))!
  expect(cell('GREEN')).toEqual({ text: 'mode 🟢 G', color: 'success' })
  expect(cell('AMBER')).toEqual({ text: 'mode 🟡 A', color: 'warning' })
  expect(cell('RED')).toEqual({ text: 'mode 🔴 R', color: 'error', alert: true })
})

test('blend: no usage data, no mode cell', () => {
  expect(band(blend({ usage_mode: undefined }), 160)).not.toContain('mode')
  // usage-mode.sh answers GREEN with no known window when it has no data at all (API-key login)
  const none = { usage_mode: { mode: 'GREEN', windows: [] } }
  expect(band(blend(none), 160)).not.toContain('mode')
  // a window the HUD itself knows is data: the engine's live reading, or a rolled window from the history log
  expect(band(blend(none, { rateUsed: 10 }), 160)).toContain('mode 🟢 G')
  expect(band(blend({ ...none, rate_rounds: { five_hour: [{ r: RATE_NOW / 1000 - 60, s: [] }], seven_day: [] } }), 160)).toContain('mode 🟢 G')
})

test('blend: the mode cell stays longest, at every width', () => {
  for (const s of [blend(), blendAp({ issues: { open: 12, undelivered: 7 } })]) {
    const bad: number[] = []
    for (let cols = 200; cols >= 22; cols--) {
      const t = band(s, cols)
      if (!t.includes('mode 🟢 G')) bad.push(cols)
      if (displayWidth(t) > cols - 2) bad.push(cols)
    }
    expect(bad).toEqual([])
  }
})

test('blend: an old explicit `fields` list still works, and still gets the mode', () => {
  const at = (fields: string[]) => band(blend(), 160, { ...NOCI, fields })
  expect(at(['repo', 'jobs', 'queue'])).toBe('acme/proj @ main* │ WORKING (3) │ 📋27 🟢12 🔗6 📚0 ▄▅▇▆██* ±0 │ mode 🟢 G')
  expect(at(['repo', 'jobs'])).toBe('acme/proj @ main* │ WORKING (3) │ mode 🟢 G')
  expect(at([])).toBe('mode 🟢 G')
})

test('blend: with `rate` on the DAY row stays and the mode is drawn once', () => {
  const cfg = { ...NOCI, fields: [...DEFAULTS.fields, 'rate'] }
  const s = blend({}, { rateUsed: 50, rateResetsAt: RATE_NOW / 1000 + 9000 })
  const wide = bandRows(s, cfg as any, 160, RATE_NOW)
  expect(wide.length).toBe(2)
  expect(text(wide.slice(1))).toMatch(/^DAY /)
  expect(count(text(wide), 'mode ')).toBe(1)
  expect(text(wide.slice(0, 1))).toContain('│ mode 🟢 G │')
})

test('blend: `trend: false` draws no sparkline; absent, empty or unreadable trends draw none either', () => {
  expect(band(blendAp({ issues: { open: 12, undelivered: 7 } }), 240, { ...NOCI, trend: false })).not.toMatch(SPARK)
  expect(band(blendAp({ trend: null }), 240)).not.toMatch(SPARK)
  expect(band(blendAp({ trend: { rows: [] } }), 240)).not.toMatch(SPARK)
  expect(band(blend({ trend: { rows: [{ key: 'queue', label: 'Queue', short: 'Queue n/a', full: 'x' }] } }), 160)).not.toContain('n/a')
  expect(band(blendAp(), 240)).not.toContain('trend ')
  expect(mergeConfig(parseConfigText('{"trend": false}'), {}).trend).toBe(false)
  expect(mergeConfig(parseConfigText('{"trend": "no"}'), {}).trend).toBeUndefined()
})

test('trend: parseHelper keeps only known keys and plain text, at most three rows', async () => {
  const h = parseHelper(JSON.stringify({ ...BASE, trend: { rows: [...TREND_ROWS, { key: 'queue', short: 'x', full: 'y' }] } }))!
  expect(h.trend!.rows.map(r => r.key)).toEqual(['queue', 'support', 'ap'])
  const bad = parseHelper(JSON.stringify({ ...BASE, trend: { rows: [{ key: 'evil', short: 'a', full: 'b' }, { key: 'ap', short: '\u001b[31mred', full: 'z' }, { key: 'ap', short: 5, full: 'z' }] } }))!
  expect(bad.trend).toBeNull()
  expect(parseHelper(JSON.stringify({ ...BASE, trend: 'x' }))!.trend).toBeNull()
  expect(parseHelper(HELPER)!.trend).toBeNull()
})

const detailLines = (snapshot: object, cols: number) => detailRows(snapshot as any, NOCI, cols, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
const trendFull = (rows: object[] = TREND_ROWS) => withHelper({ autopilot: { ...AP, stats: STATS }, ci: null, queue: AP_Q, issues: { open: 12, undelivered: 7 }, trend: { rows } }) as any

test('trend: details has no TREND section; each sparkline with its delta ends its section line, after a separator', async () => {
  const lines = detailLines(trendFull(), 200)
  expect(lines.join('\n')).not.toMatch(/TREND|vs last wk/)
  expect(sect(lines, 'SUPPORT')).toBe('issues 12 open | 7 not delivered │ ▃▅▆▄▃▂* -1')
  expect(sections(lines)['AUTOPILOT']).toEqual(['AP on 2/6h 3 loops ✓ 2 merged', '✓ 8/24h ▲ 🔁26 AVG = 5.2/day | AP 32 ▂▃▅▆▇▅* /wk'])
  expect(sect(lines, 'QUEUE')).toBe('📋 44 = 🟢30 🔗6 📚3 | 172 ▇▇▆▆▅▅* -9')
})

test('trend: a section with nothing but its trend still shows it; a short form the HUD cannot read is shown whole', async () => {
  const bare = detailLines(withHelper({ ci: null, queue: null, issues: null, trend: { rows: TREND_ROWS } }) as any, 200)
  expect([sect(bare, 'SUPPORT'), sect(bare, 'QUEUE')]).toEqual(['▃▅▆▄▃▂* -1', '172 ▇▇▆▆▅▅* -9'])
  expect(sections(bare)['AUTOPILOT']!.at(-1)).toBe('AP 32 ▂▃▅▆▇▅* /wk')
  const odd = detailLines(trendFull([{ key: 'queue', label: 'Queue', short: 'Queue n/a', full: 'x' }]), 200)
  expect(sect(odd, 'QUEUE')).toMatch(/📚3 \| Queue n\/a$/)
})

test('trend: on a narrow terminal the trend stays whole at the end of its section, on an indented line when it does not fit', async () => {
  // 70 columns: the queue cell and the trend fit on one line; at 44 the trend does not fit beside the cell and moves down whole
  expect(sections(detailLines(trendFull(), 70))['QUEUE']).toEqual(['📋 44 = 🟢30 🔗6 📚3 | 172 ▇▇▆▆▅▅* -9'])
  expect(sections(detailLines(trendFull(), 44))['QUEUE']).toEqual(['📋 44 = 🟢30 🔗6 📚3', '172 ▇▇▆▆▅▅* -9'])
  // every width, one assertion at the end: an expect per line and column runs past the runner's 5 s limit on CI
  const snap = trendFull()
  const bad: number[] = []
  for (let cols = 140; cols >= 22; cols--) {
    const lines = detailLines(snap, cols)
    // below 26 columns the 14-column queue trend no longer fits beside the 10-column label: it then wraps at its spaces, never cut
    const atEnd = cols < 26 || sections(lines)['QUEUE']!.at(-1)!.endsWith('172 ▇▇▆▆▅▅* -9')
    if (!atEnd || lines.some(l => displayWidth(l) > Math.max(20, cols - 2))) bad.push(cols)
  }
  expect(bad).toEqual([])
})

test('details: no dividers at any width: the groups are told apart by colour, and every row is tagged with its group', async () => {
  const DIVIDER = /─ (session|repo) ─/
  for (const cols of [200, 100, 61, 30, 22]) {
    const rows = detailRows(trendFull(), NOCI, cols, DETAIL_NOW)
    expect(rows.some(r => DIVIDER.test(r.map(x => x.text).join('')))).toBe(false)
  }
  const bare = detailLines({ ...EMPTY, stale: true }, 120)
  expect(bare).toEqual(['CLONE     stale'])
})

test('details: the full order with every section', async () => {
  const items = [{ ts: '1731500000.123456', run: '123456', workflow: 'build.yml', state: 'reported', age: 45 }]
  const s = fullSnap({ rateUsed: 42 }) as any
  s.helper = { ...s.helper, rca: { total: 5, done: 3, unhandled: 1, items }, issues: { open: 12, undelivered: 7 }, hub: { hub: 'acme-hub', open: 12, pins: 3, top: null }, queue: AP_Q, plugin: PLUGIN_NEW }
  const labels = detailRows(s, CI, 400, DETAIL_NOW).map(r => r.map(x => x.text).join('')).map(l => l.slice(0, 9).trim()).filter(l => l !== '')
  expect(labels).toEqual(['CI', 'RCA', 'SUPPORT', 'CLONE', 'HUB', 'QUEUE', 'AUTOPILOT', 'SESSION', 'WORK', 'RELEASE', 'LEDGER'])
})

test('details: the CI row names the repository it reports, then state, workflow and age; a red one is highlighted whole with its address', async () => {
  const at = Math.floor(DETAIL_NOW / 1000) - 7200
  const ciRowOf = (ci: object) => detailRows(withHelper({ ci }) as any, CI, 200, DETAIL_NOW).find(r => r[0]!.text.startsWith('CI '))!
  const line = (ci: object) => ciRowOf(ci).map(x => x.text).join('')
  expect(line({ state: 'passing', at, repo: 'pointer' })).toBe('CI        pointer · ✓ passing (nightly, 2h ago)')
  expect(line({ state: 'passing', at: 0 })).toBe('CI        ✓ passing (nightly)')
  const red = ciRowOf({ state: 'failing', at, repo: 'pointer', url: 'https://github.com/acme/pointer/actions/runs/7' })
  expect(red.map(x => x.text).join('')).toBe('CI        pointer · ✗ failing (nightly, 2h ago) github.com/acme/pointer/actions/runs/7')
  expect(red.slice(1).every(x => x.alert)).toBe(true)
  // only a plain repository name gets through
  expect(parseHelper(JSON.stringify({ ...BASE, ci: { state: 'passing', at, repo: '\u001b[31mx' } }))!.ci!.repo).toBeUndefined()
  expect(parseHelper(JSON.stringify({ ...BASE, ci: { state: 'passing', at, repo: 'pointer' } }))!.ci!.repo).toBe('pointer')
})

test('rca: parseHelper keeps a consistent, validated rca object and hides anything unusable', async () => {
  const r = (x: unknown) => parseHelper(JSON.stringify({ ...BASE, rca: x }))!.rca
  const item = (over = {}) => ({ ts: '1731500000.123456', run: '123456', workflow: 'build.yml', state: 'reported', age: 45, ...over })
  expect(r({ total: 2, done: 1, unhandled: 1, items: [item(), item({ state: 'done', ts: '1731400000.000100' })] })).toEqual({
    total: 2, done: 1, unhandled: 1, items: [item(), item({ state: 'done', ts: '1731400000.000100' })],
  })
  // each state is accepted, an unknown one drops the item only
  for (const s of ['reported', 'running', 'done', 'unhandled']) expect(r({ total: 1, done: 0, unhandled: 0, items: [item({ state: s })] })!.items[0]!.state).toBe(s)
  expect(r({ total: 1, done: 0, unhandled: 0, items: [item({ state: 'bogus' }), item({ ts: 'x' }), 'str', null, [], item()] })!.items).toEqual([item()])
  // empty run and workflow are fine; hostile text becomes empty, the item stays
  expect(r({ total: 1, done: 0, unhandled: 0, items: [item({ run: '', workflow: '' })] })!.items[0]).toMatchObject({ run: '', workflow: '' })
  expect(r({ total: 1, done: 0, unhandled: 0, items: [item({ run: '1;rm -rf', workflow: '\u001b[31mx' })] })!.items[0]).toMatchObject({ run: '', workflow: '' })
  // counts are made consistent and non-negative
  expect(r({ total: 3, done: 9, unhandled: 9, items: [] })).toMatchObject({ total: 3, done: 3, unhandled: 0 })
  expect(r({ total: 3, done: 1, unhandled: 9, items: [] })).toMatchObject({ done: 1, unhandled: 2 })
  expect(r({ total: 3, done: -1, unhandled: 'x', items: [] })).toMatchObject({ done: 0, unhandled: 0 })
  expect(r({ total: 2.9, done: 0, unhandled: 0, items: [item({ age: -5 })] })).toMatchObject({ total: 2, items: [{ age: 0 }] })
  // at most 20 items; a missing or non-array items list is an empty list
  expect(r({ total: 30, done: 0, unhandled: 0, items: Array.from({ length: 30 }, () => item()) })!.items).toHaveLength(20)
  expect(r({ total: 1, done: 0, unhandled: 0 })!.items).toEqual([])
  expect(r({ total: 1, done: 0, unhandled: 0, items: 'x' })!.items).toEqual([])
  // not an object, no alerts, or a bad total: null
  for (const bad of [null, 'x', 5, [], {}, { total: 0 }, { total: '3' }, { total: -1 }, { total: NaN }]) expect(r(bad)).toBeNull()
  expect(parseHelper(JSON.stringify(BASE))!.rca).toBeNull() // an older helper has no rca key
})

test('config: rcaGraceMinutes defaults to 30, is rounded and clamped into 0..1440, non-numbers are ignored', async () => {
  expect(DEFAULTS.rcaGraceMinutes).toBe(30)
  const g = (t: string) => mergeConfig(parseConfigText(t), {}).rcaGraceMinutes
  expect(g('{}')).toBe(30)
  expect(g('{"rcaGraceMinutes": 10}')).toBe(10)
  expect(g('{"rcaGraceMinutes": 12.6}')).toBe(13)
  expect(g('{"rcaGraceMinutes": 0}')).toBe(0)
  expect(g('{"rcaGraceMinutes": -5}')).toBe(0)
  expect(g('{"rcaGraceMinutes": 99999}')).toBe(1440)
  expect(g('{"rcaGraceMinutes": "10"}')).toBe(30)
  expect(g('{"rcaGraceMinutes": null}')).toBe(30)
  expect(mergeConfig(parseConfigText('{"rcaGraceMinutes": 10}'), parseConfigText('{"rcaGraceMinutes": 20}')).rcaGraceMinutes).toBe(20)
})

const RCA = (o: object) => ({ total: 5, done: 3, unhandled: 0, items: [], ...o })

test('rca cell: RCA done/total, plain at 0 unhandled, hidden without data', async () => {
  const rows = bandRows(withHelper({ rca: RCA({}) }), NOCI, 200)
  expect(text(rows)).toContain('RCA 3/5')
  expect(rows[0].find(s => s.text === 'RCA 3/5')?.color).toBeUndefined()
  expect(text(bandRows(withHelper({ rca: null }), NOCI, 200))).not.toContain('RCA')
  expect(rcaVariants(RCA({ total: 0, done: 0 })).length).toBeGreaterThan(0) // parseHelper never yields total 0; the variants stay safe
})

test('rca cell: red (error, bold) while an alert is unhandled past the grace, with the count at full width', async () => {
  const rows = bandRows(withHelper({ rca: RCA({ unhandled: 2 }) }), NOCI, 200)
  const cell = rows[0].find(s => s.text.startsWith('RCA '))!
  expect(cell.text).toBe('RCA 3/5 (2 unhandled)')
  expect(cell.color).toBe('error')
  expect(cell.bold).toBe(true)
})

test('rca cell: width variants shrink RCA 3/5 (n unhandled) -> RCA 3/5 -> 3/5, same colour', async () => {
  const red = rcaVariants(RCA({ unhandled: 1 })).map(v => v[0].text)
  expect(red).toEqual(['RCA 3/5 (1 unhandled)', 'RCA 3/5', '3/5'])
  expect(rcaVariants(RCA({ unhandled: 1 })).every(v => v[0].color === 'error')).toBe(true)
  expect(rcaVariants(RCA({})).map(v => v[0].text)).toEqual(['RCA 3/5', '3/5'])
})

test('rca cell: the fields switch hides it, and it is in the default fields', async () => {
  expect(ALL_FIELDS).toContain('rca')
  expect(DEFAULTS.fields).toContain('rca')
  const off = { ...DEFAULTS, fields: DEFAULTS.fields.filter(f => f !== 'rca') }
  expect(text(bandRows(withHelper({ rca: RCA({ unhandled: 1 }) }), off, 200))).not.toContain('RCA')
})

test('rca cell: drawn in autopilot-on mode too, red when unhandled', async () => {
  const rows = bandRows(withHelper({ autopilot: AP, rca: RCA({ unhandled: 1 }) }, HELPER_AP), NOCI, 220)
  const cell = rows[0].find(s => s.text.startsWith('RCA '))!
  expect(cell.color).toBe('error')
  expect(text(bandRows(withHelper({ autopilot: AP, rca: null }, HELPER_AP), NOCI, 220))).not.toContain('RCA')
})

test('rca cell: shrinks with the row but is kept (as 3/5) down to 70 columns, and adds no row', async () => {
  const h = { rca: RCA({ unhandled: 1 }) }
  expect(bandRows(withHelper(h), CI, 200).length).toBe(bandRows(withHelper({ rca: null }), CI, 200).length)
  expect(text(bandRows(withHelper(h), NOCI, 200))).toContain('RCA 3/5 (1 unhandled)')
  const mid = text(bandRows(withHelper(h), NOCI, 120))
  expect(mid).toContain('3/5')
  expect(mid).not.toContain('unhandled')
  for (const w of [100, 80, 70]) expect(text(bandRows(withHelper(h), NOCI, w))).toContain('3/5')
})

test('rca details: one RCA row per alert (run, workflow, state, age), red past the grace, capped with +N more', async () => {
  const items = [
    { ts: '1.1', run: '111', workflow: 'Nightly', state: 'unhandled', age: 120 },
    { ts: '1.2', run: '222', workflow: 'CI', state: 'reported', age: 5 },
    { ts: '1.3', run: '', workflow: '', state: 'done', age: 3000 },
  ]
  const snap = withHelper({ rca: RCA({ items }) }) as any
  const rows = detailRows(snap, NOCI, 140, DETAIL_NOW)
  const lines = rows.map(r => r.map(x => x.text).join(''))
  const i = lines.findIndex(l => l.startsWith('RCA '))
  expect(lines[i]).toContain('111 Nightly unhandled (')
  expect(lines[i]).toContain('2h ago')
  expect(lines[i + 1].startsWith(' ')).toBe(true)
  expect(lines[i + 1]).toContain('222 CI reported')
  expect(lines[i + 2]).toContain('run ? workflow ? done')
  expect(lines[i + 2]).toContain('2d ago')
  expect(rows[i].find(s => s.text === 'unhandled')?.color).toBe('error')
  expect(rows[i + 1].find(s => s.text === 'reported')?.color).toBeUndefined() // inside the grace
  const many = Array.from({ length: 13 }, (_, n) => ({ ts: `1.${n}`, run: String(n), workflow: 'W', state: 'done', age: 1 }))
  const l2 = detailRows(withHelper({ rca: RCA({ items: many }) }) as any, NOCI, 140, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
  expect(l2.filter(l => / W done /.test(l)).length).toBe(10)
  expect(l2.some(l => l.includes('+3 more'))).toBe(true)
  const none = detailRows(withHelper({ rca: RCA({ items: [] }) }) as any, NOCI, 140, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
  expect(none.some(l => l.startsWith('RCA '))).toBe(false)
})

test('kpi cell: durations, targets, skipped values, absence and shrinking', async () => {
  const k = { at: 1, ciGreen: 6, backlog: 4, ttfrH: 20, ttrH: 120 }
  const band = (kpi: any, w = 200, cfg: any = NOCI) => text(bandRows(withHelper({ kpi }) as any, cfg, w))
  expect(band(k)).toContain('CI 6/7 · SUP 4 open · TTFR 20h · TTR 5d')
  expect(formatKpiDuration(28.8)).toBe('1.2d')
  expect(formatKpiDuration(24)).toBe('1d')
  expect(formatKpiDuration(23.96)).toBe('24h')
  expect(formatKpiDuration(5.5)).toBe('5.5h')
  // a missed target is marked (readable without colour) and drawn in the warning colour; TTR has none
  const miss = bandRows(withHelper({ kpi: { ...k, ciGreen: 5, ttfrH: 28.8 } }) as any, NOCI, 200).flat()
  expect(miss.find(x => x.text === 'CI 5/7!')!.color).toBe('warning')
  expect(miss.find(x => x.text === 'TTFR 1.2d!')!.color).toBe('warning')
  expect(miss.find(x => x.text === 'TTR 5d')!.color).toBeUndefined()
  const ok = bandRows(withHelper({ kpi: { ...k, ttfrH: 24 } }) as any, NOCI, 200).flat()
  expect(ok.find(x => x.text === 'CI 6/7')!.color).toBeUndefined()
  expect(ok.find(x => x.text === 'TTFR 1d')!.color).toBeUndefined()
  // a missing value is skipped, odd ones too; no usable value means no cell
  expect(band({ at: 1, backlog: 2, ttrH: 3 })).toContain('SUP 2 open · TTR 3h')
  expect(band({ at: 1, ciGreen: undefined })).not.toMatch(/CI \d|SUP|TTFR/)
  expect(band(null)).not.toMatch(/CI \d|SUP|TTFR/)
  expect(band({ at: 1 })).not.toMatch(/CI \d|SUP|TTFR/)
  expect(text(bandRows(withHelper({ kpi: k }) as any, { ...NOCI, fields: ['repo'] }, 200))).not.toContain('SUP 4')
  expect(DEFAULTS.fields).toContain('kpi')
  // narrower: the cell steps down, shortest first form is the CI value
  expect(kpiVariants({ at: 1, ciGreen: 6, backlog: 4, ttfrH: 20, ttrH: 120 }).map(v => v.map(s => s.text).join(''))).toEqual([
    'CI 6/7 · SUP 4 open · TTFR 20h · TTR 5d', 'CI 6/7 · SUP 4 · TTFR 20h', 'CI 6/7 · SUP 4', 'CI 6/7'])
})

test('kpi: parseHelper keeps only finite non-negative numbers and drops a helper with no usable value', async () => {
  const p = (kpi: unknown) => parseHelper(JSON.stringify({ branch: 'main', kpi }))!.kpi
  expect(p({ at: 5, ci_green: 6, backlog: 4, ttfr_h: 28.8, ttr_h: 120 })).toEqual({ at: 5, ciGreen: 6, backlog: 4, ttfrH: 28.8, ttrH: 120 })
  expect(p({ at: 5, ci_green: 'x', backlog: -1, ttfr_h: null, ttr_h: 3 })).toEqual({ at: 5, ttrH: 3 })
  expect(p({ at: 5, ci_green: 'x' })).toBeNull()
  for (const bad of [null, [], 'str', 7, undefined]) expect(p(bad)).toBeNull()
})

// --- hub cell (T20261212-219007) ---
const HUB = (o: object = {}) => ({ hub: 'acme-hub', open: 12, pins: 3, top: { repo: 'alpha', id: 'T20261203-000001', title: 'alpha third' }, ...o })

test('hub cell: open tasks, pins and the top pin, plain', async () => {
  const rows = bandRows(withHelper({ hub: HUB() }), NOCI, 300)
  expect(text(rows)).toContain('hub 12 open · 3 pins · top alpha:T20261203-000001')
  expect(rows.flat().find(s => s.text.startsWith('hub 12'))?.color).toBeUndefined()
  expect(text(bandRows(withHelper({ hub: HUB({ pins: 1 }) }), NOCI, 300))).toContain('· 1 pin ·')
})

test('hub cell: absent without hub data, never an error, and no extra row', async () => {
  for (const h of [null, undefined]) expect(text(bandRows(withHelper({ hub: h }), NOCI, 300))).not.toContain('hub ')
  expect(bandRows(withHelper({ hub: HUB() }), CI, 300).length).toBe(bandRows(withHelper({ hub: null }), CI, 300).length)
})

test('hub cell: width variants shrink to hub N and with no pin the top is left out', async () => {
  expect(hubVariants(HUB()).map(v => v[0].text)).toEqual([
    'hub 12 open · 3 pins · top alpha:T20261203-000001', 'hub 12 open · 3 pins', 'hub 12 · 3 pins', 'hub 12'])
  expect(hubVariants(HUB({ pins: 0, top: null })).map(v => v[0].text)).toEqual(['hub 12 open · 0 pins', 'hub 12 · 0 pins', 'hub 12'])
  const w = (n: number) => text(bandRows(withHelper({ hub: HUB() }), NOCI, n))
  expect(w(300)).toContain('top alpha:T20261203-000001')
  expect(w(40).length).toBeGreaterThan(0) // a narrow row drops the cell before anything else breaks
})

test('hub cell: the fields switch hides it, and it is in the default fields', async () => {
  expect(ALL_FIELDS).toContain('hub')
  expect(DEFAULTS.fields).toContain('hub')
  const off = { ...DEFAULTS, fields: DEFAULTS.fields.filter(f => f !== 'hub') }
  expect(text(bandRows(withHelper({ hub: HUB() }), off, 300))).not.toContain('hub ')
})

test('hub cell: drawn in autopilot-on mode too', async () => {
  expect(text(bandRows(withHelper({ autopilot: AP, hub: HUB() }, HELPER_AP), NOCI, 300))).toContain('hub 12 open')
})

test('hub cell: other cells are unchanged when it is absent (same band as a helper without the key)', async () => {
  const without = bandRows(withHelper({ hub: null }), NOCI, 200)
  const key = parseHelper(JSON.stringify(BASE))!
  expect(key.hub).toBeNull()
  expect(text(bandRows(withHelper({}), NOCI, 200))).toBe(text(without))
})

test('hub cell: parseHelper keeps a validated hub object and hides anything unusable', async () => {
  const p = (x: unknown) => parseHelper(JSON.stringify({ ...BASE, hub: x }))!.hub
  expect(p(HUB())).toEqual(HUB())
  expect(p({ ...HUB(), pins: 99 })!.pins).toBe(12) // pins never above open
  expect(p({ ...HUB(), top: { repo: 'a b', id: 'T20261203-000001', title: 'x' } })!.top).toBeNull() // odd repo: no top
  expect(p({ ...HUB(), top: { repo: 'alpha', id: 'nope', title: 'x' } })!.top).toBeNull()
  expect(p({ ...HUB(), pins: 0 })!.top).toBeNull()
  expect(p(HUB({ top: { repo: 'alpha', id: 'T20261203-000001', title: 'a\u001b[31mb\u009bc\u202ed' } }))!.top!.title).toBe('a [31mb c d')
  for (const bad of [null, 'x', 5, [], {}, { hub: 'ok' }, { hub: 'a b', open: 1, pins: 0 }, { hub: 'ok', open: -1, pins: 0 }, { hub: 'ok', open: 'x', pins: 0 }]) expect(p(bad)).toBeNull()
  expect(parseHelper(JSON.stringify(BASE))!.hub).toBeNull() // an older helper has no hub key
})

test('hub details: one HUB row with the hub name, counts and the top pin title', async () => {
  const snap = withHelper({ hub: HUB() }) as any
  const l = detailRows(snap, NOCI, 200, DETAIL_NOW).map(r => r.map(x => x.text).join(''))
  expect(l.some(x => x.includes('HUB') && x.includes('hub acme-hub · 12 open tasks · 3 pins · top alpha:T20261203-000001 alpha third'))).toBe(true)
  expect(detailRows(withHelper({ hub: null }) as any, NOCI, 200, DETAIL_NOW).some(r => r.map(x => x.text).join('').includes('HUB'))).toBe(false)
})


// ---- T20261216-917005: the AUTOPILOT progress line, the QUEUE emoji row and the section colours ----

const flat = (segs: Seg[]) => segs.map(x => x.text).join('')

test('glyphs: every emoji glyph of the AUTOPILOT and QUEUE rows is two columns wide (Emoji_Presentation), in the width math and the memoised charWidth', async () => {
  for (const g of ['🔁', ...Object.values(QUEUE_GLYPHS)]) {
    expect(displayWidth(g), g).toBe(2)
    expect(charWidth(g.codePointAt(0)!), g).toBe(2)
    expect(charWidth(g.codePointAt(0)!), `${g} again (memoised)`).toBe(2)
  }
  expect(displayWidth('✓ 8/24h ▲ 🔁26 AVG = 5.2/day')).toBe(28) // the tick is plain text: one column
  expect(displayWidth('📋 44 @main = 🟢30 🔗6 📚3 🔒2 🙋1')).toBe(34)
})

test('AP progress: the three forms, widest first, with the arrow, the estimate mark and the no-arrow case', async () => {
  const forms = (over = {}) => apStatsVariants({ ...AP, stats: { ...STATS, ...over } } as any)!.map(flat)
  expect(forms()).toEqual(['✓ 8/24h ▲ 🔁26 AVG = 5.2/day', '✓ 8▲/🔁26 AVG 5.2/d', '✓ 8▲'])
  expect(forms({ merged_24h: 3, trend: 'down' })).toEqual(['✓ 3/24h ▼ 🔁26 AVG = 5.2/day', '✓ 3▼/🔁26 AVG 5.2/d', '✓ 3▼'])
  expect(forms({ merged_24h: 5, avg_merged_24h: 5, trend: 'flat' })).toEqual(['✓ 5/24h 🔁26 AVG = 5.0/day', '✓ 5/🔁26 AVG 5.0/d', '✓ 5'])
  expect(forms({ approx: true, merged_24h: 3, cycles_24h: 4, trend: 'up' })).toEqual(['✓ ~3/24h 🔁4 AVG = 5.2/day', '✓ ~3/🔁4 AVG 5.2/d', '✓ ~3'])
  expect(apStatsVariants({ ...AP, stats: null } as any)).toBeNull()
  // the arrow keeps its theme colour in every form; the average is the dim tail
  for (const v of apStatsVariants({ ...AP, stats: STATS } as any)!) expect(v.find(x => x.text.includes('▲'))?.color).toBe('success')
  expect(apStatsVariants({ ...AP, stats: STATS } as any)![0]!.at(-1)).toMatchObject({ text: ' AVG = 5.2/day', dim: true })
})

test('AP progress: the band takes the form that fits, one step per boundary width, and a row never exceeds its width', async () => {
  const only = { ...NOCI, fields: ['ap'] }
  const row = (cols: number) => text(bandRows(apStats(), only, cols))
  // the stats cell alone is 29, 19 and 4 columns: find the width where each form is the one drawn
  expect(row(200)).toContain('✓ 8/24h ▲ 🔁26 AVG = 5.2/day')
  expect(row(70)).toContain('✓ 8▲/🔁26 AVG 5.2/d')
  expect(row(70)).not.toContain('AVG =')
  for (let cols = 200; cols >= 22; cols--) {
    for (const r of bandRows(apStats(), only, cols)) expect(displayWidth(text([r])), `at ${cols}`).toBeLessThanOrEqual(Math.max(20, cols - 2))
  }
})

test('AP progress (details): the AP trend stays on the stats row from 60 columns up (48 columns beside the label), below that it moves down whole', async () => {
  const snapT = trendFull() as any
  const want = '✓ 8/24h ▲ 🔁26 AVG = 5.2/day | AP 32 ▂▃▅▆▇▅* /wk'
  expect(displayWidth(want)).toBe(48)
  const at = (cols: number) => sections(detailLines(snapT, cols))['AUTOPILOT']!
  expect(at(200)).toEqual(['AP on 2/6h 3 loops ✓ 2 merged', want])
  expect(at(60)![1]).toBe(want) // 60 - 2 - 10 = 48 columns: exactly fits
  expect(at(59)).toEqual(['AP on 2/6h 3 loops ✓ 2 merged', '✓ 8/24h ▲ 🔁26 AVG = 5.2/day', 'AP 32 ▂▃▅▆▇▅* /wk']) // one column short: the trend moves down, whole
  // the working and claimed cell stays between the stats and the trend
  const claimed = withHelper({ autopilot: { ...AP, stats: STATS }, ci: null, queue: { ...AP_Q, apclaimed: 2 }, trend: { rows: TREND_ROWS } }) as any
  expect(sections(detailLines(claimed, 200))['AUTOPILOT']![1]).toBe('✓ 8/24h ▲ 🔁26 AVG = 5.2/day | working 0, claimed 2 | AP 32 ▂▃▅▆▇▅* /wk')
  // no width ever overflows, wide glyphs counted as two columns
  for (const snapshot of [snapT, claimed]) for (let cols = 200; cols >= 22; cols--) for (const l of detailLines(snapshot, cols)) expect(displayWidth(l), `at ${cols}`).toBeLessThanOrEqual(Math.max(20, cols - 2))
})

test('QUEUE: the details, band and narrow forms, zero parts dim, claimed and needs-a-human only above 0', async () => {
  const q = { total: 44, ready: 30, blocked: 6, epic: 3, claimed: 2, apclaimed: 0, needs: 1, branch: 'main' }
  const [long] = queueVariants(q, true)
  expect(flat(long!)).toBe('📋 44 @main = 🟢30 🔗6 📚3 🔒2 🙋1')
  expect(queueVariants(q, true).length).toBe(1)
  expect(queueVariants(q, false).map(flat)).toEqual(['📋44 🟢30 🔗6 📚3 🔒2 🙋1', '📋30/44'])
  expect(queueVariants({ ...q, claimed: 0, needs: 0, branch: undefined }, false).map(flat)).toEqual(['📋44 🟢30 🔗6 📚3', '📋30/44'])
  expect(flat(queueVariants({ ...q, claimed: 0, needs: 0, branch: undefined, fallback: true }, true)[0]!)).toBe('📋 44 @wt = 🟢30 🔗6 📚3')
  expect(queueVariants({ ...q, claimed: 0, needs: 0, branch: undefined, fallback: true }, false).map(flat)).toEqual(['📋44@wt 🟢30 🔗6 📚3', '📋30/44@wt'])
  // colours: ready is green above 0 and never dim; the other zero parts are dim, none is coloured
  const zero = queueVariants({ ...q, ready: 0, blocked: 0, epic: 0, claimed: 0, needs: 0 }, true)[0]!
  expect(zero.find(x => x.text === '🟢0')).toMatchObject({ dim: false })
  expect(zero.find(x => x.text === '🟢0')?.color).toBeUndefined()
  expect(zero.filter(x => x.text.startsWith('🔗') || x.text.startsWith('📚')).every(x => x.dim === true && x.color === undefined)).toBe(true)
  expect(queueVariants(q, true)[0]!.find(x => x.text === '🟢30')?.color).toBe('success')
  expect(queueVariants(q, false)[1]![0]!.color).toBe('success')
  expect(queueVariants({ ...q, ready: 0 }, false)[1]![0]!.color).toBeUndefined()
})

test('QUEUE: the band shrinks from the full to the ready/total form at its boundary width and no row exceeds its width', async () => {
  const q = { ...QUEUE, claimed: 2, needs: 1 }
  const only = { ...NOCI, fields: ['queue'] }
  const row = (cols: number) => text(bandRows(withHelper({ queue: q }) as any, only, cols))
  // the full band form is 25 columns; the band has one column of padding each side
  expect(displayWidth('📋44 🟢30 🔗6 📚3 🔒2 🙋1')).toBe(25)
  expect(row(27)).toBe('📋44 🟢30 🔗6 📚3 🔒2 🙋1')
  expect(row(26)).toBe('📋30/44')
  for (let cols = 200; cols >= 22; cols--) for (const r of bandRows(withHelper({ queue: q }) as any, only, cols)) expect(displayWidth(text([r])), `at ${cols}`).toBeLessThanOrEqual(Math.max(20, cols - 2))
  // details: wide, then wrapped at its spaces, no row above its width
  for (let cols = 200; cols >= 22; cols--) for (const l of detail(withHelper({ queue: { ...q, branch: 'main' } }) as any, cols)) expect(displayWidth(l), `at ${cols}`).toBeLessThanOrEqual(Math.max(20, cols - 2))
})

test('details groups: every row is tagged with its group, the label column is not tinted', async () => {
  const items = [{ ts: '1731500000.123456', run: '123456', workflow: 'build.yml', state: 'reported', age: 45 }]
  const s = fullSnap({ rateUsed: 42 }) as any
  s.helper = { ...s.helper, rca: { total: 5, done: 3, unhandled: 1, items }, issues: { open: 12, undelivered: 7 }, hub: { hub: 'acme-hub', open: 12, pins: 3, top: null }, queue: AP_Q, plugin: PLUGIN_NEW, ci: { state: 'passing', at: Math.floor(DETAIL_NOW / 1000) - 7200 } }
  const GROUP: Record<string, string> = { CI: 'top', RCA: 'top', SUPPORT: 'top', CLONE: 'repo', HUB: 'repo', QUEUE: 'repo', AUTOPILOT: 'repo', SESSION: 'session', WORK: 'session', RELEASE: 'session', LEDGER: 'session' }
  const blocks = detailBlocksAt(s, CI, 400, DETAIL_NOW)
  expect(blocks.some(b => b.group === undefined)).toBe(false) // every row has a group
  expect(text(blocks.map(b => b.row))).not.toMatch(/─ (session|repo) ─/)
  const labelled = blocks.filter(b => GROUP[b.row[0]!.text.trimEnd()])
  expect(labelled.map(b => b.row[0]!.text.trimEnd())).toEqual(Object.keys(GROUP))
  for (const b of labelled) expect(b.group, b.row[0]!.text).toBe(GROUP[b.row[0]!.text.trimEnd()])
  // a continuation row (blank label) belongs to the group of the row above it; groups come in order top, repo, session
  let g = 'top'
  for (const b of blocks) {
    const label = GROUP[b.row[0]!.text.trimEnd()]
    if (label) g = label
    expect(b.group, text([b.row])).toBe(g)
  }
  expect(blocks.map(b => b.group).filter((x, i, a) => a.indexOf(x) === i)).toEqual(['top', 'repo', 'session'])
  // the label column is the plain look: bold on the first line, dim blank on a continuation, never a colour
  for (const b of blocks) expect(b.row[0]!.color, b.row[0]!.text).toBeUndefined()
})

test('retro look: amber for the top and session (lower) groups, green for the repo (middle) group; the band is green with amber warnings and failures', async () => {
  expect(RETRO).toEqual({ amber: '#c08030', green: '#33ff33' })
  expect(DETAIL_COLOR).toEqual({ top: '#c08030', repo: '#33ff33', session: '#c08030' })
  expect(bandTextColor('warning')).toBe(RETRO.amber)
  expect(bandTextColor('error')).toBe(RETRO.amber)
  for (const c of ['success', 'cyan', 'inactive', 'suggestion', undefined]) expect(bandTextColor(c)).toBe(RETRO.green)
  // bold is the glow, dim cells stay normal weight, an alert cell is underlined; no other style prop is ever produced
  expect(retroProps({ text: 'x' }, RETRO.green)).toEqual({ color: '#33ff33', bold: true })
  expect(retroProps({ text: 'x', dim: true }, RETRO.green)).toEqual({ color: '#33ff33', bold: false })
  expect(retroProps({ text: 'x', alert: true, bold: true }, RETRO.amber)).toEqual({ color: '#c08030', bold: true, underline: true })
  // NO_COLOR: the same look minus the colour; bold (the glow) and the underline stay
  expect(retroProps({ text: 'x' }, undefined)).toEqual({ bold: true })
  expect(retroProps({ text: 'x', alert: true, bold: true }, undefined)).toEqual({ bold: true, underline: true })
})

test('nightly on the CI row (T20261220-125644): right after the CI cell, same text and colours; main row without it; fallbacks keep it somewhere', async () => {
  const s: any = withHelper({ nightly: { red: 14, green: 16, strip: '++-.+-+' } })
  const rows = bandRows(s, CI, 200)
  expect(text(rows.slice(0, 1))).toMatch(/^CI \(nightly\.yml\) ✗ failing 10-26 \(\d+[dh] ago\) │ nightly \+\+-\.\+-\+ · 30d: ✓ 16 ✗ 14$/)
  expect(text(rows.slice(1))).not.toContain('nightly ++')
  const top = rows[0]!
  expect(top.filter(x => x.text === '-').every(x => x.color === 'error')).toBe(true)
  expect(top.find(x => x.text === ' 16')!.color).toBe('success')
  expect(top.some(x => x.text.startsWith('nightly ') && x.alert)).toBe(false)
  // no CI configured: the nightly stays in the main row
  expect(text(bandRows(s, NOCI, 200))).toContain('nightly ++-.+-+ · 30d: ✓ 16 ✗ 14')
  // narrow: the nightly shrinks first and stays visible (on the CI row down to ~24 columns, below that the main row, which may drop it as before)
  for (let w = 200; w >= 40; w--) {
    const r = bandRows(s, CI, w)
    expect(text(r)).toContain('nightly ++')
    if (text(r.slice(0, 1)).includes('nightly ++')) expect(text(r.slice(1))).not.toContain('nightly ++')
  }
  expect(text(bandRows(s, CI, 100).slice(0, 1))).toMatch(/failing.*nightly \+\+-\.\+-\+/)
})

test('usage mode (T20261220-125644, T20261221-292787): DAY and WEEK are drawn in full or not at all, the mode cell is never dropped', () => {
  const day = { used: 50, p: 5, cell: 5, fill: 5, colour: 'GREEN', runout_h: 1.5 }
  const week = { used: 10, p: 10, cell: 10, fill: 1, colour: 'GREEN' }
  const snap: any = { ...usageSnap(9000, 50), ...weekSnap(HALF_WEEK, 10), helper: { usage_mode: MODE(day, week) } }
  const wide = text(rateBand(snap, 200))
  expect(wide).toMatch(/^mode 🟢 G\nDAY .*\|\| WEEK [^|]*$/)
  expect(text(rateBand(snap, 40))).toBe('mode 🟢 G')
  const full = wide.split('\n')[1]!
  for (let w = 22; w <= 160; w++) expect([w, text(rateBand(snap, w))]).toEqual([w, w - 2 >= displayWidth(full) ? wide : 'mode 🟢 G'])
  expect(usageRow(fullSnap(snap) as any, 5, RATE_NOW)).toEqual([])
  const red: any = { ...snap, helper: { usage_mode: MODE({ ...day, colour: 'RED' }, week) } }
  const narrow = rateBand(red, 30)
  expect(text(narrow)).toBe('mode 🔴 R')
  expect(narrow.flat()[0]?.alert).toBe(true)
})

// --- the local lane: band cell and details LOCAL row (T20261223-305198) ---

const LANE = { up: true, model: 'stub:1b', memory: 24 * 1024 ** 3, others: 0, pressure: 1, running: [], queued: [], doneToday: 0, claudeToday: 0, failedToday: 0, tokensToday: 0, failedRecent: false }
const rawLane = (done: number, failed: number, claude: number) => ({ up: true, model: 'stub:1b', done_today: done, failed_today: failed, claude_today: claude })
const laneBand = (lane: object | null, cols = 200) => text(bandRows(withHelper({ local: lane }) as any, DEFAULTS, cols, DETAIL_NOW))
const laneRow = (lane: object | null, cols = 240) => detailRows(withHelper({ local: lane }) as any, DEFAULTS, cols, DETAIL_NOW).map(r => r.map(x => x.text).join('')).filter(l => l.startsWith('LOCAL'))
const laneSegs = (lane: object) => bandRows(withHelper({ local: lane }) as any, DEFAULTS, 200, DETAIL_NOW).flat().filter(x => x.text.startsWith('🦙') || x.text === '!')
const JOB = { job: 9, title: 'find handler', minutes: 3 }

test('local cell: running jobs show the llama and their count in green; idle with a loaded model the llama alone, dim', async () => {
  expect(laneSegs({ ...LANE, running: [JOB, JOB] })).toEqual([{ text: '🦙 2', color: 'success' }])
  expect(laneSegs(LANE)).toEqual([{ text: '🦙', dim: true }])
})

test('local cell: no cell without a loaded model, with Ollama down or not yet asked, or with the switch off', async () => {
  for (const lane of [{ ...LANE, model: '' }, { ...LANE, up: false }, { ...LANE, up: null }, null]) expect(laneBand(lane)).not.toContain('🦙')
  const off = { ...DEFAULTS, fields: DEFAULTS.fields.filter(f => f !== 'local') }
  expect(text(bandRows(withHelper({ local: { ...LANE, running: [JOB] } }) as any, off, 200, DETAIL_NOW))).not.toContain('🦙')
})

test('local cell: a failure in the last hour adds a red mark, also when nothing runs and Ollama is down', async () => {
  const mark = { text: '!', color: 'error', bold: true }
  expect(laneSegs({ ...LANE, running: [JOB], failedRecent: true })).toEqual([{ text: '🦙 1', color: 'success' }, mark])
  expect(laneSegs({ ...LANE, up: false, model: '', failedRecent: true })).toEqual([{ text: '🦙' }, mark])
})

test('local cell: it follows the mode cell and goes early on a narrow row, before the mode', async () => {
  const s = withHelper({ local: { ...LANE, running: [JOB] }, usage_mode: MODE({ label: 'DAY', known: true, used: 40, p: 9, cell: 9, fill: 4, colour: 'AMBER' }) }) as any
  const wide = text(bandRows(s, DEFAULTS, 200, DETAIL_NOW))
  expect(wide).toMatch(/mode 🟡 A │ 🦙 1/)
  const narrow = text(bandRows(s, DEFAULTS, 30, DETAIL_NOW))
  expect(narrow).toContain('mode 🟡 A')
  expect(narrow).not.toContain('🦙')
})

test('local row: short model and whole G, running and queued with a glyph, done, tokens', async () => {
  const lane = { ...LANE, model: 'qwen4:35b-a3b-nvfp4', running: [JOB], queued: [{ job: 10, title: 'read files', minutes: 1 }, { job: 11, title: 'more', minutes: 0 }], doneToday: 9, tokensToday: 520_400 }
  const row = laneRow(lane)[0]!
  expect(row.replace(/^LOCAL +/, '')).toBe('qwen4 24G | ▶ r9 find handler 3m | ⏳ 2 r10 read files | ✓ 9 | local 100% | 520k tok')
  expect(laneRow({ ...LANE, running: [JOB, { job: 12, title: 'other', minutes: 0 }] })[0]).toContain('▶ r9 find handler 3m +1')
  expect(laneRow({ ...LANE, others: 1 })[0]).toContain('stub 24G (+1)')
})

test('local row: the share of the jobs that went local today, none when nothing ran', async () => {
  expect(laneRow({ ...LANE, doneToday: 3, failedToday: 1, claudeToday: 6 })[0]).toContain('local 33%') // a failed job did no work locally
  expect(laneRow({ ...LANE, failedToday: 2, claudeToday: 2 })[0]).toContain('local 0%')
  expect(laneRow({ ...LANE, failedToday: 2 })[0]).not.toContain('%')
  expect(laneRow({ ...LANE, claudeToday: 2 })[0]).toContain('local 0%')
  expect(laneRow({ ...LANE, doneToday: 2 })[0]).toContain('local 100%')
  expect(laneRow(LANE)[0]).not.toContain('%')
  expect(laneRow({ ...LANE, doneToday: 2, claudeToday: null })[0]).not.toContain('%')
  expect(parseHelper(JSON.stringify({ ...JSON.parse(HELPER), local: rawLane(1, 0, 3) }))!.local!.claudeToday).toBe(3)
})

test('local row: Ollama down only when down, idle without a model, failed only above 0 (red), memory pressure red, no row without data', async () => {
  expect(laneRow(LANE)[0]).not.toContain('Ollama')
  expect(laneRow(LANE)[0]).not.toContain('✗')
  expect(laneRow({ ...LANE, up: false })[0]).toContain('Ollama down')
  expect(laneRow({ ...LANE, model: '', memory: null })[0]).toContain('idle')
  expect(laneRow({ ...LANE, model: '', memory: null, running: [JOB] })[0]).not.toContain('idle')
  const rows = detailRows(withHelper({ local: { ...LANE, pressure: 2, doneToday: 3, failedToday: 1 } }) as any, DEFAULTS, 240, DETAIL_NOW).flat()
  expect(rows.find(x => x.text === '! memory pressure')?.color).toBe('error')
  expect(rows.find(x => x.mark === 'fail')?.text).toBe('✗')
  expect(rows[rows.findIndex(x => x.mark === 'fail') + 1]).toMatchObject({ text: ' 1', color: 'error' }) // the count beside it
  expect(laneRow(null)).toEqual([])
})

test("local row: no why and no cause in it, even from a helper that still hands causes over", async () => {
  const drawn = (extra: object) => laneRow(parseHelper(JSON.stringify({ ...JSON.parse(HELPER), local: { ...rawLane(1, 0, 4), ...extra } }))!.local)[0]!
  const row = drawn({ causes_today: { class: 3, 'no-local-step': 1 } })
  expect(row.replace(/^LOCAL +/, '')).toBe('stub | ✓ 1 | local 20%')
  expect(row).toBe(drawn({}))
  expect(LEGEND.find(g => g.name === 'LOCAL')!.entries.map(x => x.glyph)).not.toContain('why')
})

test('local data from the helper: untrusted values are cleaned, anything unusable is null', async () => {
  const parsed = (local: unknown) => parseHelper(JSON.stringify({ ...JSON.parse(HELPER), local }))!.local
  expect(parsed({ up: true, model: 'a\u0007b', memory: -1, others: 'x', pressure: 4, running: [{ job: 'r', title: 'x'.repeat(100), minutes: -3 }, 5], done_today: 2.7, failed_recent: 'yes' })).toEqual(
    { up: true, model: 'ab', memory: null, others: 0, pressure: 4, running: [{ job: null, title: 'x'.repeat(60), minutes: 0 }], queued: [], doneToday: 2, failedToday: 0, claudeToday: null, tokensToday: 0, failedRecent: false })
  for (const bad of [null, undefined, 'x', 7, []]) expect(parsed(bad)).toBeNull()
})

test('local row: every job is counted, the first is named', async () => {
  const jobs = Array.from({ length: 15 }, (_, i) => ({ job: i + 1, title: 't', minutes: 0 }))
  const parsed = parseHelper(JSON.stringify({ ...JSON.parse(HELPER), local: { up: true, queued: jobs } }))!.local!
  expect(parsed.queued.length).toBe(15)
  expect(laneRow({ ...LANE, queued: jobs })[0]).toContain('⏳ 15 r1 t |')
})

// --- one pair of marks in the whole HUD (T20261226-246737) ---

const BOXED_OR_OTHER = /[\u2705\u274C\u274E\u2714\u2716\u2718\u2611\u2612\u2715\u{1F5F8}\u{1F5F4}]/u

test('marks: success is the one tick and failure the one cross, each its own segment, in every row at every width', async () => {
  const helper = { ...fullSnap().helper, ci: { state: 'failing', at: RUN_AT }, nightly: { red: 14, green: 16, strip: '+-++.-+' }, plugin: PLUGIN_LATEST,
    autopilot: { ...AP, stats: STATS }, local: { ...LANE, doneToday: 9, failedToday: 1, claudeToday: 3 },
    bus: { ...BUSSET, others: [{ name: 'ops', seen: 0, alive: false }] } }
  const passing = { ...helper, ci: { state: 'passing', at: RUN_AT } }
  const seen = new Set<string>()
  for (const h of [helper, passing]) {
    for (const cols of [300, 140, 90, 60, 40]) {
      for (const rows of [bandRows(withHelper(h) as any, CI, cols, DETAIL_NOW), detailRows(withHelper(h) as any, CI, cols, DETAIL_NOW)]) {
        for (const seg of rows.flat()) {
          expect(BOXED_OR_OTHER.test(seg.text), seg.text).toBe(false)
          if (seg.mark) {
            expect([seg.text, seg.mark]).toEqual(seg.mark === 'ok' ? ['✓', 'ok'] : ['✗', 'fail'])
            seen.add(seg.mark)
          } else expect(/[✓✗]/.test(seg.text), seg.text).toBe(false)
        }
      }
    }
  }
  expect([...seen].sort()).toEqual(['fail', 'ok'])
  expect(displayWidth('✓✗')).toBe(2) // plain text characters: one column each
})

test('marks: green tick and red cross, the same two colours everywhere; the colours of the text are unchanged', () => {
  expect(MARK_COLOR).toEqual({ ok: RETRO.green, fail: '#ff4444' })
  expect(bandTextColor('error')).toBe(RETRO.amber) // no red is about text
})

test('marks: counts read `✓ 9 ✗ 1`, a zero count of failures is left out, and a cut row does not paint the ellipsis', () => {
  expect(laneRow({ ...LANE, doneToday: 9, failedToday: 1 })[0]).toContain('✓ 9 ✗ 1')
  expect(laneRow({ ...LANE, doneToday: 9 })[0]).not.toContain('✗')
  expect(fitSegs([{ text: '✓', mark: 'ok' }, { text: ' 9 jobs done' }], 2)).toEqual([{ text: '✓', mark: 'ok' }, { text: '…' }])
})

// --- a usage window set back within one reset time (T20261229-272826) ---

test('stampUsage: a reading is new when it changed, appeared, or the session cost grew; the first look has no age', () => {
  const at = (u: number | null, r: number | null = 1000) => ({ rate7Used: u, rate7ResetsAt: r })
  const first = stampUsage(null, at(74), 1, 500)
  expect([first.seven, first.five]).toEqual([{ used: 74, resets: 1000, asOf: 0 }, null])
  expect(stampUsage(first, at(74), 1, 600).seven!.asOf).toBe(0) // the engine repeats it: no news
  expect(stampUsage(first, at(74), 1.2, 600.9).seven!.asOf).toBe(600) // a response confirmed it
  expect(stampUsage(stampUsage(first, at(74), 1.2, 600), at(74), 1.2, 900).seven!.asOf).toBe(600) // a later repeat keeps that time
  expect(stampUsage(first, at(74), null, 600).seven!.asOf).toBe(0) // no cost figure: nothing confirms
  expect(stampUsage(stampUsage(first, at(74), null, 600), at(74), 1.2, 650).seven!.asOf).toBe(650) // a look without a figure keeps the last one
  expect(stampUsage(first, at(4), 1, 700).seven).toEqual({ used: 4, resets: 1000, asOf: 700 }) // set back
  expect(stampUsage(first, at(74, 2000), 1, 700).seven!.asOf).toBe(700) // another window
  expect(stampUsage(first, at(null, null), 1, 700).seven).toBeNull()
  const empty = stampUsage(null, at(null, null), null, 500)
  expect(stampUsage(empty, at(12), null, 800).seven!.asOf).toBe(800) // appeared while we looked
  const both = stampUsage(null, { rateUsed: 80, rateResetsAt: 900, ...at(74) }, 1, 500)
  expect(stampUsage(both, at(74), 1, 900).seven!.asOf).toBe(0) // the other window going away is no news for this one
})

const modeWeek = (over: object) => ({ helper: { usage_mode: { mode: 'GREEN', windows: [{ label: 'WEEK', known: true, used: 4, p: 10, cell: 10, fill: 0.4, colour: 'GREEN', ...over }] } } })
const weekOf = (snap: object) => rateWindows({ ...EMPTY, ...snap } as any, RATE_NOW).find(w => w.label === '7d')!

test('rateWindows: the accepted reading of the cache wins over an idle session\'s older one, not over a newer one', () => {
  const resets = RATE_NOW / 1000 + 86400
  const idle = { rate7Used: 74, rate7ResetsAt: resets, rate7AsOf: 100 }
  expect(weekOf({ ...idle, ...modeWeek({ resets, as_of: 200 }) }).used).toBe(4)
  expect(weekOf({ ...idle, rate7AsOf: 300, ...modeWeek({ resets, as_of: 200 }) }).used).toBe(74)
  expect(weekOf({ ...idle, ...modeWeek({ resets: RATE_NOW / 1000 - 5, as_of: 200 }) }).used).toBe(74) // an expired cache window says nothing
  expect(weekOf({ ...modeWeek({ resets, as_of: 200 }) }).used).toBe(4) // a session with no reading yet
})

test('before the first engine reading, a window set back shows the newest log sample, not the highest', () => {
  const resets = RATE_NOW / 1000 + 18000 - 3660
  const log = { r: resets, s: [{ t: resets - 18000, u: 74 }, { t: resets - 18000 + 3600, u: 4 }] }
  expect(usageText(withRounds({}, [log]))).toContain(' 4% ')
})

test('parseHelper keeps the times of a usage-mode window', () => {
  const win = { label: 'WEEK', known: true, used: 4, p: 10, cell: 10, fill: 0.4, colour: 'GREEN', resets: 2000, as_of: 1500 }
  const got = parseHelper(JSON.stringify({ branch: 'main', usage_mode: { mode: 'GREEN', windows: [win] } }))!
  expect(got.usage_mode!.windows[0]).toMatchObject({ resets: 2000, as_of: 1500 })
})

test('neither the band nor details says since when a reading is unchanged (usage-mode.sh --explain does)', () => {
  const r5 = RATE_NOW / 1000 + 7200
  const r7 = RATE_NOW / 1000 + 86400
  // what usage-mode.sh --json hands over for two readings that stayed through hours of requests
  const win = (label: string, resets: number) => ({ label, known: true, used: 4, p: 10, cell: 10, fill: 0.4, colour: 'GREEN', resets, as_of: 1, since: RATE_NOW / 1000 - 7200, stuck: true })
  const helper = parseHelper(JSON.stringify({ branch: 'main', usage_mode: { mode: 'GREEN', windows: [win('DAY', r5), win('WEEK', r7)] } }))!
  const s = fullSnap({ rateUsed: 4, rateResetsAt: r5, rate7Used: 4, rate7ResetsAt: r7, helper }) as any
  expect(text(detailRows(s, NOCI, 300, RATE_NOW))).toMatch(/DAY  .*\n.*WEEK /) // the two rows the text was on are drawn
  for (const cols of [40, 80, 120, 300]) {
    const drawn = [text(bandRows(s, NOCI, cols, RATE_NOW)), text(detailRows(s, NOCI, cols, RATE_NOW)), compactLine(s, NOCI)].join(' ')
    expect(drawn.replace(/\s+/g, ' ')).not.toMatch(/reading unchanged|unchanged since|although requests/)
  }
})

// --- a plan without a five-hour limit: DAY says unlimited (T20270101-343739) ---

const WEEK_ONLY = { mode: 'GREEN', dayUnlimited: true, windows: [{ label: 'WEEK', known: true, used: 30, p: 10, cell: 10, fill: 3, colour: 'GREEN' }] }
/** A weekly reading, no five-hour one, and usage-mode.sh saying the plan has no five-hour limit. */
const noDayLimit = (over: object = {}, um: object = WEEK_ONLY) => ({ ...weekSnap(HALF_WEEK, 30), helper: { usage_mode: um }, ...over }) as any
const dayRow = (s: any) => clockless([usageRow(s, 200, RATE_NOW)])
const WEEK_PART = '|| WEEK ···▃··· ███░░░░░░$ 30% ↻CLOCK'

test('no five-hour limit: DAY says unlimited in the healthy colour, with no strip, bar, percent, reset or `$`', () => {
  expect(dayRow(noDayLimit())).toBe(`DAY unlimited ${WEEK_PART}`)
  expect(usageRow(noDayLimit(), 200, RATE_NOW).slice(0, 2)).toEqual([{ text: 'DAY ' }, { text: 'unlimited', color: 'success' }])
})

test('no five-hour limit: an expired five-hour reading and the last round of the log bring nothing back', () => {
  const expired = RATE_NOW / 1000 - 5
  const old = withRounds({ rateUsed: 88, rateResetsAt: expired }, [EARLIER(expired, [1, 4, 5, 6, 6])]) as any
  const s = noDayLimit({ rateUsed: 88, rateResetsAt: expired })
  expect(dayRow({ ...s, helper: { usage_mode: WEEK_ONLY, rate_rounds: old.helper.rate_rounds } })).toBe(`DAY unlimited ${WEEK_PART}`)
})

test('no five-hour limit: a five-hour number always wins', () => {
  expect(dayRow(noDayLimit(usageSnap(3660, 30, lv([0]))))).toBe(`DAY ▁▃··· ███░░░░░░$ 30% ↻CLOCK ${WEEK_PART}`)
  expect(dayRow(noDayLimit({ rateUsed: 42, rateResetsAt: null }))).toBe(`DAY 42% used ${WEEK_PART}`)
  // the log's newest window while its reset is still ahead is a number too
  const resets = RATE_NOW / 1000 + 18000 - 3660
  const s = noDayLimit()
  expect(dayRow({ ...s, helper: { usage_mode: WEEK_ONLY, rate_rounds: { five_hour: [EARLIER(resets, [2, 3])], seven_day: [] } } })).toMatch(/^DAY \S{5} \S{10} 39% ↻CLOCK \|\| WEEK /)
})

test('no five-hour limit: without the word of usage-mode.sh, or without a live weekly reading, nothing is claimed', () => {
  const { dayUnlimited: _, ...plain } = WEEK_ONLY
  expect(dayRow(noDayLimit({}, plain))).toBe(`DAY -- ${WEEK_PART}`)
  expect(dayRow(noDayLimit({ rate7ResetsAt: RATE_NOW / 1000 - 5 }))).toBe('DAY -- || WEEK ······· --')
  expect(usageRow(noDayLimit({ rate7Used: null, rate7ResetsAt: null }, { ...WEEK_ONLY, windows: [] }), 200, RATE_NOW)).toEqual([])
})

test('no five-hour limit: /hud details and the VS Code status line say the same word', () => {
  const s = noDayLimit({ ctxLeft: 64 })
  for (const cols of [400, 80, 40]) {
    const line = detailR(s, cols).find(l => l.includes('DAY'))!
    expect(line).toMatch(/DAY {2}unlimited$/)
  }
  // the CONTEXT row keeps its `│` under the one after the WEEK percent
  const lines = detailR(noDayLimit({ ctxLeft: 64, helper: { usage_mode: WEEK_ONLY, last_input_at: RATE_NOW / 1000 - 60 } }), 200)
  const week = lines.find(l => / WEEK /.test(l))!
  expect(lines.find(l => l.includes('CONTEXT'))!.indexOf('│')).toBe(week.indexOf('│', week.indexOf('│') + 1))
  const live = { rate7Used: 30, rate7ResetsAt: Math.floor(Date.now() / 1000) + 3 * 86400, helper: { usage_mode: WEEK_ONLY } }
  expect(compactLine(fullSnap(live) as any, { ...CI, fields: ['rate'] } as any)).toContain('DAY unlimited || WEEK ')
})

test('no five-hour limit: parseHelper takes the mark from DAY only, and only a true one', () => {
  const parse = (w: object) => parseHelper(JSON.stringify({ branch: 'main', usage_mode: { mode: 'GREEN', windows: [w] } }))!.usage_mode
  expect(parse({ label: 'DAY', known: false, used: null, unlimited: true })).toEqual({ mode: 'GREEN', windows: [], dayUnlimited: true })
  expect(parse({ label: 'DAY', known: false, unlimited: 'yes' })).toEqual({ mode: 'GREEN', windows: [] })
  expect(parse({ label: 'WEEK', known: false, unlimited: true })).toEqual({ mode: 'GREEN', windows: [] })
})
