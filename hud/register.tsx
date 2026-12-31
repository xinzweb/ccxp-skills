// ccxp-hud: a Claude Code mod shipped inside the ccxp-skills plugin (T20261022-345549).
//
//  - styles the user's own prompt rows (UserMessage render site)
//  - draws a status band above the prompt (AbovePrompt) fed by the bash helper
//    hud/scripts/hud-data.sh --json (claimant secret stays in bash)
//  - /hud on|off|status|details|config|help|web
//
// ON by default; `enabled: false` in ~/.claude/ccxp-hud.json (or a project
// override) makes every hook a pass-through. The file is re-read on every poll
// and by /hud, so toggling is live; no reload needed.
// Every hook is wrapped so a throw draws the engine's own row. No network, no
// model and no MCP calls: only fs, process (one fixed argv), clock, state.
//
// The plugin has one hooks module, so this one also registers the plugin's
// tools (tools/ledger-tools.ts); they do not depend on the HUD being on.

import { atom, read, update } from 'claude-code'
import type { Register } from 'claude-code'

import type { CiConfig, HudConfig, Snapshot } from '../types'
import { DEFAULTS, configPaths, heartbeatPath, isRewritable, mergeConfig, parseConfigText, withEnabled } from './config'
import { EMPTY, compactLine, countJobs, parseHelper, resetEpochSec, stampUsage, type UsageSeen } from './model'
import { bandTree, noColorValue, userMessageTree } from './render'
import { configureHud } from './configure'
import { helpText } from './help'
import { ENV_NAMES, configReport } from './show'
import { registerTools, serveTools } from '../tools/ledger-tools'

const snapshotAtom = atom({ plugin: 'ccxp-skills', key: 'snapshot' } as const, EMPTY)
const configAtom = atom({ plugin: 'ccxp-skills', key: 'config' } as const, DEFAULTS)
// `/hud details`: true while the band is expanded to its detail lines (labeled sections, this session only).
const detailsAtom = atom({ plugin: 'ccxp-skills', key: 'details' } as const, false)

// Module-level state: a hot reload starts it over, which is fine (the config and
// snapshot live in $.state; these are only throttles and flags).
const mem = {
  surface: null as string | null,
  bandSurface: null as string | null,
  lastHelperAt: 0,
  heartbeatIsOn: null as boolean | null,
  started: false,
  // Which working tree the last good helper run described, and how many more refreshes
  // the "moved" arrow stays up. A hot reload starting these over is harmless.
  lastRepoKey: null as string | null,
  movedLeft: 0,
  // cwd + root at the last refresh: a change refreshes at once instead of at the next poll.
  lastWhere: null as string | null,
  // The rate-limit snapshot last handed to hud-rate-cache.sh (JSON text) and when (ms), so an unchanged reading is
  // rewritten only once a minute (it keeps the file's written_at fresh for readers) instead of on every poll.
  lastRateBody: null as string | null,
  lastRateAt: 0,
  // What this session last saw of its own usage, to tell a new reading from a repeat (stampUsage).
  usageSeen: null as UsageSeen | null,
}

/** How often an unchanged rate-limit reading is rewritten to the cache file. */
const RATE_CACHE_REFRESH_MS = 60_000

/** Refreshes the arrow stays after the working repo changed. */
const MOVED_REFRESHES = 2

/**
 * Where the session is NOW: the cwd (read fresh every time, never cached) and the session root.
 * cwd falls back to the root when it cannot be read, so the helper always has a directory.
 */
async function readWhere($: any): Promise<{ cwd: string; root: string | null }> {
  let cwd = ''
  let root: string | null = null
  try {
    cwd = (await $.session.cwd()) || ''
  } catch {
    cwd = ''
  }
  try {
    root = (await $.session.root()) ?? null
  } catch {
    root = null
  }
  return { cwd: cwd || root || '', root }
}

/** NO_COLOR is set (and non-empty) in the session's environment; false when it cannot be read. */
async function noColorOf($: any): Promise<boolean> {
  try {
    return noColorValue(await $.env.get('NO_COLOR'))
  } catch {
    return false
  }
}

async function envPaths($: any) {
  let configDir: string | undefined
  let home: string | undefined
  try {
    configDir = await $.env.get('CLAUDE_CONFIG_DIR')
    home = await $.env.get('HOME')
  } catch {
    /* no env: defaults below stay undefined, config then means defaults */
  }
  return { configDir, home }
}

async function readText($: any, path: string | undefined): Promise<string | undefined> {
  if (!path) return undefined
  try {
    return await $.fs.read(path)
  } catch {
    return undefined
  }
}

/** The text of a file about to be written over: undefined when it is absent; throws when it is there and unreadable. */
async function readForWrite($: any, path: string): Promise<string | undefined> {
  try {
    return await $.fs.read(path)
  } catch (e) {
    if (await $.fs.exists(path)) throw e
    return undefined
  }
}

/** Loads project over user over defaults into the atom; never throws. */
async function loadConfig($: any): Promise<HudConfig> {
  let cfg = DEFAULTS
  try {
    const env = await envPaths($)
    let root: string | undefined
    try {
      root = await $.session.root()
    } catch {
      root = undefined
    }
    const paths = configPaths(env, root)
    cfg = mergeConfig(parseConfigText(await readText($, paths.user)), parseConfigText(await readText($, paths.project)))
  } catch {
    cfg = DEFAULTS
  }
  await update($, configAtom, () => cfg)
  return cfg
}

async function writeHeartbeat($: any, value: 'on' | 'off') {
  try {
    const id = await $.session.id()
    const path = heartbeatPath(await envPaths($), id)
    if (path) await $.fs.write(path, `${value}\n`)
  } catch {
    /* best effort: the classic statusline then just prints in full */
  }
}

async function syncHeartbeat($: any, cfg: HudConfig) {
  // "on" only while a band is actually drawn (bandSurface is cleared when the
  // band hook had nothing to show), so the statusline never shrinks for nothing.
  const wantOn = cfg.enabled && cfg.band && mem.bandSurface !== null
  // First call after a (re)load always writes, so a heartbeat left "on" by a
  // previous module instance cannot outlive the mod being switched off.
  // "on" is rewritten every call: the statusline treats an old file as off.
  if (!wantOn && mem.heartbeatIsOn === false) return
  await writeHeartbeat($, wantOn ? 'on' : 'off')
  mem.heartbeatIsOn = wantOn
}

/** The JSON the data helper reads on stdin (also handed to `hud-web.sh on`, so the web page asks the helper the same question). */
function helperStdin(cfg: HudConfig, cwd: string, sessionId: string): string {
  return JSON.stringify({ cwd, session_id: sessionId, ci: cfg.ci ?? null, ci_ttl: cfg.pollSeconds, show_version: cfg.version, show_bus: cfg.fields.includes('bus'), show_local: cfg.fields.includes('local'), show_trend: cfg.trend !== false, queue_source: cfg.queue?.source ?? 'default-branch', rca_grace_minutes: cfg.rcaGraceMinutes, issues: cfg.issues ? { repo: cfg.issues.repo, gh_config_dir: cfg.issues.ghConfigDir } : null })
}

async function refresh($: any, cfg: HudConfig) {
  if (!cfg.enabled) return
  mem.lastHelperAt = await $.clock.now()
  let helper = null
  let isOk = false
  // The repo cell follows the session cwd, so /cd and a shell cd both move it; root() only feeds "(root: X)".
  const where = await readWhere($)
  mem.lastWhere = `${where.cwd}\n${where.root ?? ''}`
  // Before the helper, so its mode and accepted reading already count this session's.
  const usage = await readUsage($, mem.lastHelperAt)
  await writeRateCache($, usage, mem.lastHelperAt)
  try {
    const cwd: string = where.cwd
    const sessionId: string = await $.session.id()
    const argv = ['bash', `${$.plugin.root}/hud/scripts/hud-data.sh`, '--json']
    const res = await $.process.run(argv, {
      cwd,
      stdin: helperStdin(cfg, cwd, sessionId),
      timeoutMs: 5000,
    })
    helper = res.exitCode === 0 ? parseHelper(res.stdout) : null
    isOk = helper !== null
  } catch {
    isOk = false
  }
  let agents: ReadonlyArray<{ status: string }> = []
  try {
    agents = await $.agent.list()
  } catch {
    agents = []
  }
  // Read whether or not the `rate` cell is on: /hud details always draws the usage rows from it.
  const rateHistory = await readRateHistory($, 'history', usage.rateResetsAt)
  const rate7History = await readRateHistory($, 'history-week', usage.rate7ResetsAt)
  if (isOk && helper) {
    // A different working tree than last time (or a different folder outside any repo) is a move.
    const key = helper.repo_root ?? (helper.cwd || where.cwd)
    if (mem.lastRepoKey !== null && key !== mem.lastRepoKey) mem.movedLeft = MOVED_REFRESHES
    else if (mem.movedLeft > 0) mem.movedLeft -= 1
    mem.lastRepoKey = key
  }
  await update($, snapshotAtom, (prev: Snapshot) => ({
    ...prev,
    ...usage,
    rateHistory,
    rate7History,
    moved: mem.movedLeft > 0,
    sessionRoot: where.root,
    helper: isOk ? helper : prev.helper,
    stale: !isOk,
    jobs: countJobs(agents),
  }))
}

async function readUsage($: any, now: number): Promise<Partial<Snapshot>> {
  try {
    const u = await $.session.usage()
    return stampedPart(u, now)
  } catch {
    return {}
  }
}

/** `usagePart` plus when each rate-limit reading was last brought or confirmed by a response (`now` in ms). */
function stampedPart(u: any, now: number): Partial<Snapshot> {
  const out = usagePart(u)
  if (!Array.isArray(u?.rateLimits)) return out
  mem.usageSeen = stampUsage(mem.usageSeen, out, typeof u.cost?.usd === 'number' ? u.cost.usd : null, now / 1000)
  return { ...out, rateAsOf: mem.usageSeen.five?.asOf, rate7AsOf: mem.usageSeen.seven?.asOf }
}

function usagePart(u: any): Partial<Snapshot> {
  // Only the units present in `u` are returned, so a partial measurement
  // (say context alone) never wipes the others.
  const out: Partial<Snapshot> = {}
  if (u?.context) {
    const percent = u.context.percent
    out.ctxLeft = typeof percent === 'number' ? Math.max(0, 100 - percent) : null
  }
  if (Array.isArray(u?.rateLimits)) {
    const five = u.rateLimits.find((r: any) => r?.kind === 'five_hour' || r?.kind === 'fiveHour')
    out.rateUsed = typeof five?.percentUsed === 'number' ? five.percentUsed : null
    out.rateResetsAt = resetEpochSec(five?.resetsAt ?? five?.resets_at ?? five?.resetAt)
    const seven = u.rateLimits.find((r: any) => r?.kind === 'seven_day' || r?.kind === 'sevenDay')
    out.rate7Used = typeof seven?.percentUsed === 'number' ? seven.percentUsed : null
    out.rate7ResetsAt = resetEpochSec(seven?.resetsAt ?? seven?.resets_at ?? seven?.resetAt)
  }
  return out
}

/**
 * Hands the engine's rate limits to hud-rate-cache.sh, which keeps the latest snapshot on disk for the autopilot
 * (only the HUD sees them). Best effort and silent: no limits (API-key use), no write, a failure changes nothing.
 */
async function writeRateCache($: any, usage: Partial<Snapshot>, now: number) {
  try {
    const win = (used: number | null | undefined, resetsAt: number | null | undefined, asOf: number | undefined) =>
      typeof used === 'number' ? { used_percentage: used, ...(typeof resetsAt === 'number' ? { resets_at: resetsAt } : {}), ...(typeof asOf === 'number' ? { as_of: asOf } : {}) } : undefined
    const body = JSON.stringify({ five_hour: win(usage.rateUsed, usage.rateResetsAt, usage.rateAsOf), seven_day: win(usage.rate7Used, usage.rate7ResetsAt, usage.rate7AsOf) })
    if (body === '{}') return
    if (body === mem.lastRateBody && now - mem.lastRateAt < RATE_CACHE_REFRESH_MS) return
    mem.lastRateBody = body
    mem.lastRateAt = now
    await $.process.run(['bash', `${$.plugin.root}/hud/scripts/hud-rate-cache.sh`, 'write'], { stdin: body, timeoutMs: 3000 })
  } catch {
    /* the cache is an extra: never disturb the band */
  }
}

/**
 * The usage samples of a live window from hud-rate-cache.sh's snapshot log, for its strip: `history` is the 5-hour window (one
 * per 15-minute slot), `history-week` the 7-day one (one per hour). Run right after `writeRateCache` so the newest slot is in.
 * Best effort and silent: any failure, or output that is not a JSON array of {t, u} numbers, means no history (the strip then
 * shows gaps). Not called on the render path.
 */
async function readRateHistory($: any, verb: 'history' | 'history-week', resetsAt: number | null | undefined): Promise<Snapshot['rateHistory']> {
  if (typeof resetsAt !== 'number') return undefined
  try {
    const res = await $.process.run(['bash', `${$.plugin.root}/hud/scripts/hud-rate-cache.sh`, verb, String(resetsAt)], { timeoutMs: 3000 })
    if (res.exitCode !== 0 || !String(res.stdout).trim()) return undefined
    const v = JSON.parse(String(res.stdout))
    if (!Array.isArray(v)) return undefined
    return v.filter((x: any) => typeof x?.t === 'number' && Number.isFinite(x.t) && typeof x?.u === 'number' && Number.isFinite(x.u)).map((x: any) => ({ t: x.t, u: x.u }))
  } catch {
    return undefined
  }
}

async function mirrorStatus($: any, cfg: HudConfig) {
  // VS Code draws no band: mirror a compact line there. Elsewhere clear it.
  try {
    if (cfg.enabled && cfg.band && mem.surface === 'vscode') {
      $.ui.status(compactLine(await read($, snapshotAtom), cfg))
    } else {
      $.ui.status(undefined)
    }
  } catch {
    /* ignore */
  }
}

async function tick($: any) {
  try {
    await tickOnce($)
  } catch {
    /* never throws: a failed tick leaves the previous state */
  }
}

async function tickOnce($: any) {
  const cfg = await loadConfig($)
  if (!cfg.enabled) {
    await syncHeartbeat($, cfg)
    await mirrorStatus($, cfg)
    return
  }
  const now = await $.clock.now()
  // Poll on the configured interval, or at once when the session moved (a /cd
  // changes cwd and root; both are cheap in-process reads on every 5 s tick).
  const where = await readWhere($)
  const moved = mem.lastWhere !== null && mem.lastWhere !== `${where.cwd}\n${where.root ?? ''}`
  if (moved || now - mem.lastHelperAt >= cfg.pollSeconds * 1000) await refresh($, cfg)
  await syncHeartbeat($, cfg)
  await mirrorStatus($, cfg)
}


export const register: Register = on => {
  serveTools(on)
  on('session.start', async ($, e, next) => {
    try {
      mem.surface = e.surface ?? null
      if (!mem.started) {
        mem.started = true
        try {
          await $.command.register({ name: 'hud', description: 'ccxp-hud: on | off | status | details | config | help | web on|off|status|open' })
        } catch {
          /* the command is optional */
        }
        await registerTools($)
        // The timer ticks at the minimum poll; each tick gates on the configured poll.
        $.clock.every(5000, () => {
          void tick($)
        })
      }
      await tick($)
    } catch {
      /* the module stays inert; the session is never broken by the hud */
    }
    return next(e)
  })

  on('session.measure', async ($, e, next) => {
    try {
      // Looked at even while the HUD is off: a reading's time is when it arrived, not when it was next drawn.
      const part = stampedPart(e, await $.clock.now())
      const cfg = await read($, configAtom)
      if (cfg.enabled) await update($, snapshotAtom, (prev: Snapshot) => ({ ...prev, ...part }))
    } catch {
      /* ignore */
    }
    return next(e)
  })

  on('turn.complete', async ($, e, next) => {
    try {
      const cfg = await read($, configAtom)
      if (cfg.enabled) await refresh($, cfg)
    } catch {
      /* ignore */
    }
    return next(e)
  })

  // /cd moves the session to another directory. Refresh once it has run so the band
  // names the new repo now, not at the next tick. UNVERIFIED that this fires for the
  // built-in /cd; the 5 s tick above covers it either way.
  on('command.run', { command: 'cd' }, async ($, e, next) => {
    const out = await next(e)
    try {
      const cfg = await read($, configAtom)
      if (cfg.enabled) await refresh($, cfg)
    } catch {
      /* ignore */
    }
    return out
  })

  on('command.run', { command: 'hud' }, async ($, e) => {
    const rawArgs = String((e as any).args ?? '').trim()
    // `/hud config <url>`: the text after `config` (quotes or not) is the CI answer; everything else is matched on the first word only.
    const configRest = /^config(?:\s+([\s\S]*))?$/i.exec(rawArgs)
    const helpRest = /^help(?:\s+([\s\S]*))?$/i.exec(rawArgs)
    // `/hud config` alone, or `/hud config show`, prints the effective configuration; `edit` or a URL opens the dialog.
    const cfgArg = (configRest?.[1] ?? '').trim()
    const editMatch = /^edit(?:\s+([\s\S]*))?$/i.exec(cfgArg)
    const isShow = cfgArg === '' || cfgArg.toLowerCase() === 'show'
    const dialogCi = (editMatch ? (editMatch[1] ?? '') : cfgArg).trim() || undefined
    // `/hud web on [--port N] | off | status | open`: the local web dashboard (hud/scripts/hud-web.sh).
    const webRest = /^web(?:\s+([\s\S]*))?$/i.exec(rawArgs)
    const arg = webRest ? 'web' : helpRest ? 'help' : configRest ? (isShow ? 'configshow' : 'config') : rawArgs.toLowerCase()
    try {
      const env = await envPaths($)
      const file = configPaths(env).user
      if (arg === 'on' || arg === 'off') {
        if (!file) return { text: 'ccxp-hud: cannot find the config dir. Edit ccxp-hud.json by hand: {"enabled": ' + (arg === 'on') + '}' }
        try {
          const text = await readForWrite($, file)
          if (!isRewritable(text)) return { text: `ccxp-hud: ${file} is not a valid JSON object, so it was left alone. Fix or remove it, then run /hud ${arg} again.` }
          await $.fs.write(file, withEnabled(text, arg === 'on'))
        } catch {
          return { text: `ccxp-hud: could not write ${file}. Set "enabled": ${arg === 'on'} in it by hand.` }
        }
        const cfg = await loadConfig($)
        if (cfg.enabled) await refresh($, cfg)
        await syncHeartbeat($, cfg)
        await mirrorStatus($, cfg)
        return { text: `ccxp-hud ${cfg.enabled ? 'on' : 'off'} (${file}). Takes effect now.` }
      }
      if (arg === 'details') {
        // Toggle: the expanded view is a live part of the band, so the flag lives in an atom the band reads.
        const cfg = await read($, configAtom)
        if (!cfg.enabled || !cfg.band) return { text: 'ccxp-hud: the band is off, so there are no details to show. Run /hud on first.' }
        const isOn = !(await read($, detailsAtom))
        await update($, detailsAtom, () => isOn)
        if (isOn) await refresh($, cfg) // fresh numbers in the first draw
        return {
          text: isOn
            ? 'ccxp-hud details on: the band is expanded and updates live. Run /hud details again to collapse it.'
            : 'ccxp-hud details off: back to the one-line band.',
        }
      }
      if (arg === 'web') {
        const words = (webRest?.[1] ?? '').trim().split(/\s+/).filter(Boolean)
        const verb = (words[0] ?? '').toLowerCase()
        if (!['on', 'off', 'status', 'open'].includes(verb)) return { text: 'ccxp-hud web: usage /hud web on [--port N] | off | status | open. See /hud help web.' }
        let cwd = ''
        let sessionId = ''
        try {
          cwd = (await readWhere($)).cwd
          sessionId = (await $.session.id()) || ''
        } catch {
          /* no session id: the script says so and runs without liveness checking */
        }
        const cfg = await read($, configAtom)
        const res = await $.process.run(['bash', `${$.plugin.root}/hud/scripts/hud-web.sh`, verb, ...words.slice(1)], {
          cwd: cwd || undefined,
          stdin: verb === 'on' ? helperStdin(cfg, cwd, sessionId) : undefined,
          timeoutMs: 20000,
        })
        const out = `${String(res.stdout ?? '')}${String(res.stderr ?? '')}`.trim()
        return { text: out || `ccxp-hud web ${verb}: no output (exit ${res.exitCode}).` }
      }
      if (arg === 'help') {
        let source: string | undefined
        try {
          source = await $.fs.read(`${$.plugin.root}/hud/HELP.md`)
        } catch {
          source = undefined
        }
        return { text: helpText(source, (helpRest?.[1] ?? '').trim()) }
      }
      if (arg === 'configshow') {
        let root: string | undefined
        try {
          root = await $.session.root()
        } catch {
          root = undefined
        }
        const paths = configPaths(env, root)
        // Literal names only: `claude plugin validate` rejects a non-literal $.env.get argument, so no loop over ENV_NAMES.
        const read = async (get: () => Promise<unknown>) => {
          try {
            return ((await get()) as string | undefined) || undefined
          } catch {
            return undefined
          }
        }
        const vars: Record<(typeof ENV_NAMES)[number], string | undefined> = {
          CLAUDE_CONFIG_DIR: await read(() => $.env.get('CLAUDE_CONFIG_DIR')),
          HOME: await read(() => $.env.get('HOME')),
          NO_COLOR: await read(() => $.env.get('NO_COLOR')),
          HUD_CACHE_DIR: await read(() => $.env.get('HUD_CACHE_DIR')),
          HUD_CACHE_TTL: await read(() => $.env.get('HUD_CACHE_TTL')),
          HUD_CI_STATE_DIR: await read(() => $.env.get('HUD_CI_STATE_DIR')),
          HUD_NIGHTLY_STATE_DIR: await read(() => $.env.get('HUD_NIGHTLY_STATE_DIR')),
          HUD_NIGHTLY_OFF: await read(() => $.env.get('HUD_NIGHTLY_OFF')),
          HUD_NIGHTLY_REPO: await read(() => $.env.get('HUD_NIGHTLY_REPO')),
          HUD_NIGHTLY_WORKFLOW: await read(() => $.env.get('HUD_NIGHTLY_WORKFLOW')),
          HUD_NIGHTLY_TTL: await read(() => $.env.get('HUD_NIGHTLY_TTL')),
          HUD_KPI_DIR: await read(() => $.env.get('HUD_KPI_DIR')),
          HUD_KPI_OFF: await read(() => $.env.get('HUD_KPI_OFF')),
          HUD_ISSUES_STATE_DIR: await read(() => $.env.get('HUD_ISSUES_STATE_DIR')),
          HUD_ISSUES_TTL: await read(() => $.env.get('HUD_ISSUES_TTL')),
          HUD_QUEUE_STATE_DIR: await read(() => $.env.get('HUD_QUEUE_STATE_DIR')),
          HUD_QUEUE_FETCH_TTL: await read(() => $.env.get('HUD_QUEUE_FETCH_TTL')),
          HUD_BEHIND_STATE_DIR: await read(() => $.env.get('HUD_BEHIND_STATE_DIR')),
          HUD_BEHIND_TTL: await read(() => $.env.get('HUD_BEHIND_TTL')),
          HUD_BEHIND_FETCH: await read(() => $.env.get('HUD_BEHIND_FETCH')),
          HUD_TREND_STATE_DIR: await read(() => $.env.get('HUD_TREND_STATE_DIR')),
          HUD_TREND_TTL: await read(() => $.env.get('HUD_TREND_TTL')),
          HUD_TREND_OFF: await read(() => $.env.get('HUD_TREND_OFF')),
          CCXP_BELL: await read(() => $.env.get('CCXP_BELL')),
          CCXP_BELL_SECONDS: await read(() => $.env.get('CCXP_BELL_SECONDS')),
        }
        return { text: configReport({ paths, userText: await readText($, paths.user), projectText: await readText($, paths.project), env: vars }) }
      }
      if (arg === 'config') {
        let root: string | undefined
        try {
          root = await $.session.root()
        } catch {
          root = undefined
        }
        const text = await configureHud({
          ask: (question, options) => $.ui.ask(question, options),
          paths: configPaths(env, root),
          read: path => readForWrite($, path),
          write: (path, body) => $.fs.write(path, body),
        }, { ci: dialogCi })
        await loadConfig($)
        return { text }
      }
      const cfg = await read($, configAtom)
      return { text: `ccxp-hud is ${cfg.enabled ? 'on' : 'off'}. Config: ${file ?? '(unknown)'}. Usage: /hud on | off | status | details | config [edit] | help [topic] | web on [--port N] | off | status | open` }
    } catch {
      return { text: 'ccxp-hud: something went wrong; the session is unaffected.' }
    }
  })

  on('ui.render', { component: 'UserMessage' }, async ($, e, next) => {
    const cfg = await read($, configAtom)
    if (!cfg.enabled || !cfg.userMessage) return next(e)
    // Only the person's own composer rows; notifications and peers keep the engine's drawing.
    if (e.props?.origin?.kind !== 'composer') return next(e)
    // Desktop and VS Code draw their own frames: leave those rows alone.
    if (e.surface !== 'terminal') return next(e)
    const inner = await next(e)
    return userMessageTree($.ui.resolve(e), cfg, inner)
  }).catch(($, e, next) => next(e))

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const cfg = await read($, configAtom)
    if (!cfg.enabled || !cfg.band || e.props.hasSurvey) return next(e)
    const expanded = await read($, detailsAtom)
    const tree = bandTree($.ui.resolve(e), await read($, snapshotAtom), cfg, e.props.bodyColumns, expanded, e.props.maxRows, await noColorOf($))
    mem.bandSurface = tree ? e.surface : null
    return tree ?? next(e)
  }).catch(($, e, next) => next(e))
}
