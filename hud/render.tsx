// ccxp-hud trees. The element constructors come from `$.ui.resolve(e)` and are
// passed in, so these stay free of `$` and the tests can drive them.

import type { HudConfig, Snapshot } from '../types'
import { USER_TEXT_COLOR, borderOf } from './config'
import { DETAIL_COLOR, LAST_ROUND_GRAY, MARK_COLOR, RETRO, bandTextColor, fitSegs, retroProps } from './fill'
import { type Seg, bandRows, detailBlocks } from './model'

/** True when NO_COLOR (https://no-color.org) is set and non-empty. */
export const noColorValue = (v: unknown): boolean => typeof v === 'string' && v !== ''

/** The width the band is laid out for when the engine does not report one. */
const UNKNOWN_WIDTH = 80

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
 * (CI, SUPPORT, then the repo and session groups, one row each, wrapped rows included) instead of the compact band, capped at `maxRows` (a cut says so); with no detail data it falls back
 * to the compact band. Every row is drawn in the retro look (T20261216-906176): no background, bold phosphor text. In `/hud details`
 * the top and session groups are amber and the repo group green (`DETAIL_COLOR`); in the one-row band the text is green and a warning or
 * failing cell is amber. A failing cell is bold and underlined, never red text and never reverse video, and the tones
 * collapse into the colour, so meaning rests on the marks: the tick is drawn green and the cross red (`MARK_COLOR`). With `noColor` (NO_COLOR) it is the same rows and text without any colour
 * (bold and underline stay); a narrow terminal (under 40 columns) or an unknown width is the same look too, an unknown width is laid out as
 * 80 columns. There are no dividers and no other fallback.
 */
export function bandTree(
  ui: { Box: any; Text: any },
  snap: Snapshot,
  cfg: HudConfig,
  columns: number,
  expanded = false,
  maxRows = 8,
  noColor = false,
) {
  const { Box, Text } = ui
  // An unknown width (not a finite number) is drawn as 80 columns, so every cell still gets its usual forms.
  const known = typeof columns === 'number' && Number.isFinite(columns) && columns > 0
  const width = known ? Math.floor(columns) : UNKNOWN_WIDTH
  const detailAll = expanded ? detailBlocks(snap, cfg, width, Date.now()) : []
  const cap = Math.max(1, maxRows)
  // Rows past the engine's height cap are not dropped silently: the last visible row says how many are hidden.
  const kept = Math.max(0, cap - 1)
  const detail = detailAll.length <= cap ? detailAll : [...detailAll.slice(0, kept), { row: [{ text: `… ${detailAll.length - kept} more rows hidden (not enough height)`, dim: true }] as Seg[], group: detailAll[Math.max(0, kept - 1)]?.group ?? 'top' }]
  const rows = detail.length > 0 ? detail.map(b => b.row) : bandRows(snap, cfg, width)
  if (rows.length === 0) return null
  const room = width - 2
  return (
    <Box flexDirection="column" paddingX={1}>
      {rows.map((row, i) => {
        const group = detail.length > 0 ? detail[i]?.group : undefined
        return (
          <Box flexDirection="row">
            {fitSegs(row, room).map(seg => {
              // A failing cell (the model flags every segment of a failing CI row `alert`) is amber, bold and underlined.
              const color = noColor ? undefined : seg.mark ? MARK_COLOR[seg.mark] : seg.gray ? LAST_ROUND_GRAY : group ? DETAIL_COLOR[group] : seg.alert ? RETRO.amber : bandTextColor(seg.color)
              // Without colour a last-round strip cell keeps the terminal's dim attribute, so it still differs from this round.
              return <Text {...retroProps(seg.alert ? { ...seg, dim: false } : seg, color)} {...(noColor && seg.gray ? { dimColor: true } : {})}>{seg.text}</Text>
            })}
          </Box>
        )
      })}
    </Box>
  )
}
