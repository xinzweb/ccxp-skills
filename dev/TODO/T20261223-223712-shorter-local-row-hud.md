---
status: Open
estimation: 1
source: owner, 2026-12-23 ("ccxp hud for the LOCAL line, we can make it shorter right?")
description: Shorter LOCAL row in the HUD details
type: chore
related: T20261223-305198
---

# T20261223-223712: Shorter LOCAL row in the HUD details

## Problem

- **Type**: chore
- Now: `LOCAL  Ollama up │ qwen4:35b-a3b-nvfp4 24.0 GB in memory │ 1 running: r1539 <title> 1m │ today 9 done, 0 failed │ 520k tokens handled locally`
- Target: `LOCAL  qwen4 24G │ ▶ r1539 <title> 1m │ ✅ 9 │ 520k tok`
- "Ollama down" only when down; model name up to the first `:`; whole G; no model loaded = dim `idle`; failed only above 0 (red `✗ n`); queued `⏳ n` plus the first title; memory pressure stays red; the band cell stays. Glyphs must not clash with the legend.
