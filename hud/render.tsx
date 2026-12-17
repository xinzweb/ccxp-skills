// ccxp-hud trees. The element constructors come from `$.ui.resolve(e)` and are
// passed in, so these stay free of `$` and the tests can drive them.

import type { HudConfig, Snapshot } from '../types'
import { USER_TEXT_COLOR, borderOf } from './config'
import { DETAIL_COLOR, type FillStyle, bandTextColor, canFill, fillRow, fitSegs, retroProps } from './fill'
import { type Seg, bandRows, detailBlocks } from './model'

/** True when NO_COLOR (https://no-color.org) is set and non-empty. */
export const noColorValue = (v: unknown): boolean => typeof v === 'string' && v !== ''

/** A RED CI row (every segment flagged `alert` by the model). */
export const isAlertRow = (row: Seg[]): boolean => row.length > 0 && row.some(s => s.alert)

/** A row where EVERY segment is `alert` (the band's CI row): the whole bar, padding included, is red. A details row that only holds a red CI cell next to a label and other cells marks just that cell. */
const isWholeAlertRow = (row: Seg[]): boolean => row.length > 0 && row.every(s => s.alert)

/**
 * The alert row's look in the fallbacks (colour off, or no retro look under 40 columns): bold, red text in reverse video, so the whole row is a red bar (the terminal's
 * own colours, so it reads on any theme). With colour off the reverse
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
 * to the compact band. With colour on and a known width of at least FILL_MIN_COLUMNS every row is drawn in the retro look
 * (T20261216-906176): no background, bold phosphor text. In `/hud details` the top and repo groups are amber and the session group
 * green (`DETAIL_COLOR`); in the one-row band the text is green and a warning or failing cell is amber. A failing cell is bold and
 * underlined (with its `✗`), never red and never reverse video, and the tones collapse into the colour, so meaning rests on the
 * marks. Otherwise (NO_COLOR, unknown or narrow width) the older look stays for now: with NO_COLOR and a `fill` style (the gray
 * fallback, `fillStyleFor`) every row is padded to `columns` on that background (or reverse video), a red alert row is a
 * reverse-video bar with the state word shouted, and the two dividers say where the details groups start; a narrow or
 * unknown width is the plain row with the dividers.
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
  // The retro look only where colour is on and the width is known and wide enough; otherwise the dividers and the older look.
  const retro = !noColor && canFill(columns)
  const detailAll = expanded ? detailBlocks(snap, cfg, columns, Date.now(), !retro) : []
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
  if (retro) {
    return (
      <Box flexDirection="column" paddingX={1}>
        {rows.map((row, i) => {
          const group = detail.length > 0 ? detail[i]?.group : undefined
          return (
            <Box flexDirection="row">
              {fitSegs(row, Math.floor(columns) - 2).map(seg => (
                <Text {...retroProps(seg, group ? DETAIL_COLOR[group] : bandTextColor(seg.color))}>{seg.text}</Text>
              ))}
            </Box>
          )
        })}
      </Box>
    )
  }
  const filled = fill ? rows.map(row => fillRow(row, columns)) : []
  if (fill && filled.every(r => r !== null)) {
    const style = fill.bg ? { backgroundColor: fill.bg } : { inverse: true }
    // Reverse video is a Text style; a Box has no such prop.
    const boxStyle = fill.bg ? style : {}
    return (
      <Box flexDirection="column" {...boxStyle}>
        {filled.map((row, i) =>
          alert[i] ? (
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
          ),
        )}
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
