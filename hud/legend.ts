// ccxp-hud legend: the one table of every glyph the HUD draws, grouped by row. `/hud help legend` prints it (help.ts), so the text
// cannot drift from this table; `pure.test.ts` and `tests/hud_legend.bats` fail when a glyph used in model.ts is missing here.
// Pure (no `$`). Add a glyph to model.ts and the tests send you here.

export type LegendEntry = { glyph: string; meaning: string; example: string }
export type LegendGroup = { name: string; row: string; entries: LegendEntry[] }

const e = (glyph: string, meaning: string, example: string): LegendEntry => ({ glyph, meaning, example })

export const LEGEND: readonly LegendGroup[] = [
  {
    name: 'WORK',
    row: 'the jobs, threads and finished tasks of this session (details WORK row)',
    entries: [
      e('🔨', 'jobs running now', 'WORKING 🔨 3'),
      e('⏳', 'jobs queued: the usage-mode limit refused them, they start when a slot frees (only above 0)', 'WORKING 🔨 2 ⏳ 1'),
      e('🅿️', 'parked: jobs first, then threads', 'READY 🅿️ 2'),
      e('🙋', 'threads waiting on you', 'threads 🙋2'),
      e('📂', 'open threads', 'threads 📂5'),
      e('✓', 'tasks finished in the last 24 hours (AVG = per day over 28 days)', '✓ 23/24h ▲ AVG(28d) = 10.3/day'),
    ],
  },
  {
    name: 'QUEUE',
    row: 'where dev/TODO/queue.md stands',
    entries: [
      e('📋', 'tasks in the queue', '📋44'),
      e('🟢', 'ready to take', '🟢30'),
      e('🔗', 'waiting on dependencies', '🔗6'),
      e('📚', 'epics', '📚3'),
      e('🔒', 'claimed by another session (only above 0)', '🔒2'),
      e('🙋', 'needs a human: an external dependency (only above 0)', '🙋1'),
    ],
  },
  {
    name: 'AUTOPILOT',
    row: 'the unattended /drive loop',
    entries: [
      e('✓', 'tasks merged in the last 24 hours (and after the loop count, the tasks merged so far)', '✓ 8/24h'),
      e('🔁', 'loops run in them', '🔁26'),
      e('▲', 'more than your own average per day', '✓ 8/24h ▲'),
      e('▼', 'fewer than your own average per day', '✓ 3/24h ▼'),
      e('~', 'an estimate: the history is younger than 24 hours (no arrow)', '✓ ~8/24h'),
      e('⏸', 'paused', 'AP ⏸ paused'),
      e('⚠', 'loops in a row that got stuck', 'AP on 2/6h ⚠3'),
    ],
  },
  {
    name: 'BUS',
    row: 'notes between sessions on other accounts or profiles',
    entries: [
      e('⏳', 'notes you sent that the receiver has not been handed yet', 'BUS ⏳2'),
      e('⏰', 'of those, notes waiting more than 4 hours', '⏳2 ⏰1'),
      e('✉', 'unread notes for you', 'BUS ✉2 "home"'),
      e('↑', 'notes sent in the last 14 days (a leading ~ means the count may be low)', 'BUS ↑3 ↓5'),
      e('↓', 'notes received in the last 14 days', 'BUS ↑3 ↓5'),
      e('♥', 'details: another profile has a live session; the age after it is its last activity (green fresh, amber stale)', '"home" ♥ 3m'),
      e('✗', 'details: another profile has no live session', '"home" ✗ 2h'),
      e('⚠', 'another profile uses the same name, so a send is ambiguous', 'BUS "work" ⚠ name shared'),
    ],
  },
  {
    name: 'USAGE',
    row: 'the DAY (5-hour) and WEEK (7-day) subscription limits (rate, details SESSION)',
    entries: [
      e('▁▂▃▄▅▆▇█', 'strip: how much you had used, one cell per hour (DAY) or day (WEEK), low to full; bright = this round, dim gray = the last round at a cell not reached yet', 'DAY ▁▂▃▄▅'),
      e('·', 'a cell without a sample, this round or the last (also separates parts inside a cell)', 'WEEK ▁▂▃▃···'),
      e('█', 'bar: what is USED of the window, filling from the left', '███░░░░░░$ 30%'),
      e('░', 'bar: what is left', '███░░░░░░$ 30%'),
      e('$', 'projected runout time at your current rate (cell 10 = no runout before the reset, or one in its last half cell); fill reaching it means running out', '████░░░$░░'),
      e('mode 🟢 G|🟡 A|🔴 R', 'throttling mode cell of the main row, the worse of DAY and WEEK: G no cap, A 1 job at a time, R no new jobs', '│ mode 🟡 A │'),
      e('↻', 'resets at', '↻22:59'),
      e('--', 'no reading of the window (it rolled over, or Claude did not report it): unknown, not 0%', 'DAY --'),
    ],
  },
  {
    name: 'CONTEXT',
    row: 'the room left in this conversation (ctx)',
    entries: [
      e('▓', 'context left', 'ctx 64% ▓▓▓▓▓▓░░░░'),
      e('░', 'context used', 'ctx 64% ▓▓▓▓▓▓░░░░'),
    ],
  },
  {
    name: 'CI AND NIGHTLY',
    row: 'the one configured CI workflow and the nightly build',
    entries: [
      e('✓', 'passing (drawn green, like every tick: success or done)', 'CI (Nightly) ✓ passing'),
      e('✗', 'failed (drawn red, like every cross; see FAILURE below)', 'CI (Nightly) ✗ failing 10-28'),
      e('◐', 'running', 'CI (Nightly) ◐ running'),
      e('?', 'unknown: cancelled or skipped', 'CI (Nightly) ? unknown'),
      e('+', 'nightly day: every run succeeded', 'nightly +-++.-+'),
      e('-', 'nightly day: at least one run failed or timed out', 'nightly +-++.-+'),
      e('.', 'nightly day: no finished run', 'nightly +-++.-+'),
      e('!', 'a KPI value that misses its target', 'TTFR 30h!'),
    ],
  },
  {
    name: 'FAILURE',
    row: 'how a failure looks (retro style, with and without NO_COLOR)',
    entries: [
      e('✗', 'the cell is bold and underlined; its text is amber, never red, and the cross alone is red; plain with NO_COLOR; never reverse video', 'CI (Nightly) ✗ failing 10-28'),
    ],
  },
  {
    name: 'REPO',
    row: 'the repo and branch you work in',
    entries: [
      e('↑', 'commits your branch is ahead of its remote', 'acme/proj @ main ↑2'),
      e('↓', 'commits your branch is behind its remote', 'acme/proj @ main ↓134'),
      e('*', 'tracked files changed in the working tree', 'acme/proj @ main*'),
      e('→', 'the repo changed a moment ago', '→ acme/proj @ main'),
      e('⇄', '/repo switch points at this clone', '⇄ acme/proj @ main'),
    ],
  },
  {
    name: 'LOCAL',
    row: 'read-only jobs on the local model and the Ollama server of this machine (band cell, details LOCAL row)',
    entries: [
      e('🦙', 'local model: with a number (green), local jobs running; alone and dim, a model sits in memory', '🦙 1'),
      e('!', 'after the llama: a local job failed in the last hour; in the details row: the machine is under memory pressure', '🦙!'),
      e('▶', 'details row: the first local job running now (+n = more)', '▶ r9 find handler 3m +1'),
      e('⏳', 'details row: local jobs waiting their turn, and the first of them', '⏳ 2 r10 read files'),
      e('%', "details row: the share of today's jobs done locally, by jobs not tokens (local jobs done, against those plus Claude jobs started; a failed local job and a queued Claude job do not count)", 'local 40%'),
      e('why', "details row: why today's Claude jobs went there, as jobs per cause of the fixed list (local-lane.md)", 'why class 3, lane-busy 1'),
      e('✓', 'details row: local jobs done today', '✓ 9'),
      e('✗', 'details row: local jobs failed today (only above 0)', '✗ 1'),
    ],
  },
  {
    name: 'LAYOUT AND TREND',
    row: 'separators and the weekly trend sparklines',
    entries: [
      e('│', 'separates cells in the band', 'CI ✓ passing │ ctx 64%'),
      e('|', 'separates groups in a details row', 'WORKING 🔨 3 | ✓ 23/24h'),
      e('…', 'text cut to fit the terminal width', 'acme/very-long-na…'),
      e('▇', 'trend: one block per week, the last 5 full weeks, then this week so far marked *', '📋44 🟢30 ▇▇▆▆▅▅* -9'),
      e('±', 'trend: no change since the end of last week', '📋44 ▇▇▆▆▅▅* ±0'),
    ],
  },
]

/** The legend as help text: a short intro, then each group with one line per glyph: the glyph, its meaning, an example. */
export function legendText(): string {
  const out: string[] = [
    'Every glyph the HUD draws, by row. Each line: glyph, meaning, an example of how it reads.',
    'Success or done is one tick, drawn green; failure one cross, drawn red. A failing cell is also bold and underlined: amber in colour, plain with NO_COLOR (see /hud help colors).',
  ]
  for (const g of LEGEND) {
    out.push('', `${g.name}: ${g.row}`)
    for (const x of g.entries) out.push(`  ${x.glyph}  ${x.meaning}, e.g. ${x.example}`)
  }
  return out.join('\n')
}
