// ccxp-hud trees. The element constructors come from `$.ui.resolve(e)` and are
// passed in, so these stay free of `$` and the tests can drive them.

import type { HudConfig, Snapshot } from '../types'
import { USER_TEXT_COLOR, borderOf } from './config'
import { DETAIL_LOOK, type FillStyle, canFill, fillRow, groupTextColor } from './fill'
import { type Seg, bandRows, detailBlocks } from './model'

/** True when NO_COLOR (https://no-color.org) is set and non-empty. */
export const noColorValue = (v: unknown): boolean => typeof v === 'string' && v !== ''

/** A RED CI row (every segment flagged `alert` by the model). */
export const isAlertRow = (row: Seg[]): boolean => row.length > 0 && row.some(s => s.alert)

/** A row where EVERY segment is `alert` (the band's CI row): the whole bar, padding included, is red. A details row that only holds a red CI cell next to a label and other cells marks just that cell. */
const isWholeAlertRow = (row: Seg[]): boolean => row.length > 0 && row.every(s => s.alert)

/**
 * The red row's look in the one-row band and in the fallbacks (colour off, no fill bar): bold, red text in reverse video, so the whole row is a red bar (the terminal's
 * own colours, so it reads on any theme and ignores the fill colour). With colour off the reverse
 * video stays (it is not a colour) and the state word is shouted: `✗ FAILING`.
 */
export function alertSegs(row: Seg[], noColor: boolean): Seg[] {
  const whole = isWholeAlertRow(row)
  return row.map(s => (whole || s.alert ? { ...s, bold: true, dim: false, color: noColor ? undefined : 'error', text: noColor && s.marker ? s.text.toUpperCase() : s.text } : s))
}

/** With colour off (`NO_COLOR`) a segment that carries a `plain` text (the usage bar's fill) draws that instead, so the zone still reads without colour. */
export function plainSegs(row: Seg[], noColor: boolean): Seg[] {
  return row.map(({ plain, ...s }) => (noColor && plain !== undefined ? { ...s, text: plain } : s))
}

/** The prompt row wrapped in the configured frame; `inner` is the engine's own drawing. */
export function userMessageTree(
  ui: { Box: any; Text: any },
  cfg: HudConfig,
  inner: unknown,
) {
  const { Box, Text } = ui
  const border = borderOf(cfg)
  return (
    <Box borderStyle={border} borderColor={cfg.userColor} paddingX={border ? 1 : 0}>
      <Text color={USER_TEXT_COLOR}>{inner}</Text>
    </Box>
  )
}

/**
 * The status band, or null when there is nothing to draw. `expanded` (`/hud details`) draws the labeled sections
 * (CI, SUPPORT, then the session and repo groups, one row each, wrapped rows included) instead of the compact band, capped at `maxRows` (a cut says so); with no detail data it falls back
 * to the compact band. With a `fill` style (always passed by the register; null only in tests) and a known width of at least FILL_MIN_COLUMNS) every row is padded
 * to `columns` and drawn on a background (or reverse video); otherwise the plain row. The rows of `/hud details` are drawn on a
 * fixed black and white look per group (`DETAIL_LOOK`: top and repo black on white, session white on black, status colours kept
 * as text colours; a red cell is bold red text, never reverse video) when colour is on and the fill bar is drawn (width known
 * and at least FILL_MIN_COLUMNS). Otherwise the two dividers say where the groups start: with NO_COLOR on the one fill (a red
 * alert keeps its reverse-video look there), with an unknown or narrow width on the plain unfilled rows.
 */
export function bandTree(
  ui: { Box: any; Text: any },
  snap: Snapshot,
  cfg: HudConfig,
  columns: number,
  expanded = false,
  maxRows = 8,
  fill: FillStyle | null = null,
  noColor = false,
) {
  const { Box, Text } = ui
  // The group look only where the fill bar is drawn and colour is on; otherwise one fill and the dividers.
  const grouped = expanded && !!fill && !noColor && canFill(columns)
  const detailAll = expanded ? detailBlocks(snap, cfg, columns, Date.now(), !grouped) : []
  const cap = Math.max(1, maxRows)
  // Rows past the engine's height cap are not dropped silently: the last visible row says how many are hidden.
  const kept = Math.max(0, cap - 1)
  const detail = detailAll.length <= cap ? detailAll : [...detailAll.slice(0, kept), { row: [{ text: `… ${detailAll.length - kept} more rows hidden (not enough height)`, dim: true }] as Seg[], group: detailAll[Math.max(0, kept - 1)]?.group }]
  const rawRows = (detail.length > 0 ? detail.map(b => b.row) : bandRows(snap, cfg, columns)).map(row => plainSegs(row, noColor))
  if (rawRows.length === 0) return null
  const whole = rawRows.map(isWholeAlertRow)
  const mixed = rawRows.map((row, i) => isAlertRow(row) && !whole[i])
  const rows = rawRows.map((row, i) => (whole[i] || mixed[i] ? alertSegs(row, noColor) : row))
  const alert = whole
  const filled = fill ? rows.map(row => fillRow(row, columns)) : []
  if (fill && filled.every(r => r !== null)) {
    const style = fill.bg ? { backgroundColor: fill.bg } : { inverse: true }
    // Reverse video is a Text style; a Box has no such prop.
    const boxStyle = fill.bg ? style : {}
    return (
      <Box flexDirection="column" {...boxStyle}>
        {filled.map((row, i) => {
          const look = grouped && detail[i]?.group ? DETAIL_LOOK[detail[i]!.group!] : null
          if (look)
            // A details row: its group's black or white background across the whole row; status colours stay text colours, a red cell is bold red text.
            return (
              <Box flexDirection="row" backgroundColor={look.bg}>
                {row!.map(seg => (
                  <Text color={groupTextColor(look, seg.color)} backgroundColor={look.bg} dimColor={seg.dim} bold={seg.bold}>
                    {seg.text}
                  </Text>
                ))}
              </Box>
            )
          return alert[i] ? (
            // The red row: reverse video over the whole bar (padding included), whatever the fill colour.
            <Box flexDirection="row">
              {row!.map(seg => (
                <Text color={seg.color} bold inverse>
                  {seg.text}
                </Text>
              ))}
            </Box>
          ) : (
            <Box flexDirection="row" {...boxStyle}>
              {row!.map(seg => (
                <Text color={seg.color} dimColor={seg.dim} bold={seg.bold} {...(seg.alert ? { inverse: true } : style)}>
                  {seg.text}
                </Text>
              ))}
            </Box>
          )
        })}
      </Box>
    )
  }
  return (
    <Box flexDirection="column" paddingX={1}>
      {rows.map((row, i) => (
        <Box flexDirection="row">
          {row.map(seg => (
            <Text color={seg.color} dimColor={seg.dim} bold={seg.bold} inverse={alert[i] || seg.alert || undefined}>
              {seg.text}
            </Text>
          ))}
        </Box>
      ))}
    </Box>
  )
}
