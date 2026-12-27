// ccxp-hud fill: display-width helpers, row fitting and the retro look's colours. Pure (no `$`).

import type { DetailGroup } from '../types'
import type { Seg } from './model'

const ANSI_RE = /\u001b\[[0-9;:?]*[ -/]*[@-~]|\u001b\][^\u0007\u001b]*(?:\u0007|\u001b\\)/g

export function stripAnsi(text: string): string {
  return text.replace(ANSI_RE, '')
}

const inRanges = (cp: number, ranges: ReadonlyArray<readonly [number, number]>) => ranges.some(([a, b]) => cp >= a && cp <= b)

const ZERO: ReadonlyArray<readonly [number, number]> = [
  [0x0300, 0x036f], [0x0483, 0x0489], [0x0591, 0x05bd], [0x0610, 0x061a], [0x064b, 0x065f],
  [0x200b, 0x200f], [0x202a, 0x202e], [0x2060, 0x2064], [0x20d0, 0x20ff],
  [0xfe00, 0xfe0f], [0xfe20, 0xfe2f], [0xe0100, 0xe01ef], [0x1f3fb, 0x1f3ff], [0xe0020, 0xe007f],
]
const WIDE: ReadonlyArray<readonly [number, number]> = [
  [0x1100, 0x115f], [0x2e80, 0x303e], [0x3041, 0x33ff], [0x3400, 0x4dbf], [0x4e00, 0x9fff],
  [0xa000, 0xa4cf], [0xac00, 0xd7a3], [0xf900, 0xfaff], [0xfe30, 0xfe6f], [0xff00, 0xff60],
  [0xffe0, 0xffe6], [0x231a, 0x231b], [0x23e9, 0x23ec], [0x23f0, 0x23f0], [0x23f3, 0x23f3],
  [0x25fd, 0x25fe], [0x2614, 0x2615], [0x2648, 0x2653], [0x267f, 0x267f], [0x2693, 0x2693],
  [0x26a1, 0x26a1], [0x26aa, 0x26ab], [0x26bd, 0x26be], [0x26c4, 0x26c5], [0x26ce, 0x26ce],
  [0x26d4, 0x26d4], [0x26ea, 0x26ea], [0x26f2, 0x26f3], [0x26f5, 0x26f5], [0x26fa, 0x26fa],
  [0x26fd, 0x26fd], [0x2705, 0x2705], [0x270a, 0x270b], [0x2728, 0x2728], [0x274c, 0x274c],
  [0x274e, 0x274e], [0x2753, 0x2755], [0x2757, 0x2757], [0x2795, 0x2797], [0x27b0, 0x27b0],
  [0x27bf, 0x27bf], [0x2b1b, 0x2b1c], [0x2b50, 0x2b50], [0x2b55, 0x2b55],
  [0x1f300, 0x1f64f], [0x1f680, 0x1f6ff], [0x1f7e0, 0x1f7eb], [0x1f900, 0x1f9ff], [0x1fa70, 0x1faff], [0x20000, 0x3fffd],
]

/** Terminal columns one code point takes: 0 (combining, joiner, selector), 2 (CJK, emoji, fullwidth) or 1. */
export function charWidth(cp: number): number {
  if (cp >= 0x20 && cp < 0x7f) return 1 // printable ASCII: the hot path
  let w = CHAR_WIDTHS.get(cp) // the range tables are walked once per code point, not once per call
  if (w === undefined) {
    w = cp === 0 || cp < 0x20 || (cp >= 0x7f && cp < 0xa0) || inRanges(cp, ZERO) ? 0 : inRanges(cp, WIDE) ? 2 : 1
    CHAR_WIDTHS.set(cp, w)
  }
  return w
}
const CHAR_WIDTHS = new Map<number, number>()

/** [char, columns] pairs of the text with ANSI stripped; a narrow symbol's emoji selector (U+FE0F) adds the second column. */
export function cells(text: string): Array<[string, number]> {
  const out: Array<[string, number]> = []
  let prevNarrow = false
  for (const ch of stripAnsi(text)) {
    const cp = ch.codePointAt(0)!
    const w = cp === 0xfe0f && prevNarrow ? 1 : charWidth(cp)
    out.push([ch, w])
    prevNarrow = charWidth(cp) === 1
  }
  return out
}

/** Display width of text in columns; ANSI escapes cost nothing. */
export function displayWidth(text: string): number {
  return cells(text).reduce((n, [, w]) => n + w, 0)
}

/** Cuts text to at most `max` columns, ending in "…" when it was cut; never splits a wide character. */
export function truncateDisplay(text: string, max: number): string {
  if (max <= 0) return ''
  if (displayWidth(text) <= max) return text
  return takeColumns(text, max - 1) + '…'
}

/** The longest prefix of text that fits `max` columns (no ellipsis). */
function takeColumns(text: string, max: number): string {
  let out = ''
  let used = 0
  for (const [ch, w] of cells(text)) {
    if (used + w > max) break
    out += ch
    used += w
  }
  return out
}

/** Cuts a row of segments to `max` columns (the last kept segment takes the ellipsis); same row when it fits. */
export function fitSegs(segs: Seg[], max: number): Seg[] {
  if (segs.reduce((n, s) => n + displayWidth(s.text), 0) <= max) return segs
  const out: Seg[] = []
  let left = Math.max(0, max - 1) // one column kept for the ellipsis
  for (const s of segs) {
    const w = displayWidth(s.text)
    if (w <= left) {
      out.push(s)
      left -= w
      continue
    }
    const cut = takeColumns(s.text, left)
    if (cut) out.push({ ...s, text: cut })
    break
  }
  const last = out[out.length - 1]
  if (last && !last.mark) out[out.length - 1] = { ...last, text: last.text + '…' }
  else out.push({ text: '…' })
  return out
}

/**
 * The retro look (owner's pick, T20261216-906176): no background, phosphor text. Amber (brown) for the top and lower (session) groups of
 * `/hud details`, green for the middle (repo) group; in the one-row band green, with warning and failure cells in amber. The terminal's
 * own background shows through. NO_COLOR, a narrow terminal and an unknown width draw the same look (NO_COLOR without the colours). The tones are not colours any more: meaning rests on the marks (✓ ✗ ▲ ▼) and on the underline.
 */
export const RETRO = { amber: '#c08030', green: '#33ff33' } as const

/** The two marks (`OK_MARK`, `FAIL_MARK`): green and red, in every group. No red is about text; a mark is not text. */
export const MARK_COLOR = { ok: RETRO.green, fail: '#ff4444' } as const

/** The dim gray of a usage strip's last-round cells (T20261217-360919), the same in the band and in `/hud details`. */
export const LAST_ROUND_GRAY = '#767676'

/** The phosphor colour of each details group. */
export const DETAIL_COLOR: Readonly<Record<DetailGroup, string>> = { top: RETRO.amber, repo: RETRO.green, session: RETRO.amber }

/** The band's text colour for a segment's colour token: amber for a warning or a failure, green for everything else. */
export function bandTextColor(color: string | undefined): string {
  return color === 'warning' || color === 'error' ? RETRO.amber : RETRO.green
}

/**
 * Text props of a segment in the retro look: bold (the glow) unless dim, underlined when it is an alert (a failing cell), in `color`.
 * Without a `color` (NO_COLOR) the same look minus the colour: the bold and the underline stay.
 */
export function retroProps(seg: Seg, color?: string): { color?: string; bold: boolean; underline?: true } {
  return { ...(color ? { color } : {}), bold: !seg.dim, ...(seg.alert ? { underline: true as const } : {}) }
}
