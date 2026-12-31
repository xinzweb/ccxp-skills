import { expect, test } from 'claude-code/testing'

import { LAST_ROUND_GRAY } from './fill'
import { USER_TEXT_COLOR } from './config'
import { SCOPE_USER, VERSION_SHOW, WRITE } from './configure'
import { formatResetShort } from './model'

const HELPER = JSON.stringify({
  repo: 'proj',
  task_id: 'T20261021-354035',
  task_title: 'Decouple',
  branch: 'main',
  worktree: '',
  autopilot: null,
  ledger: null,
  ci: { state: 'failing', at: 0 },
  last_input_at: 0,
})
const HELPER_AP = JSON.stringify({ ...JSON.parse(HELPER), autopilot: { status: 'running', prefix: '[r]', elapsed_hr: 1, requested_hr: 4, stuck: 0, cycle: 2, last_outcome: '', last_task: '', stuck_reason: '', stop_reason: '', merged: 1, next_wake_at: 0 } })

type World = {
  cfg?: string
  projectCfg?: string
  help?: string
  helper?: { exitCode: number; stdout: string } | 'throw'
  writes: { path: string; text: string }[]
  runs: string[][]
  cwds: string[]
  now?: number
  cwd?: string
  root?: string
  helperByCwd?: Record<string, string>
  stdins: string[]
  statuses: (string | undefined)[]
  /** the user file is there but reading it fails */
  unreadable?: boolean
  theme?: string
  noColor?: boolean
  usage?: unknown
  /** stdout of the hud-rate-cache.sh history verb */
  history?: string
  /** stdout of the hud-rate-cache.sh history-week verb */
  historyWeek?: string
}

// Stands for the engine beneath the mod: every hook here answers `{ value }`.
function world($: any, on: any, w: World) {
  on('env.get', (_: any, e: any) => ({ value: e.name === 'HOME' ? '/home/u' : e.name === 'NO_COLOR' && w.noColor ? '1' : undefined }))
  on('session.root', () => ({ value: w.root ?? '/proj' }))
  on('session.cwd', () => ({ value: w.cwd ?? '/proj' }))
  on('session.id', () => ({ value: 'sess1' }))
  on('fs.read', (_: any, e: any) => {
    if (e.path === '/home/u/.claude/ccxp-hud.json' && w.cfg !== undefined) return { value: w.cfg }
    if (e.path === '/proj/.claude/ccxp-hud.json' && w.projectCfg !== undefined) return { value: w.projectCfg }
    if (e.path.endsWith('/hud/HELP.md') && w.help !== undefined) return { value: w.help }
    throw new Error('ENOENT')
  })
  on('fs.exists', (_: any, e: any) => ({ value: e.path === '/home/u/.claude/ccxp-hud.json' && (w.cfg !== undefined || w.unreadable === true) }))
  on('fs.write', (_: any, e: any) => {
    w.writes.push({ path: e.path, text: e.text })
    // Reads see what was written, as on a real disk.
    if (e.path.endsWith('ccxp-hud.json')) w.cfg = e.text
    return { value: undefined }
  })
  on('process.run', (_: any, e: any) => {
    w.runs.push([...e.argv])
    w.stdins.push(String(e.init?.stdin ?? e.stdin ?? ''))
    w.cwds.push(e.init?.cwd)
    if (w.helper === 'throw') throw new Error('boom')
    if (w.history !== undefined && e.argv.includes('history')) return { value: { exitCode: 0, stdout: w.history, stderr: '' } }
    if (w.historyWeek !== undefined && e.argv.includes('history-week')) return { value: { exitCode: 0, stdout: w.historyWeek, stderr: '' } }
    if (w.helperByCwd?.[e.init?.cwd]) return { value: { exitCode: 0, stdout: w.helperByCwd[e.init?.cwd], stderr: '' } }
    return { value: w.helper ?? { exitCode: 0, stdout: HELPER, stderr: '' } }
  })
  on('agent.list', () => ({ value: [{ status: 'running' }, { status: 'failed' }] }))
  on('session.usage', () => ({ value: w.usage ?? { startedAt: 0, context: { window: 200000, percent: 36 }, rateLimits: [] } }))
  on('clock.now', () => ({ value: w.now ?? 1_000_000 }))
  on('clock.every', () => ({ value: undefined }))
  on('command.register', () => ({ value: { command: 'hud' } }))
  on('ui.status', (_: any, e: any) => {
    w.statuses.push(e.text)
    return { value: undefined }
  })
  on('session.start', (_: any, e: any) => ({ cwd: e.cwd }))
  on('config.list', () => ({ value: w.theme === undefined ? [] : [{ key: 'theme', value: w.theme }] }))
  // The engine's own drawing of every site the mod hooks.
  on('ui.render', ($: any, e: any) => {
    const { Text } = $.ui.resolve(e)
    return <Text>engine</Text>
  })
}

const fresh = (): World => ({ writes: [], runs: [], cwds: [], statuses: [], stdins: [] })

const START = { cwd: '/proj', surface: 'terminal', isInteractive: true } as const

const USER = (kind: string) =>
  ({
    plugin: 'ccxp-skills',
    component: 'UserMessage',
    surface: 'terminal',
    props: { text: 'fix the thing', origin: { kind }, isExpanded: false },
  }) as any

const BAND = (columns: number) =>
  ({
    plugin: 'ccxp-skills',
    component: 'AbovePrompt',
    surface: 'terminal',
    props: { hasSurvey: false, isWorking: false, maxRows: 10, bodyColumns: columns, scroll: { offset: 0, bodyRows: 10 } },
  }) as any

async function drawsEngine(ui: any) {
  return (await ui.find({ type: 'Text', text: /^engine$/ })) !== undefined && (await ui.find({ type: 'Box' })) === undefined
}

test('default (no config file): a composer row is wrapped, a task-notification row is passed through', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const mine = await $.ui.mount(USER('composer'))
  expect(await drawsEngine(mine)).toBe(false)
  expect(await mine.find({ type: 'Text', text: /engine/ })).toBeDefined()
  expect(await mine.find({ type: 'Text', color: USER_TEXT_COLOR })).toBeDefined()
  await mine.unmount()
  const note = await $.ui.mount(USER('task-notification'))
  expect(await drawsEngine(note)).toBe(true)
  await note.unmount()
})

test('desktop rows keep the engine drawing (its own frame)', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const ui = await $.ui.mount({ ...USER('composer'), surface: 'desktop' })
  expect(await drawsEngine(ui)).toBe(true)
  await ui.unmount()
})

test('enabled:false: every hook is a pass-through, no band, no process run, no "on" heartbeat', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"enabled": false}'
  world($, on, w)
  await $.session.start(START)
  const row = await $.ui.mount(USER('composer'))
  expect(await drawsEngine(row)).toBe(true)
  await row.unmount()
  const band = await $.ui.mount(BAND(140))
  expect(await drawsEngine(band)).toBe(true)
  await band.unmount()
  expect(w.runs).toEqual([])
  const beats = w.writes.filter(x => x.path.includes('hud-active'))
  expect(beats.some(x => x.text === 'on\n')).toBe(false)
  // A heartbeat left "on" by an earlier instance is overwritten with "off".
  expect(beats.every(x => x.text === 'off\n')).toBe(true)
})

test('userMessage:false switches only the prompt styling off; the band still draws', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"userMessage": false}'
  world($, on, w)
  await $.session.start(START)
  const row = await $.ui.mount(USER('composer'))
  expect(await drawsEngine(row)).toBe(true)
  await row.unmount()
  const band = await $.ui.mount(BAND(140))
  expect(await band.find({ type: 'Text', text: /proj/ })).toBeDefined()
  await band.unmount()
})

test('band:false switches only the band off; prompt styling stays', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"band": false}'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(140))
  expect(await drawsEngine(band)).toBe(true)
  await band.unmount()
  const row = await $.ui.mount(USER('composer'))
  expect(await drawsEngine(row)).toBe(false)
  await row.unmount()
})

for (const cfg of [undefined, '', '{broken', '[]']) {
  test(`config file ${JSON.stringify(cfg)} means defaults (on) and never throws`, async ($: any, on: any) => {
    const w = fresh()
    w.cfg = cfg
    world($, on, w)
    await $.session.start(START)
    const row = await $.ui.mount(USER('composer'))
    expect(await drawsEngine(row)).toBe(false)
    await row.unmount()
  })
}

test('project override beats the user file', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"enabled": false}'
  w.projectCfg = '{"enabled": true}'
  world($, on, w)
  await $.session.start(START)
  const row = await $.ui.mount(USER('composer'))
  expect(await drawsEngine(row)).toBe(false)
  await row.unmount()
})

for (const [cfg, want] of [[undefined, 'default-branch'], ['{"queue": "nope"}', 'default-branch'], ['{"queue": {"source": "working-tree"}}', 'working-tree'], ['{"queue": {"source": "default-branch"}}', 'default-branch']] as const) {
  test(`queue source on stdin: config ${JSON.stringify(cfg)} sends ${want} (unset or invalid means the default branch)`, async ($: any, on: any) => {
    const w = fresh()
    w.cfg = cfg
    world($, on, w)
    await $.session.start(START)
    const band = await $.ui.mount(BAND(140))
    await band.unmount()
    expect(w.stdins.some(x => x.includes('queue_source') && JSON.parse(x).queue_source === want)).toBe(true)
  })
}

test('the band shows helper data once the session started, and the helper gets a fixed argv', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"ci": {"workflow": "nightly.yml"}}'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(140))
  expect(await band.find({ type: 'Text', text: /T20261021-354035 Decouple/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /failing/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /AP / })).toBeUndefined()
  await band.unmount()
  // The configured ci block reaches the helper on stdin (not argv).
  expect(w.stdins.some(x => x.includes('nightly.yml'))).toBe(true)
  for (const argv of w.runs) expect(argv.join(' ')).not.toContain('nightly.yml')
  // The version switch reaches the helper on stdin too (default on).
  expect(w.stdins.some(x => JSON.parse(x).show_version === true)).toBe(true)
  expect(w.runs.length).toBeGreaterThan(0)
  for (const argv of w.runs) {
    expect(argv[0]).toBe('bash')
    expect(argv[1]).toMatch(/hud\/scripts\/hud-data\.sh$/)
    expect(argv.slice(2)).toEqual(['--json'])
  }
})

test('a heartbeat is written while the band is on, in the statusline-readable place', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(140))
  await band.unmount()
  await $.session.start(START)
  expect(w.writes.some(x => x.path === '/home/u/.claude/state/hud-active/sess1' && x.text === 'on\n')).toBe(true)
})

for (const helper of ['throw', { exitCode: 1, stdout: '' }, { exitCode: 0, stdout: 'garbage' }] as const) {
  test(`helper failure ${JSON.stringify(helper)}: no throw, the band shows the stale tag`, async ($: any, on: any) => {
    const w = fresh()
    w.helper = helper as any
    world($, on, w)
    await $.session.start(START)
    const band = await $.ui.mount(BAND(140))
    expect(await band.find({ type: 'Text', text: /stale/ })).toBeDefined()
    await band.unmount()
  })
}

test('/hud off writes enabled:false to the user file and draws nothing afterwards', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const out = await $.command.run({ command: 'hud', args: 'off' })
  expect(out.text).toMatch(/off/)
  const wrote = w.writes.find(x => x.path === '/home/u/.claude/ccxp-hud.json')
  expect(JSON.parse(wrote!.text).enabled).toBe(false)
  const row = await $.ui.mount(USER('composer'))
  expect(await drawsEngine(row)).toBe(true)
  await row.unmount()
})

test('/hud status reports on or off and the file path', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const out = await $.command.run({ command: 'hud', args: 'status' })
  expect(out.text).toMatch(/on/)
  expect(out.text).toMatch(/ccxp-hud\.json/)
})

test('/hud on|off leaves a settings file that is not a JSON object as it is, and says so', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  w.cfg = '{"issues": {"repo": "acme/widgets"},}'
  await $.session.start(START)
  const before = w.writes.filter(x => x.path.endsWith('ccxp-hud.json')).length
  const out = await $.command.run({ command: 'hud', args: 'off' })
  expect(out.text).toMatch(/left alone/)
  expect(w.writes.filter(x => x.path.endsWith('ccxp-hud.json')).length).toBe(before)
})

test('/hud on|off does not write over a settings file it cannot read', async ($: any, on: any) => {
  const w = fresh()
  w.unreadable = true
  world($, on, w)
  await $.session.start(START)
  const out = await $.command.run({ command: 'hud', args: 'off' })
  expect(out.text).toMatch(/could not write/)
  expect(w.writes.some(x => x.path.endsWith('ccxp-hud.json'))).toBe(false)
})

test('/hud off with no settings file writes one', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  await $.command.run({ command: 'hud', args: 'off' })
  expect(JSON.parse(w.writes.find(x => x.path.endsWith('ccxp-hud.json'))!.text)).toEqual({ enabled: false })
})

test('bare /hud only prints the status line and usage; it never opens the config dialog or writes', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const before = w.writes.length
  for (const args of ['', '  ']) {
    const out = await $.command.run({ command: 'hud', args })
    expect(out.text).toMatch(/ccxp-hud is on/)
    expect(out.text).toMatch(/Usage:/)
    expect(out.text).not.toMatch(/cancelled/)
  }
  expect(w.writes.length).toBe(before)
})

test('/hud web on|off|status|open runs hud-web.sh with the helper context on stdin for `on` only; anything else prints the usage', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  w.helper = { exitCode: 0, stdout: 'ccxp-hud web: running http://127.0.0.1:47615/ (pid 7)\n', stderr: '' }
  await $.session.start(START)
  w.runs.length = 0
  w.stdins.length = 0
  const out = await $.command.run({ command: 'hud', args: 'web on --port 51000' })
  expect(out.text).toContain('running http://127.0.0.1:47615/')
  const argv = w.runs.find(r => r.some(x => x.endsWith('hud-web.sh')))!
  expect(argv.slice(-3)).toEqual(['on', '--port', '51000'])
  const ctx = JSON.parse(w.stdins[w.runs.indexOf(argv)]!)
  expect(ctx.session_id).toBe('sess1')
  expect(ctx.cwd).toBe('/proj')
  for (const verb of ['off', 'status', 'open']) {
    w.runs.length = 0
    w.stdins.length = 0
    await $.command.run({ command: 'hud', args: `web ${verb}` })
    expect(w.runs.some(r => r.some(x => x.endsWith('hud-web.sh')) && r[r.length - 1] === verb)).toBe(true)
    expect(w.stdins.every(x => x === '')).toBe(true)
  }
  w.runs.length = 0
  const bad = await $.command.run({ command: 'hud', args: 'web bogus' })
  expect(bad.text).toMatch(/usage \/hud web/)
  expect(w.runs.some(r => r.some(x => x.endsWith('hud-web.sh')))).toBe(false)
  const usage = (await $.command.run({ command: 'hud', args: 'nope' })).text
  expect(usage).toContain('web on')
})

test('an empty band (fields: []) never writes an "on" heartbeat', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": []}'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(140))
  expect(await drawsEngine(band)).toBe(true)
  await band.unmount()
  await $.session.start(START)
  expect(w.writes.some(x => x.path.includes('hud-active') && x.text === 'on\n')).toBe(false)
})

test('a partial session.measure updates context and keeps the other units', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["ctx", "rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  world($, on, w)
  on('session.measure', (_: any, e: any) => ({ changed: e.changed }))
  await $.session.start(START)
  await $.session.measure({ context: { window: 200000, percent: 90 }, rateLimits: [{ kind: 'five_hour', percentUsed: 42, resetsAt: Math.floor(Date.now() / 1000) + 4 * 3600 }], changed: ['context', 'rateLimits'] })
  await $.session.measure({ context: { window: 200000, percent: 50 }, changed: ['context'] })
  const band = await $.ui.mount(BAND(140))
  expect(await band.find({ type: 'Text', text: /ctx 50%/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /42%/ })).toBeDefined() // the 5-hour layout: bar and percent used
  await band.unmount()
})

test('rate limits (5h and 7d) reach the cache file and the band shows DAY and WEEK on one row; both are handed to hud-rate-cache.sh; none means no write', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  world($, on, w)
  const reset5 = Math.floor(Date.now() / 1000) + 4320
  const reset7 = Math.floor(Date.now() / 1000) + 3 * 86400 + 4 * 3600 + 60
  w.usage = { startedAt: 0, context: { window: 200000, percent: 36 }, rateLimits: [{ kind: 'five_hour', percentUsed: 80, resetsAt: reset5 }, { kind: 'seven_day', percentUsed: 34, resetsAt: reset7 }] }
  await $.session.start(START)
  const band = await $.ui.mount(BAND(200))
  // one row for both windows: label, bar and percent used, reset time; no marker
  for (const t of [/^DAY $/, /^WEEK $/, /80%/, /34%/, /↻(\d\d-\d\d )?\d\d:\d\d/, /^ \|\| $/]) expect(await band.find({ type: 'Text', text: t })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /7d|5h|▲/ })).toBeUndefined()
  await band.unmount()
  const i = w.runs.findIndex(r => r.some(a => a.endsWith('hud-rate-cache.sh')))
  expect(i).toBeGreaterThanOrEqual(0)
  expect(w.runs[i]!.slice(-1)).toEqual(['write'])
  // as_of 0: what is there at the first look has no known age
  expect(JSON.parse(w.stdins[i]!)).toEqual({ five_hour: { used_percentage: 80, resets_at: reset5, as_of: 0 }, seven_day: { used_percentage: 34, resets_at: reset7, as_of: 0 } })
  // the cache is written before the helper runs, so its mode already counts this reading
  expect(i).toBeLessThan(w.runs.findIndex(r => r.some(a => a.endsWith('hud-data.sh'))))
})

test('a reading is stamped when a response confirms it: the session cost grew, not merely when the engine repeats it', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  world($, on, w)
  on('session.measure', (_: any, e: any) => ({ changed: e.changed }))
  const reset7 = Math.floor(Date.now() / 1000) + 3 * 86400
  const rateLimits = [{ kind: 'seven_day', percentUsed: 74, resetsAt: reset7 }]
  w.usage = { startedAt: 0, context: { window: 200000, percent: 36 }, rateLimits, cost: { usd: 1 } }
  const written = () => w.runs.flatMap((r, i) => (r.some(a => a.endsWith('hud-rate-cache.sh')) && r.at(-1) === 'write' ? [JSON.parse(w.stdins[i]!).seven_day] : []))
  await $.session.start(START)
  expect(written().at(-1).as_of).toBe(0)
  await $.session.measure({ context: { window: 200000, percent: 40 }, rateLimits, cost: { usd: 1 }, changed: ['context'] }) // no response
  await $.command.run({ command: 'hud', args: 'on' })
  expect(written().at(-1).as_of).toBe(0)
  w.now = 2_000_000 // the mod's clock, in ms
  await $.session.measure({ context: { window: 200000, percent: 41 }, rateLimits, cost: { usd: 1.5 }, changed: ['context', 'cost'] }) // a response
  w.usage = { ...w.usage, cost: { usd: 1.5 } }
  await $.command.run({ command: 'hud', args: 'on' })
  expect(written().at(-1).as_of).toBe(2000)
})

/**
 * The engine renders with the real clock (`Date.now()` in model.ts runs in the hooks module, so a test cannot fake it), and the
 * 5-hour fixture below resets 72 minutes from now. From 22:48 local that is past midnight: the reset clock gains an ISO date
 * (`↻12-16 00:02 CST`, 6 more columns) and every width that walks the forms moves with it. `form1Width` is the width of the
 * `bar pct% ↻when zone` form of one window for a reset epoch, so a width asserted below follows the clock, whatever the
 * time of day. The same walk at fixed clocks (22:50, 23:30, 00:10, 12:00) is pinned in pure.test.ts.
 */
const form1Width = (resetsAt: number) => {
  const at = formatResetShort(resetsAt, Date.now())!
  return 4 + 10 + 1 + 3 + 2 + at.when.length + (at.zone ? 1 + at.zone.length : 0) + ' || WEEK --'.length // `DAY ` bar ` ` `80%` ` ↻when` ` zone`, then the unknown week
}

const USAGE_80 = () => {
  const reset5 = Math.floor(Date.now() / 1000) + 4320 // 80% used, 13680 s into the window: projects 117%, red
  return { reset5, usage: { startedAt: 0, context: { window: 200000, percent: 36 }, rateLimits: [{ kind: 'five_hour', percentUsed: 80, resetsAt: reset5 }] } }
}

test('usage strip: the history the cache script prints draws the strip; the history verb gets the window reset time; a bad answer means gaps', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  const { reset5, usage } = USAGE_80()
  w.usage = usage
  // 12 quarter-hour log samples (hours 0-2), 5 points higher each; the last of an hour is its cell: 15, 35, 55 -> floor(u / 12.5) is 1, 2, 4
  w.history = JSON.stringify(Array.from({ length: 12 }, (_, i) => ({ t: reset5 - 18000 + 900 * i, u: 5 * i })))
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(200))
  expect(await band.find({ type: 'Text', text: '▂▃▅▇' })).toBeDefined() // the current cell (hour 3) is the live 80%
  expect(await band.find({ type: 'Text', text: '·' })).toBeDefined() // no last round in the log: the future is a gap
  await band.unmount()
  const h = w.runs.find(r => r.includes('history'))!
  expect(h.slice(-2)).toEqual(['history', String(reset5)])
})

test('weekly strip: the history-week output draws the WEEK strip in the band and in /hud details', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  const reset7 = Math.floor(Date.now() / 1000) + 3 * 86400 + 4 * 3600 // cell 3 of 7 is the current one
  w.usage = { startedAt: 0, context: { window: 200000, percent: 36 }, rateLimits: [{ kind: 'seven_day', percentUsed: 80, resetsAt: reset7 }] }
  w.historyWeek = JSON.stringify(Array.from({ length: 3 }, (_, i) => ({ t: reset7 - 604800 + 86400 * i, u: 20 * i }))) // 0, 20, 40: floor(u / 12.5) is 0, 1, 3
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(200))
  expect(await band.find({ type: 'Text', text: '▁▂▄▇' })).toBeDefined()
  await band.unmount()
  const h = w.runs.find(r => r.includes('history-week'))!
  expect(h.slice(-2)).toEqual(['history-week', String(reset7)])
  await $.command.run({ command: 'hud', args: 'details' })
  const details = await $.ui.mount(BAND(200))
  expect(await details.find({ type: 'Text', text: '▁▂▄▇' })).toBeDefined()
  expect(await details.find({ type: 'Text', text: /history/ })).toBeUndefined()
  await details.unmount()
})

test('usage strip: garbage from the history script means gaps, never an error', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  w.usage = USAGE_80().usage
  w.history = 'not json'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(200))
  expect(await band.find({ type: 'Text', text: /^·{3}$/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /^▇$/ })).toBeDefined()
  await band.unmount()
})

test('usage cell: wide band shows strip, bar and percent; narrower widths walk the forms; rate off shows nothing', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  const { reset5, usage } = USAGE_80()
  w.usage = usage
  world($, on, w)
  await $.session.start(START)
  const wide = await $.ui.mount(BAND(200))
  expect(await wide.find({ type: 'Text', text: /^▇$/ })).toBeDefined() // the strip's current cell
  expect(await wide.find({ type: 'Text', text: /\$/ })).toBeDefined()
  expect((await wide.find({ type: 'Text', text: /^80%$/ })).props.color).toBe(AMBER)
  await wide.unmount()
  const mid = await $.ui.mount(BAND(form1Width(reset5) + 2)) // no room for the strip (the band keeps 2 columns): bar, percent, reset
  expect(await mid.find({ type: 'Text', text: /^▇$/ })).toBeUndefined()
  expect(await mid.find({ type: 'Text', text: /\$/ })).toBeDefined()
  await mid.unmount()
  const narrow = await $.ui.mount(BAND(22)) // the narrowest band (20 columns): no bar, the percent stays
  expect(await narrow.find({ type: 'Text', text: /\$/ })).toBeUndefined()
  expect((await narrow.find({ type: 'Text', text: /^80%$/ })).props.color).toBe(AMBER) // under 40 columns it is the same retro look: an error tone is amber
  await narrow.unmount()
})

test('usage cell: a reset on another day carries its date, so the same width that keeps the bar on a same-day clock drops it', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  // The reset is a day or more away whatever the time of day: the branch the fixture above takes only from 22:48 local.
  const reset5 = Math.floor(Date.now() / 1000) + 30 * 3600
  w.usage = { startedAt: 0, context: { window: 200000, percent: 36 }, rateLimits: [{ kind: 'five_hour', percentUsed: 80, resetsAt: reset5 }] }
  world($, on, w)
  await $.session.start(START)
  expect(formatResetShort(reset5, Date.now())!.when).toMatch(/^\d\d-\d\d \d\d:\d\d$/) // `12-16 `
  const fits = await $.ui.mount(BAND(form1Width(reset5) + 2))
  expect(await fits.find({ type: 'Text', text: /↻\d\d-\d\d \d\d:\d\d/ })).toBeDefined()
  expect(await fits.find({ type: 'Text', text: /\$/ })).toBeDefined()
  expect(await fits.find({ type: 'Text', text: /^[▁▂▃▄▅▆▇█·]{5}$/ })).toBeUndefined()
  await fits.unmount()
  const tight = await $.ui.mount(BAND(form1Width(reset5) + 1)) // one column short: the bar goes
  expect(await tight.find({ type: 'Text', text: /\$/ })).toBeUndefined()
  await tight.unmount()
})

test('usage cell: with the rate field off nothing is drawn', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["ctx"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  w.usage = USAGE_80().usage
  world($, on, w)
  await $.session.start(START)
  const none = await $.ui.mount(BAND(200))
  expect(await none.find({ type: 'Text', text: /\$|80%/ })).toBeUndefined()
  await none.unmount()
})

for (const noColor of [true, false]) {
  test(`usage cell ${noColor ? 'with NO_COLOR: the same bar and fill (█), no colour' : 'with colour: the fill is █, in the retro colour'}`, async ($: any, on: any) => {
    const w = fresh()
    w.cfg = '{"fields": ["rate"]}'
    w.helper = { exitCode: 0, stdout: HELPER_AP }
    w.usage = USAGE_80().usage
    w.noColor = noColor
    world($, on, w)
    await $.session.start(START)
    const band = await $.ui.mount(BAND(200))
    const bar = await band.find({ type: 'Text', text: /\$/ })
    expect(bar.text).toContain('█')
    expect(bar.text).not.toMatch(/[▓▒]/)
    if (noColor) expect(bar.props.color).toBeUndefined()
    else expect([AMBER, GREEN]).toContain(bar.props.color)
    expect(bar.props.bold).toBe(true)
    await band.unmount()
  })
}

for (const noColor of [true, false]) {
  test(`rollover ${noColor ? 'with NO_COLOR: the last-round cells lose the gray and stay normal weight' : 'keeps DAY: the helper rounds draw gray last-round cells and `--`, never 0%'}`, async ($: any, on: any) => {
    const w = fresh()
    w.cfg = '{"fields": ["rate"]}'
    const r = Math.floor(Date.now() / 1000) - 60
    const s = [13, 26, 38, 51, 63].map((u, i) => ({ t: r - 18000 + 3600 * i, u }))
    w.helper = { exitCode: 0, stdout: JSON.stringify({ ...JSON.parse(HELPER_AP), rate_rounds: { five_hour: [{ r, s }], seven_day: [] } }) }
    w.noColor = noColor
    world($, on, w)
    await $.session.start(START)
    const band = await $.ui.mount(BAND(200))
    const cells = await band.find({ type: 'Text', text: '▂▃▄▅▆' })
    expect(cells.props.color).toBe(noColor ? undefined : LAST_ROUND_GRAY)
    expect(cells.props.bold).toBe(false)
    expect(cells.props.dimColor).toBe(noColor ? true : undefined)
    expect(await band.find({ type: 'Text', text: '--' })).toBeDefined()
    expect(await band.find({ type: 'Text', text: /0%|↻--:--/ })).toBeUndefined()
    await band.unmount()
  })
}

test('no rate limits (API-key login): no cache write, no 7d text, no error', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fields": ["rate"]}'
  w.helper = { exitCode: 0, stdout: HELPER_AP }
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(200))
  expect(await band.find({ type: 'Text', text: /% left/ })).toBeUndefined()
  await band.unmount()
  expect(w.runs.some(r => r.some(a => a.endsWith('hud-rate-cache.sh')))).toBe(false)
})

const LEDGER = { running: [{ job: 70, title: 'Redo HUD repo field' }], lifetime_jobs: 82, stats: { finished_24h: 8, avg_finished_day: 5.2, window_days: 28, trend: 'up' }, parked: [{ id: 'k2' }], next_job: 83, updated_at: '' }
const HELPER_FULL = JSON.stringify({
  ...JSON.parse(HELPER_AP),
  ledger: LEDGER,
  repo_slug: 'acme/proj',
  repo_root: '/proj',
  cwd: '/proj',
  dirty: 2,
  last_input_at: Math.floor(Date.now() / 1000) - 180,
})

test('default config: the band draws the usage mode with `rate` off, the queue sparkline in its cell and no trend row', async ($: any, on: any) => {
  const w = fresh()
  w.helper = {
    exitCode: 0,
    stdout: JSON.stringify({
      ...JSON.parse(HELPER_FULL),
      autopilot: null,
      queue: { total: 27, ready: 12, blocked: 6, epic: 0, claimed: 0, branch: 'main' },
      trend: { rows: [{ key: 'queue', label: 'Queue', short: 'Queue 27 ▄▅▇▆██* ±0', full: 'x' }] },
      usage_mode: { mode: 'AMBER', windows: [{ label: 'DAY', known: true, used: 50, p: 8, fill: 5, colour: 'AMBER' }] },
    }),
  }
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(160))
  const drawn = (await textsOf(band)).join('')
  expect(drawn).toContain(' ▄▅▇▆██* ±0 │ mode 🟡 A')
  expect(drawn).not.toContain('trend ')
  expect(drawn).not.toContain('DAY')
  await band.unmount()
})

test('/hud details is a toggle: the first run expands the band to detail lines, the second collapses it, the third expands again', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"ci": {"workflow": "nightly.yml"}}'
  w.helper = { exitCode: 0, stdout: HELPER_FULL }
  world($, on, w)
  await $.session.start(START)
  // Only the expanded view has the jobs-per-day cell.
  const expanded = async () => {
    const band = await $.ui.mount(BAND(140))
    const isExpanded = (await band.find({ type: 'Text', text: /^ 8\/24h/ })) !== undefined
    await band.unmount()
    return isExpanded
  }
  expect(await expanded()).toBe(false)
  const first = await $.command.run({ command: 'hud', args: 'details' })
  expect(first.text).toMatch(/details on/)
  expect(await expanded()).toBe(true)
  const second = await $.command.run({ command: 'hud', args: 'details' })
  expect(second.text).toMatch(/details off/)
  expect(await expanded()).toBe(false)
  const third = await $.command.run({ command: 'hud', args: 'details' })
  expect(third.text).toMatch(/details on/)
  expect(await expanded()).toBe(true)
})

// The retro look (T20261216-906176): no background, bold phosphor text. /hud details: amber for the top and session (lower) groups, green for
// the repo (middle) group; the one-row band: green, with warning and failing cells in amber. A failing cell is bold and underlined, never
// red and never reverse video. NO_COLOR draws the same rows and text with the colours removed (bold and underline stay); a narrow or
// unknown width draws the same look too. There are no dividers and no other fallback.
const AMBER = '#c08030'
const GREEN = '#33ff33'
const RED = '#ff4444' // the cross only; text is never red

async function detailsBand($: any, on: any, opts: { cfg?: string; theme?: string; noColor?: boolean; columns?: number | undefined }) {
  const w = fresh()
  w.cfg = opts.cfg ?? '{"ci": {"workflow": "nightly.yml"}}'
  w.helper = { exitCode: 0, stdout: HELPER_FULL }
  w.noColor = opts.noColor
  if (opts.theme) w.theme = opts.theme
  world($, on, w)
  await $.session.start(START)
  await $.command.run({ command: 'hud', args: 'details' })
  const band = await $.ui.mount(BAND('columns' in opts ? (opts.columns as number) : 140))
  const props = async (re: RegExp) => (await band.find({ type: 'Text', text: re }))?.props
  const dividers = async () => [await band.find({ type: 'Text', text: /^─+ session ─+$/ }), await band.find({ type: 'Text', text: /^─+ repo ─+$/ })]
  return { band, props, dividers, w }
}

const LABELS = { top: /^CI/, session: /^SESSION/, repo: /^CLONE/ } as const

for (const theme of ['dark', 'light', 'auto']) {
  test(`/hud details, ${theme} theme: top and session (lower) rows are amber, repo (middle) rows green, bold, no background, no divider, whatever the theme or an old fillColor`, async ($: any, on: any) => {
    const { band, props, dividers } = await detailsBand($, on, { theme, cfg: '{"ci": {"workflow": "nightly.yml"}, "fillColor": "green"}' })
    expect(await dividers()).toEqual([undefined, undefined])
    for (const [g, want] of [['top', AMBER], ['repo', GREEN], ['session', AMBER]] as const) {
      const p = await props(LABELS[g])
      expect(p.color, g).toBe(want)
      expect(p.bold, g).toBe(true) // the phosphor glow
      expect(p.backgroundColor, g).toBeUndefined()
      expect(p.inverse, g).toBeUndefined()
    }
    // the tones collapse into the group colour: a warning cell in the session group is amber, not yellow
    expect((await props(/CONTEXT ▓▓▓▓▓▓░░░░ +64%/)).color).toBe(AMBER)
    expect((await props(/acme\/proj/)).color).toBe(GREEN)
    // no text anywhere has a background, a red colour or reverse video
    const all = (await band.findAll({ type: 'Text' })).filter((t: any) => t.text !== 'engine').map((t: any) => t.props)
    expect(all.some((x: any) => x.backgroundColor !== undefined || x.inverse === true)).toBe(false)
    expect(all.every((x: any) => x.color === AMBER || x.color === GREEN || x.color === RED)).toBe(true)
    await band.unmount()
  })
}

test('/hud details with a red CI: bold underlined text in the group colour with its ✗, no red, no reverse video', async ($: any, on: any) => {
  const { band } = await detailsBand($, on, {})
  const cross = (await band.find({ type: 'Text', text: /^✗$/ })).props
  expect([cross.color, cross.bold, cross.underline]).toEqual([RED, true, true])
  const p = (await band.find({ type: 'Text', text: /^ failing/ })).props
  expect(p.color).toBe(AMBER)
  expect(p.bold).toBe(true)
  expect(p.underline).toBe(true)
  expect(p.inverse).toBeUndefined()
  // only the failing cell is underlined: the label and the other rows are not
  const under = (await band.findAll({ type: 'Text' })).filter((t: any) => t.props.underline === true)
  expect(under.length).toBeGreaterThan(0)
  expect((await band.find({ type: 'Text', text: /^CI/ })).props.underline).toBeUndefined()
  expect((await band.find({ type: 'Text', text: /^SESSION/ })).props.underline).toBeUndefined()
  await band.unmount()
})

/** The text of every drawn Text, in order (the engine's own marker Text left out). */
const textsOf = async (band: any) => (await band.findAll({ type: 'Text' })).filter((t: any) => t.text !== 'engine').map((t: any) => t.text)

test('/hud details with NO_COLOR: the same rows and text as in colour, minus every colour; bold and underline stay; no dividers', async ($: any, on: any) => {
  const { band, w } = await detailsBand($, on, { theme: 'dark' })
  const inColour = await textsOf(band)
  await band.unmount()
  w.noColor = true
  const plain = await $.ui.mount(BAND(140))
  expect(await textsOf(plain)).toEqual(inColour)
  const all = (await plain.findAll({ type: 'Text' })).filter((t: any) => t.text !== 'engine').map((t: any) => t.props)
  expect(all.length).toBeGreaterThan(10)
  expect(all.some((x: any) => x.color !== undefined || x.backgroundColor !== undefined || x.inverse !== undefined || x.dimColor !== undefined)).toBe(false)
  // the failure still reads as bold + underline + the cross, and the state word is not shouted
  for (const re of [/^✗$/, /^ failing/]) {
    const failing = await plain.find({ type: 'Text', text: re })
    expect([failing.props.bold, failing.props.underline]).toEqual([true, true]) // the shape alone tells
  }
  expect(await plain.find({ type: 'Text', text: /FAILING/ })).toBeUndefined()
  expect(await plain.find({ type: 'Text', text: /^─+ (session|repo) ─+$/ })).toBeUndefined()
  await plain.unmount()
})

for (const [name, columns] of [['under 40 columns', 30], ['an unknown width', undefined]] as const) {
  test(`/hud details with ${name}: the same retro look (amber and green, bold, underlined failure), no background, no reverse video, no dividers`, async ($: any, on: any) => {
    const narrow = await detailsBand($, on, { columns, theme: 'dark' })
    expect(await narrow.dividers()).toEqual([undefined, undefined])
    const all = (await narrow.band.findAll({ type: 'Text' })).filter((t: any) => t.text !== 'engine').map((t: any) => t.props)
    expect(all.length).toBeGreaterThan(3)
    expect(all.some((x: any) => x.backgroundColor !== undefined || x.inverse !== undefined)).toBe(false)
    expect(all.every((x: any) => x.color === AMBER || x.color === GREEN || x.color === RED)).toBe(true)
    const failing = await narrow.band.find({ type: 'Text', text: /✗/ })
    expect([failing?.props.color, failing?.props.bold, failing?.props.underline]).toEqual([RED, true, true])
    await narrow.band.unmount()
  })
}

test('an unknown width is laid out as 80 columns: the same rows as at 80, in details and in the band', async ($: any, on: any) => {
  const unknown = await detailsBand($, on, { columns: undefined })
  const atUnknown = await textsOf(unknown.band)
  await unknown.band.unmount()
  const at80 = await $.ui.mount(BAND(80))
  expect(await textsOf(at80)).toEqual(atUnknown)
  expect(atUnknown.some((t: string) => /^SESSION/.test(t))).toBe(true)
  await at80.unmount()
  await $.command.run({ command: 'hud', args: 'details' }) // collapse: the one-row band
  const bandUnknown = await $.ui.mount(BAND(undefined as any))
  const bandTexts = await textsOf(bandUnknown)
  await bandUnknown.unmount()
  const band80 = await $.ui.mount(BAND(80))
  expect(await textsOf(band80)).toEqual(bandTexts)
  expect(bandTexts.join('')).toContain('ctx 64%') // the cell the old NaN layout dropped
  await band80.unmount()
})

test('/hud details cut by maxRows: the "more rows hidden" line takes the group colour of the row above it', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"ci": {"workflow": "nightly.yml"}}'
  w.helper = { exitCode: 0, stdout: HELPER_FULL }
  world($, on, w)
  await $.session.start(START)
  await $.command.run({ command: 'hud', args: 'details' })
  const band = await $.ui.mount({ ...BAND(140), props: { ...BAND(140).props, maxRows: 3 } })
  const hidden = await band.find({ type: 'Text', text: /more rows hidden/ })
  const repo = await band.find({ type: 'Text', text: /^CLONE/ })
  expect(hidden?.props.color).toBe(repo?.props.color) // CI, CLONE, then the note: the group of CLONE
  expect(hidden?.props.color).toBe(GREEN)
  expect(hidden?.props.bold).toBe(false) // a dim cell stays normal weight
  await band.unmount()
  const one = await $.ui.mount({ ...BAND(140), props: { ...BAND(140).props, maxRows: 1 } })
  expect([AMBER, GREEN]).toContain((await one.find({ type: 'Text', text: /more rows hidden/ }))?.props.color)
  await one.unmount()
})

test('/hud details at 40 columns with a cut: the hidden-rows line is cut to the width, so no row wraps', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"ci": {"workflow": "nightly.yml"}}'
  w.helper = { exitCode: 0, stdout: HELPER_FULL }
  w.theme = 'dark'
  world($, on, w)
  await $.session.start(START)
  await $.command.run({ command: 'hud', args: 'details' })
  const band = await $.ui.mount({ ...BAND(40), props: { ...BAND(40).props, maxRows: 1 } })
  const hidden = await band.find({ type: 'Text', text: /rows hidden|more rows|…/ })
  expect(Array.from(hidden.text as string).length).toBeLessThanOrEqual(38) // the band keeps one column of padding each side
  await band.unmount()
})

test('the one-row band is retro too: green phosphor text, a warning cell in amber, no background, no fillColor', async ($: any, on: any) => {
  const w = fresh()
  w.theme = 'dark'
  w.cfg = '{"fillColor": "blue", "ci": {"workflow": "nightly.yml"}}'
  w.helper = { exitCode: 0, stdout: WITH_LEDGER(1) }
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(160))
  const all = (await band.findAll({ type: 'Text' })).filter((t: any) => t.text !== 'engine').map((t: any) => t.props)
  expect(all.some((x: any) => x.backgroundColor !== undefined || x.inverse === true)).toBe(false)
  expect(all.every((x: any) => x.color === AMBER || x.color === GREEN || x.color === RED)).toBe(true)
  expect((await band.find({ type: 'Text', text: /ctx 64%/ })).props.color).toBe(AMBER) // warning
  expect((await band.find({ type: 'Text', text: 'WORKING (1)' })).props.color).toBe(AMBER)
  expect(all.some((x: any) => x.color === GREEN)).toBe(true)
  await band.unmount()
})

test('/hud details: the detail lines carry repo, ctx, jobs, autopilot with CI, and the last prompt, and follow new data live', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"ci": {"workflow": "nightly.yml"}}'
  w.helper = { exitCode: 0, stdout: HELPER_FULL }
  world($, on, w)
  on('session.measure', (_: any, e: any) => ({ changed: e.changed }))
  await $.session.start(START)
  await $.command.run({ command: 'hud', args: 'details' })
  const band = await $.ui.mount(BAND(140))
  expect(await band.find({ type: 'Text', text: /acme\/proj/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /CONTEXT ▓▓▓▓▓▓░░░░ +64%/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /^WORKING 🔨 1$/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /Redo HUD repo field/ })).toBeUndefined() // running jobs are not listed in details
  expect(await band.find({ type: 'Text', text: /^🅿️ 1$/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /running/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /failing/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /\(3m ago\)/ })).toBeDefined()
  await band.unmount()
  // A new measurement shows up in the expanded view without toggling again.
  await $.session.measure({ context: { window: 200000, percent: 90 }, changed: ['context'] })
  const again = await $.ui.mount(BAND(140))
  expect(await again.find({ type: 'Text', text: /CONTEXT ▓░░░░░░░░░ +10%/ })).toBeDefined()
  await again.unmount()
})

test('/hud details with the band off says so and changes nothing', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"band": false}'
  world($, on, w)
  await $.session.start(START)
  const out = await $.command.run({ command: 'hud', args: 'details' })
  expect(out.text).toMatch(/band is off/)
})

test('the retired /hud pane is gone: it falls through to the usage line, which does not offer it', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const out = await $.command.run({ command: 'hud', args: 'pane' })
  expect(out.text).toMatch(/Usage:/)
  expect(out.text).toContain('details')
  expect(out.text).not.toContain('pane')
})

// --- fill mode ---

test('/hud help prints the index; /hud help <topic> prints one section; neither writes', async ($: any, on: any) => {
  const w = fresh()
  w.help = '## overview\nHow to read it.\n\n## queue | q\nthe queue cell counts tasks.\n'
  world($, on, w)
  await $.session.start(START)
  const before = w.writes.length
  const idx = (await $.command.run({ command: 'hud', args: 'help' })).text
  expect(idx).toContain('How to read it.')
  expect(idx).toContain('queue')
  expect((await $.command.run({ command: 'hud', args: 'help q' })).text).toContain('counts tasks')
  expect((await $.command.run({ command: 'hud', args: 'help nope' })).text).toMatch(/no topic/)
  expect(w.writes.length).toBe(before)
})

test('bare /hud config prints the effective configuration and neither asks nor writes', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"version": false}'
  world($, on, w)
  await $.session.start(START)
  const before = w.writes.length
  for (const args of ['config', 'config show']) {
    const out = (await $.command.run({ command: 'hud', args })).text
    expect(out).toContain('ccxp-hud configuration')
    expect(out).toContain('/home/u/.claude/ccxp-hud.json  found')
    expect(out).toContain('/proj/.claude/ccxp-hud.json  missing')
    expect(out).toMatch(/version\s+false; default true; user file/)
  }
  expect(w.writes.length).toBe(before)
})

test('/hud fill is retired: it is not a subcommand, writes nothing, and the usage line offers config', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"band": true}'
  world($, on, w)
  await $.session.start(START)
  const before = w.writes.length
  const out = await $.command.run({ command: 'hud', args: 'fill on' })
  expect(out.text).toMatch(/Usage:/)
  expect(w.writes.length).toBe(before)
  const usage = (await $.command.run({ command: 'hud', args: 'bogus' })).text
  expect(usage).toContain('config')
  expect(usage).not.toContain('fill')
  expect(usage).not.toContain('setup')
  expect((await $.command.run({ command: 'hud', args: 'setup' })).text).toMatch(/Usage:/)
})

test('colour band: no background at all, even on a dark theme; the retro green text', async ($: any, on: any) => {
  const w = fresh()
  w.theme = 'dark'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(100))
  expect((await band.find({ type: 'Text', text: /proj/ })).props.color).toBe(GREEN)
  expect((await band.findAll({ type: 'Text' })).some((t: any) => t.props.backgroundColor !== undefined)).toBe(false)
  await band.unmount()
})

// NO_COLOR and a narrow or unknown width are the retro look too (no gray fill, no reverse video): see the /hud details tests above.
test('NO_COLOR band: no colour at all, no background, no reverse video, whatever the theme or an old fill key', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"fill": false, "fillColor": "#112233", "ci": {"workflow": "nightly.yml"}}'
  w.theme = 'dark'
  w.noColor = true
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(100))
  const all = (await band.findAll({ type: 'Text' })).filter((t: any) => t.text !== 'engine').map((t: any) => t.props)
  expect(all.length).toBeGreaterThan(3)
  expect(all.some((x: any) => x.color !== undefined || x.backgroundColor !== undefined || x.inverse !== undefined)).toBe(false)
  await band.unmount()
})

test('a too-narrow terminal: the retro look, no background (colour on)', async ($: any, on: any) => {
  const w = fresh()
  w.theme = 'dark'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(30))
  expect((await band.findAll({ type: 'Text' })).some((t: any) => t.props.backgroundColor !== undefined)).toBe(false)
  expect((await band.find({ type: 'Text', text: /proj/ })).props.color).toBe(GREEN)
  await band.unmount()
})

// --- repo cell follows the session cwd ---

const IN_REPO = (slug: string, root: string, over: object = {}) =>
  JSON.stringify({ ...JSON.parse(HELPER), cwd: root, repo: slug.split('/')[1], repo_slug: slug, repo_root: root, branch: 'main', head: '', dirty: 0, gh_account: 'octo', ...over })

const REPOS = { '/w/a': IN_REPO('acme/alpha', '/w/a'), '/w/b': IN_REPO('acme/beta', '/w/b', { branch: 'dev', dirty: 3 }) }

test('the helper runs in the session cwd, and the band names that repo, branch, dirty mark and account', async ($: any, on: any) => {
  const w = fresh()
  w.cwd = '/w/a'
  w.root = '/w/a'
  w.helperByCwd = REPOS
  world($, on, w)
  await $.session.start(START)
  expect(w.cwds.at(-1)).toBe('/w/a')
  const band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: 'acme/alpha' })).toBeDefined()
  expect(await band.find({ type: 'Text', text: ' @ main' })).toBeDefined()
  expect(await band.find({ type: 'Text', text: ' (octo)' })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /→/ })).toBeUndefined()
  await band.unmount()
})

test('the session root is the helper cwd when the session has no cwd of its own', async ($: any, on: any) => {
  const w = fresh()
  w.cwd = ''
  w.root = '/w/a'
  w.helperByCwd = REPOS
  world($, on, w)
  await $.session.start(START)
  expect(w.cwds.at(-1)).toBe('/w/a')
})

test('after /cd the helper reruns at once in the new directory and the band shows the new repo with an arrow', async ($: any, on: any) => {
  const w = fresh()
  w.cwd = '/w/a'
  w.root = '/w/a'
  w.helperByCwd = REPOS
  world($, on, w)
  on('command.run', (_: any, e: any) => ({ value: { text: `cd ${e.args}` } }))
  await $.session.start(START)
  const before = w.runs.length
  // The engine moves cwd and root, then the /cd command returns.
  w.cwd = '/w/b'
  w.root = '/w/b'
  await $.command.run({ command: 'cd', args: '/w/b' })
  expect(w.runs.length).toBeGreaterThan(before)
  expect(w.cwds.at(-1)).toBe('/w/b')
  const band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: 'acme/beta' })).toBeDefined()
  expect(await band.find({ type: 'Text', text: / @ dev/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: '*', color: 'warning' })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /→/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /root:/ })).toBeUndefined()
  await band.unmount()
})

test('without any /cd event the tick still notices a changed cwd (poll is the backstop)', async ($: any, on: any) => {
  const w = fresh()
  w.cwd = '/w/a'
  w.root = '/w/a'
  w.helperByCwd = REPOS
  world($, on, w)
  await $.session.start(START)
  w.cwd = '/w/b'
  w.root = '/w/b'
  await $.session.start(START) // runs a tick; the clock has not advanced, so only the move can trigger a refresh
  expect(w.cwds.at(-1)).toBe('/w/b')
  const band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: 'acme/beta' })).toBeDefined()
  await band.unmount()
})

test('a shell cd (cwd moved, root did not) shows the root marker; the arrow settles after two refreshes', async ($: any, on: any) => {
  const w = fresh()
  w.cwd = '/w/a'
  w.root = '/w/a'
  w.helperByCwd = REPOS
  world($, on, w)
  await $.session.start(START)
  w.cwd = '/w/b'
  await $.session.start(START)
  let band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: /\(root: a\)/ })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /→/ })).toBeDefined()
  await band.unmount()
  // Poll refreshes in the same repo: the arrow stays for two refreshes in all, then settles.
  for (const [i, arrow] of [true, false].entries()) {
    w.now = 1_000_000 + (i + 1) * 20_000
    await $.session.start(START)
    band = await $.ui.mount(BAND(160))
    expect(!!(await band.find({ type: 'Text', text: /→/ }))).toBe(arrow)
    await band.unmount()
  }
})

test('/cd to a folder that is not a repo shows only the folder name', async ($: any, on: any) => {
  const w = fresh()
  w.cwd = '/w/a'
  w.root = '/w/a'
  w.helperByCwd = {
    ...REPOS,
    '/home/u/notes': JSON.stringify({ ...JSON.parse(HELPER), cwd: '/home/u/notes', repo: 'notes', repo_slug: null, repo_root: null, branch: '', dirty: null, gh_account: null }),
  }
  world($, on, w)
  await $.session.start(START)
  w.cwd = '/home/u/notes'
  w.root = '/home/u/notes'
  await $.session.start(START)
  const band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: 'notes' })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /acme|@/ })).toBeUndefined()
  await band.unmount()
})

// --- ctx colours and the jobs indicator, as drawn ---

const WITH_LEDGER = (n: number) =>
  JSON.stringify({ ...JSON.parse(HELPER_AP), ledger: { running: Array.from({ length: n }, (_, i) => ({ job: i + 1, title: 't' })), lifetime_jobs: n, parked: [], next_job: n + 1, updated_at: '' } })

test('band tones: ctx 64% left and one running job are amber (warning), no job is green phosphor READY', async ($: any, on: any) => {
  const w = fresh()
  w.helper = { exitCode: 0, stdout: WITH_LEDGER(1) }
  world($, on, w)
  await $.session.start(START)
  let band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: /ctx 64%/, color: AMBER })).toBeDefined()
  expect(await band.find({ type: 'Text', text: 'WORKING (1)', color: AMBER })).toBeDefined()
  await band.unmount()
  w.helper = { exitCode: 0, stdout: WITH_LEDGER(0) }
  w.now = 2_000_000
  await $.session.start(START)
  band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: 'READY', color: GREEN })).toBeDefined()
  expect(await band.find({ type: 'Text', text: /WORKING/ })).toBeUndefined()
  await band.unmount()
})

test('no ledger: the band has neither READY nor WORKING', async ($: any, on: any) => {
  const w = fresh()
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(160))
  expect(await band.find({ type: 'Text', text: /READY|WORKING/ })).toBeUndefined()
  await band.unmount()
})

// --- CI top row: red highlight ---

test('CI red: the whole CI row is bold underlined amber text, the ✗ alone red, no reverse video, no background', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"ci": {"workflow": "nightly.yml"}}'
  w.theme = 'dark'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(100))
  for (const re of [/^CI $/, /failing/]) {
    const t = await band.find({ type: 'Text', text: re })
    expect(t.props.underline).toBe(true)
    expect(t.props.bold).toBe(true)
    expect(t.props.color).toBe(AMBER)
    expect(t.props.inverse).toBeUndefined()
  }
  expect((await band.find({ type: 'Text', text: /^✗$/ })).props.color).toBe(RED)
  expect((await band.findAll({ type: 'Text' })).some((t: any) => t.props.backgroundColor !== undefined)).toBe(false)
  await band.unmount()
})

test('CI red with NO_COLOR: no colour, still bold and underlined with its ✗, never reverse video, the state word is not shouted', async ($: any, on: any) => {
  const w = fresh()
  w.cfg = '{"ci": {"workflow": "nightly.yml"}}'
  w.theme = 'dark'
  w.noColor = true
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(100))
  expect(await band.find({ type: 'Text', text: /FAILING/ })).toBeUndefined()
  for (const re of [/^CI $/, /^✗$/, /^ failing/]) {
    const t = await band.find({ type: 'Text', text: re })
    expect([t.props.bold, t.props.underline, t.props.color, t.props.inverse]).toEqual([true, true, undefined, undefined])
  }
  const texts = await band.findAll({ type: 'Text' })
  expect(texts.some((t: any) => t.props.color !== undefined && t.text !== 'engine')).toBe(false)
  await band.unmount()
})

test('no ci configured: the band is one row and nothing is highlighted', async ($: any, on: any) => {
  const w = fresh()
  w.theme = 'dark'
  world($, on, w)
  await $.session.start(START)
  const band = await $.ui.mount(BAND(100))
  expect(await band.find({ type: 'Text', text: /failing|FAILING/ })).toBeUndefined()
  // One band row. The engine now also wraps the composed parts in an outer column, so count rows, not every Box.
  expect((await band.findAll({ type: 'Box' })).filter((b: any) => b.props?.flexDirection === 'row').length).toBe(1)
  await band.unmount()
})

test('/hud config does not write over a settings file it cannot read', async ($: any, on: any) => {
  const w = fresh()
  w.unreadable = true
  world($, on, w)
  const answers = ['nightly.yml', VERSION_SHOW, 'keep', SCOPE_USER, WRITE]
  on('tool.call', { tool: 'AskUserQuestion' }, (_: any, e: any) => ({ result: { questions: e.questions, answers: { [e.questions[0].question]: answers.shift() } } }))
  await $.session.start(START)
  const out = await $.command.run({ command: 'hud', args: 'config edit' })
  expect(out.text).toMatch(/failed|left alone/)
  expect(w.writes.some(x => x.path.endsWith('ccxp-hud.json'))).toBe(false)
})
