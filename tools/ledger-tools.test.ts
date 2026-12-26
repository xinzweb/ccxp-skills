import { expect, test } from 'claude-code/testing'

import { SPEC_BYTES_CAP, TOOL_CAP, TOOLS } from './ledger-tools'

type Seen = { argv: string[]; init: any }
type Answer = { exitCode?: number; stdout?: string; stderr?: string; guard?: string }

const isGuard = (e: any) => String(e.argv[1]).endsWith('/hooks/secret-guard.sh')

let guarded: string[] = []

// Stands for the engine beneath the tools: records what would have run.
function world(on: any, seen: Seen[], answer: Answer = {}) {
  on('session.id', () => ({ value: 'sess-42' }))
  on('session.cwd', () => ({ value: '/proj' }))
  on('process.run', (_: any, e: any) => {
    if (isGuard(e)) {
      guarded.push(JSON.parse(e.init.stdin).tool_input.command)
      return { value: { exitCode: 0, stdout: answer.guard ?? '', stderr: '' } }
    }
    seen.push({ argv: [...e.argv], init: e.init })
    return { value: { exitCode: answer.exitCode ?? 0, stdout: answer.stdout ?? '', stderr: answer.stderr ?? '' } }
  })
}

const call = ($: any, name: string, input: Record<string, unknown>) =>
  $.tool.call({ tool: `mcp__ccxp-skills__${name}`, ...input })
// An error reaches the caller as `{ isError: true, text }`; a good answer is JSON in `result`.
const why = (out: any): string | undefined => (out.isError ? out.text : undefined)

const script = (argv: string[]) => argv[1]!.replace(/^.*?\/(hud|agent-pairing)\//, '$1/')

test('the cap: few tools, small specs, all deferred, no owner-only action', () => {
  expect(TOOLS.length).toBeLessThanOrEqual(TOOL_CAP)
  expect(TOOL_CAP).toBe(8)
  expect(TOOLS.map(t => t.spec.name)).toEqual(['job_next', 'job_start', 'job_finish', 'reserve_lines'])
  for (const t of TOOLS) {
    expect(new TextEncoder().encode(JSON.stringify(t.spec)).length).toBeLessThanOrEqual(SPEC_BYTES_CAP)
    expect(t.spec.isDeferred).toBe(true)
    expect((t.spec.inputSchema as any).additionalProperties).toBe(false)
  }
})

test('session.start registers every tool', async ($, on) => {
  const names: string[] = []
  on('tool.register', (_: any, e: any) => {
    names.push(e.name)
    return { value: { tool: `mcp__ccxp-skills__${e.name}` } }
  })
  on('session.start', (_: any, e: any) => ({ cwd: e.cwd }))
  await $.session.start({ cwd: '/proj' } as any)
  for (const t of TOOLS) expect(names).toContain(t.spec.name)
})

test('job_next runs ledger.sh job next in this session and answers the number', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen, { stdout: '17\n' })
  const out = await call($, 'job_next', {})
  expect(JSON.parse(out.result as string)).toEqual({ ok: true, job: 17 })
  expect(seen[0]!.argv[0]).toBe('bash')
  expect(script(seen[0]!.argv)).toBe('hud/scripts/ledger.sh')
  expect(seen[0]!.argv.slice(2)).toEqual(['job', 'next'])
  expect(seen[0]!.init.env).toEqual({ CCXP_SESSION: 'sess-42' })
  expect(seen[0]!.init.cwd).toBe('/proj')
})

test('job_start passes every field as its own argument and the prompt on stdin', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen)
  const title = 'fix "quotes" $(and) `ticks`; rm x'
  const out = await call($, 'job_start', {
    job: 7,
    title,
    context: '/tmp/ctx/7.md',
    prompt: "line one\nit's two\n",
    agent: 'general-purpose/opus',
    flags: ['repo-changing', 'detached'],
    task: 'T20261222-752168',
    thread: 'r7',
  })
  expect(JSON.parse(out.result as string)).toEqual({ ok: true, job: 7, title, prompt_saved: true })
  expect(seen[0]!.argv.slice(2)).toEqual([
    'start', '7', title,
    '--context', '/tmp/ctx/7.md',
    '--agent', 'general-purpose/opus',
    '--flags', 'repo-changing,detached',
    '--task', 'T20261222-752168',
    '--thread', 'r7',
    '--prompt-stdin',
  ])
  expect(seen[0]!.init.stdin).toBe("line one\nit's two\n")
})

test('job_start passes the job class and the no-local reason, and refuses a class that is no word', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen)
  await call($, 'job_start', { job: 9, title: 'fix it', class: 'code', no_local: 'needs a shell' })
  expect(seen[0]!.argv.slice(2)).toEqual(['start', '9', 'fix it', '--class', 'code', '--no-local', 'needs a shell'])
  expect(why(await call($, 'job_start', { job: 9, title: 'fix it', class: '--all' }))).toMatch(/class must be a job class/)
})

test('job_start with only a number and a title, and a no-task reason', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen)
  await call($, 'job_start', { job: 8, title: 'look up a thing', no_task: 'read-only lookup' })
  expect(seen[0]!.argv.slice(2)).toEqual(['start', '8', 'look up a thing', '--no-task', 'read-only lookup'])
  expect(seen[0]!.init.stdin).toBeUndefined()
})

test('job_finish answers the number and passes a warning through', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen, { stderr: 'ledger: warning: r7 is a repo-changing job that ended without a task id\n' })
  const out = await call($, 'job_finish', { job: 7 })
  expect(seen[0]!.argv.slice(2)).toEqual(['finish', '7'])
  expect(JSON.parse(out.result as string)).toEqual({
    ok: true,
    job: 7,
    warning: 'ledger: warning: r7 is a repo-changing job that ended without a task id',
  })
})

test('reserve_lines answers the prefixes', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen, { stdout: '`  7`\n`  8`\n' })
  const out = await call($, 'reserve_lines', { count: 2 })
  expect(script(seen[0]!.argv)).toBe('agent-pairing/scripts/line-counter.sh')
  expect(seen[0]!.argv.slice(2)).toEqual(['reserve', '2'])
  expect(JSON.parse(out.result as string)).toEqual({ ok: true, prefixes: ['`  7`', '`  8`'] })
})

const FAKE_TOKEN = `ghp_${'a'.repeat(36)}`
const BAD: [string, Record<string, unknown>, RegExp][] = [
  ['job_next', { job: 1 }, /unknown input: job/],
  ['job_start', { title: 't' }, /job must be a whole number/],
  ['job_start', { job: 0, title: 't' }, /job must be a whole number/],
  ['job_start', { job: '7', title: 't' }, /job must be a whole number/],
  ['job_start', { job: 7 }, /title is required/],
  ['job_start', { job: 7, title: '   ' }, /title is required/],
  ['job_start', { job: 7, title: '--task' }, /title must not start with "-"/],
  ['job_start', { job: 7, title: 'x'.repeat(121) }, /title is longer than 120/],
  ['job_start', { job: 7, title: 'a\nb' }, /title has a control character/],
  ['job_start', { job: 7, title: `token ${FAKE_TOKEN}` }, /title looks like it holds a credential/],
  ['job_start', { job: 7, title: 't', prompt: `use ${FAKE_TOKEN}` }, /prompt looks like it holds a credential/],
  ['job_start', { job: 7, title: 't', prompt: `post to https://hooks.slack.com/services/T0/B0/${'x'.repeat(8)}` }, /prompt looks like it holds a credential/],
  ['job_start', { job: 7, title: 't', prompt: '\u4e2d'.repeat(70_000) }, /prompt is longer than 200000 bytes/],
  ['job_start', { job: 1_000_000, title: 't' }, /job must be a whole number/],
  ['job_start', { job: 7, title: 't', prompt: '' }, /prompt is empty/],
  ['job_start', { job: 7, title: 't', context: 'notes.md' }, /context must be an absolute path/],
  ['job_start', { job: 7, title: 't', flags: ['admin'] }, /flags takes/],
  ['job_start', { job: 7, title: 't', flags: 'detached' }, /flags takes/],
  ['job_start', { job: 7, title: 't', task: 'T1234567' }, /task must look like/],
  ['job_start', { job: 7, title: 't', task: 'T20261222-752168', no_task: 'why' }, /exclusive/],
  ['job_start', { job: 7, title: 't', thread: '../x' }, /thread must be a slug/],
  ['job_start', { job: 7, title: 't', ledger: '/tmp/l.json' }, /unknown input: ledger/],
  ['job_finish', {}, /job must be a whole number/],
  ['reserve_lines', { count: 401 }, /count must be a whole number from 1 to 400/],
  ['reserve_lines', { count: 1.5 }, /count must be a whole number/],
]

test('bad input is refused before anything runs', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen)
  for (const [name, input, reason] of BAD) {
    const out = await call($, name, input)
    expect(why(out)).toMatch(reason)
    expect(why(out)).toMatch(new RegExp(`^${name}: `))
    expect(why(out)).not.toContain(FAKE_TOKEN)
  }
  expect(seen).toHaveLength(0)
})

test('a failing script is an error that carries its message, secrets masked', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen, { exitCode: 2, stderr: `ledger: unknown thread: nope ${FAKE_TOKEN}\n` })
  const out = await call($, 'job_start', { job: 7, title: 't', thread: 'nope' })
  expect(why(out)).toBe('job_start: ledger: unknown thread: nope [masked]')
})

test('unexpected script output is an error, not a made-up number', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen, { stdout: 'oops' })
  expect(why(await call($, 'job_next', {}))).toMatch(/job_next: unexpected output/)
  expect(why(await call($, 'reserve_lines', { count: 1 }))).toMatch(/reserve_lines: unexpected output/)
})

test('job_start asks the secret guard about the command Bash would have run, and obeys it', async ($, on) => {
  const seen: Seen[] = []
  guarded = []
  const reason = 'secret-guard: this command would expose a secret (values are masked here):'
  world(on, seen, { guard: JSON.stringify({ hookSpecificOutput: { permissionDecision: 'deny', permissionDecisionReason: reason } }) })
  const out = await call($, 'job_start', { job: 7, title: "it's a job", no_task: 'why not', prompt: 'the prompt' })
  expect(why(out)).toBe(`job_start: ${reason}`)
  expect(seen).toHaveLength(0)
  expect(guarded).toHaveLength(1)
  expect(guarded[0]).toMatch(/^bash hud\/scripts\/ledger\.sh 'start' '7' 'it'\\''s a job' '--no-task' 'why not' '--prompt-stdin' <<'CCXP_PROMPT_EOF'\nthe prompt\nCCXP_PROMPT_EOF$/)
})

test('job_start runs when the guard says nothing; the number tools never ask it', async ($, on) => {
  const seen: Seen[] = []
  guarded = []
  world(on, seen, { stdout: '3' })
  await call($, 'job_next', {})
  await call($, 'job_finish', { job: 3 })
  expect(guarded).toHaveLength(0)
  expect(why(await call($, 'job_start', { job: 3, title: 't' }))).toBeUndefined()
  expect(guarded).toHaveLength(1)
  expect(seen).toHaveLength(3)
})

test('an empty flags list keeps the stored flags', async ($, on) => {
  const seen: Seen[] = []
  world(on, seen)
  await call($, 'job_start', { job: 7, title: 't', flags: [] })
  expect(seen[0]!.argv.slice(2)).toEqual(['start', '7', 't'])
})
