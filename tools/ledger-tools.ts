// The first tools of the distill chain (distill/SKILL.md, "The last stage: tools"; T20261222-752168).
//
// Each tool is a thin wrapper over a tested script: typed input in, one argument vector (never a shell
// string), a JSON answer out. The scripts stay the engine and keep working without the tools. Owner-only
// actions (authorizations, recording decisions, releases, deletes) get no tool.
//
// Tools are served at `tool.run`, which runs after the permission check, so allow and deny rules apply to
// them as to any tool. Hooks that watch Bash commands do not see them: the input checks below stand in,
// and a tool that takes free text asks the secret guard about the command Bash would have run.

/** At most this many tools in the plugin: each one costs context in every session. */
export const TOOL_CAP = 8
/** At most this many bytes per tool for name, description and input schema together. */
export const SPEC_BYTES_CAP = 1800

// Token shapes no input may carry, even where the guard cannot run (it needs python3).
const SECRET = /gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(?<![A-Za-z0-9_-])sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|BEGIN [A-Z ]*PRIVATE KEY|hooks\.slack\.com\/services\/T[A-Za-z0-9]+\/B[A-Za-z0-9]+\/[A-Za-z0-9]+/
const FLAGS = ['autopilot', 'needs-confirmation', 'detached', 'repo-changing']
// Keys a tool event carries beside the tool's own arguments.
const ENVELOPE = ['tool', 'tool_use_id', 'agentId', 'requestMeta', 'consent']

type Input = Record<string, unknown>
type Run = {
  /** Script path under the plugin root, then its arguments. */
  script: string
  args: string[]
  stdin?: string
  /** True when the input holds free text: the secret guard is asked before the script runs. */
  guard?: boolean
  /** The answer from the script's output; undefined when the output is not what it should be. */
  answer: (stdout: string, stderr: string) => Record<string, unknown> | undefined
}
type Tool = {
  spec: {
    name: string
    description: string
    inputSchema: { type: 'object'; properties: Record<string, unknown>; required?: string[]; additionalProperties: false }
    isDeferred: true
  }
  /** Throws an Error with the reason when the input is bad. */
  plan: (input: Input) => Run
}

const LEDGER = 'hud/scripts/ledger.sh'
const LINES = 'agent-pairing/scripts/line-counter.sh'

function whole(input: Input, key: string, max: number, range: string): number {
  const v = input[key]
  if (typeof v !== 'number' || !Number.isInteger(v) || v < 1 || v > max) throw new Error(`${key} must be a whole number${range}`)
  return v
}

/** An optional one-line string; undefined when absent. */
function line(input: Input, key: string, max: number): string | undefined {
  const v = input[key]
  if (v === undefined) return undefined
  if (typeof v !== 'string' || v.trim() === '') throw new Error(`${key} must be a non-empty string`)
  if (v.length > max) throw new Error(`${key} is longer than ${max} characters`)
  if (/[\x00-\x1f\x7f]/.test(v)) throw new Error(`${key} has a control character`)
  if (SECRET.test(v)) throw new Error(`${key} looks like it holds a credential`)
  return v
}

const warned = (stderr: string) => (stderr.trim() ? { warning: stderr.trim() } : {})
const job = { type: 'integer', minimum: 1, description: 'Job number' }

export const TOOLS: Tool[] = [
  {
    spec: {
      name: 'job_next',
      description: 'Reserve the next job number in this session\'s ccxp job ledger. Use it before naming a new job (same as `ledger.sh job next`). Answers {ok, job}.',
      inputSchema: { type: 'object', properties: {}, additionalProperties: false },
      isDeferred: true,
    },
    plan: () => ({
      script: LEDGER,
      args: ['job', 'next'],
      answer: stdout => (/^\d+\s*$/.test(stdout) ? { ok: true, job: Number(stdout) } : undefined),
    }),
  },
  {
    spec: {
      name: 'job_start',
      description: 'Record a job as running in the ccxp job ledger (same as `ledger.sh start <job> <title> ...`). Give the number from job_next, a short title, and the full job prompt as `prompt` so the job can be resumed. Answers {ok, job, title, prompt_saved}.',
      inputSchema: {
        type: 'object',
        properties: {
          job,
          title: { type: 'string', maxLength: 120 },
          context: { type: 'string', description: 'Absolute path of the job\'s briefing file' },
          prompt: { type: 'string', description: 'The job prompt, saved for resume; no secrets' },
          agent: { type: 'string', description: 'Agent type and model, type/model' },
          flags: { type: 'array', items: { enum: FLAGS } },
          task: { type: 'string', description: 'Task id T<id>; not together with no_task' },
          no_task: { type: 'string', description: 'Why this job has no task id' },
          thread: { type: 'string', description: 'Thread slug or old ref' },
          class: { type: 'string', description: 'Job class of a dispatch; the script picks its lane (job-route.py classes)' },
          no_local: { type: 'string', description: 'Claude classes only: why no part of the job can go local (counted); docs, research, record-answers and review need it or a local step (local-lane.md)' },
        },
        required: ['job', 'title'],
        additionalProperties: false,
      },
      isDeferred: true,
    },
    plan: input => {
      // Six digits: a slip like 999999999 would push the next number past what the script accepts.
      const n = whole(input, 'job', 999_999, '')
      if (typeof input.title !== 'string' || input.title.trim() === '') throw new Error('title is required')
      const title = line(input, 'title', 120)!
      // The title is a positional argument: a leading dash would read as an option.
      if (title.startsWith('-')) throw new Error('title must not start with "-"')
      const args = ['start', String(n), title]
      const context = line(input, 'context', 500)
      if (context !== undefined && !context.startsWith('/')) throw new Error('context must be an absolute path')
      const agent = line(input, 'agent', 80)
      let flags: string | undefined
      if (input.flags !== undefined) {
        const list = input.flags
        if (!Array.isArray(list) || !list.every(f => FLAGS.includes(f))) throw new Error(`flags takes a list from: ${FLAGS.join(', ')}`)
        // An empty list says nothing: `--flags ""` would erase the flags a restarted job already has.
        flags = list.length ? list.join(',') : undefined
      }
      const task = line(input, 'task', 40)
      if (task !== undefined && !/^T(\d{8}-\d{6}|\d{1,6})$/.test(task)) throw new Error('task must look like T20261121-412600')
      const noTask = line(input, 'no_task', 200)
      if (task !== undefined && noTask !== undefined) throw new Error('task and no_task are exclusive')
      const thread = line(input, 'thread', 80)
      if (thread !== undefined && !/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(thread)) throw new Error('thread must be a slug or an old ref')
      const jobClass = line(input, 'class', 31)
      if (jobClass !== undefined && !/^[a-z][a-z-]*$/.test(jobClass)) throw new Error('class must be a job class, such as code')
      const noLocal = line(input, 'no_local', 200)
      const options: [string, string | undefined][] = [
        ['--class', jobClass], ['--no-local', noLocal],
        ['--context', context], ['--agent', agent], ['--flags', flags], ['--task', task], ['--no-task', noTask], ['--thread', thread],
      ]
      for (const [flag, value] of options) if (value !== undefined) args.push(flag, value)
      let stdin: string | undefined
      if (input.prompt !== undefined) {
        if (typeof input.prompt !== 'string' || input.prompt.trim() === '') throw new Error('prompt is empty')
        // The script keeps the first 200000 bytes; refuse rather than cut.
        if (new TextEncoder().encode(input.prompt).length > 200_000) throw new Error('prompt is longer than 200000 bytes')
        if (SECRET.test(input.prompt)) throw new Error('prompt looks like it holds a credential')
        stdin = input.prompt
        args.push('--prompt-stdin')
      }
      return {
        script: LEDGER,
        args,
        stdin,
        guard: true,
        answer: (_, stderr) => ({ ok: true, job: n, title, prompt_saved: stdin !== undefined, ...warned(stderr) }),
      }
    },
  },
  {
    spec: {
      name: 'job_finish',
      description: 'Remove a finished or stopped job from the running list of the ccxp job ledger (same as `ledger.sh finish <job>`). Answers {ok, job, warning?}.',
      inputSchema: { type: 'object', properties: { job }, required: ['job'], additionalProperties: false },
      isDeferred: true,
    },
    plan: input => {
      const n = whole(input, 'job', 999_999_999, '')
      return { script: LEDGER, args: ['finish', String(n)], answer: (_, stderr) => ({ ok: true, job: n, ...warned(stderr) }) }
    },
  },
  {
    spec: {
      name: 'reserve_lines',
      description: 'Reserve the next reply line numbers of the ccxp-agent persona (same as `line-counter.sh reserve <count>`). Answers {ok, prefixes}: start each line of the reply with its prefix, in order.',
      inputSchema: {
        type: 'object',
        properties: { count: { type: 'integer', minimum: 1, maximum: 400, description: 'How many lines' } },
        required: ['count'],
        additionalProperties: false,
      },
      isDeferred: true,
    },
    plan: input => {
      const count = whole(input, 'count', 400, ' from 1 to 400')
      return {
        script: LINES,
        args: ['reserve', String(count)],
        answer: stdout => {
          const prefixes = stdout.split('\n').filter(Boolean)
          return prefixes.length === count && prefixes.every(p => /^`[ \d]{2}\d`$/.test(p)) ? { ok: true, prefixes } : undefined
        },
      }
    },
  },
]

const quoted = (arg: string) => `'${arg.replace(/'/g, `'\\''`)}'`

/**
 * Ask the plugin's Bash secret guard about the command these same fields would have made, so the tool
 * refuses what Bash refuses. The text is only analyzed, never run. Where they differ, the tool is the
 * stricter one: an allow-list glob written for the Bash form may not match, and SECRET has no override.
 */
async function askGuard($: any, run: Run, cwd: string): Promise<void> {
  const command = [`bash ${run.script}`, ...run.args.map(quoted)].join(' ')
    + (run.stdin === undefined ? '' : ` <<'CCXP_PROMPT_EOF'\n${run.stdin}\nCCXP_PROMPT_EOF`)
  const out = await $.process.run(['bash', `${$.plugin.root}/hooks/secret-guard.sh`], {
    cwd,
    stdin: JSON.stringify({ tool_name: 'Bash', tool_input: { command }, cwd }),
    timeoutMs: 10_000,
  })
  if (!out.stdout.trim()) return
  const verdict = JSON.parse(out.stdout).hookSpecificOutput
  if (verdict?.permissionDecision === 'deny') throw new Error(verdict.permissionDecisionReason)
}

const masked = (text: string) => text.trim().slice(0, 500).replace(new RegExp(SECRET, 'g'), '[masked]')

async function serve($: any, tool: Tool, e: Input): Promise<{ result: string } | { deny: string }> {
  const name = tool.spec.name
  try {
    const input: Input = {}
    for (const [key, value] of Object.entries(e)) {
      if (ENVELOPE.includes(key) || value === undefined) continue
      if (!(key in tool.spec.inputSchema.properties)) throw new Error(`unknown input: ${key}`)
      input[key] = value
    }
    const run = tool.plan(input)
    // The session id makes the script pick the ledger this session's Bash commands write.
    const sessionId = await $.session.id()
    const cwd = await $.session.cwd()
    if (run.guard) await askGuard($, run, cwd)
    const out = await $.process.run(['bash', `${$.plugin.root}/${run.script}`, ...run.args], {
      cwd,
      env: sessionId ? { CCXP_SESSION: sessionId } : {},
      ...(run.stdin === undefined ? {} : { stdin: run.stdin }),
      timeoutMs: 30_000,
    })
    if (out.exitCode !== 0) throw new Error(masked(out.stderr) || `the script failed with exit ${out.exitCode}`)
    const answer = run.answer(out.stdout, masked(out.stderr))
    if (!answer) throw new Error(`unexpected output from the script: ${masked(out.stdout)}`)
    return { result: JSON.stringify(answer) }
  } catch (err) {
    return { deny: `${name}: ${err instanceof Error ? err.message : String(err)}` }
  }
}

/** Register the tools (from the module's one `session.start` hook). Where the engine refuses, the scripts are used as before. */
export async function registerTools($: any): Promise<void> {
  for (const tool of TOOLS) {
    try {
      await $.tool.register(tool.spec)
    } catch (err) {
      $.ui.log(`ccxp tool ${tool.spec.name} not registered: ${String(err)}`, { to: 'debug' })
    }
  }
}

/** Serve the tools' calls. One line each: the engine reads the matchers from the source. */
export function serveTools(on: any): void {
  on('tool.run', { tool: 'mcp__ccxp-skills__job_next' }, ($: any, e: Input) => serve($, TOOLS[0]!, e))
  on('tool.run', { tool: 'mcp__ccxp-skills__job_start' }, ($: any, e: Input) => serve($, TOOLS[1]!, e))
  on('tool.run', { tool: 'mcp__ccxp-skills__job_finish' }, ($: any, e: Input) => serve($, TOOLS[2]!, e))
  on('tool.run', { tool: 'mcp__ccxp-skills__reserve_lines' }, ($: any, e: Input) => serve($, TOOLS[3]!, e))
}
