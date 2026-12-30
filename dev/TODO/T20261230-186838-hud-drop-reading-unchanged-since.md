---
status: In Progress
estimation: 1
type: feature
source: owner request, 2026-12-30
description: The HUD no longer prints "day|week reading unchanged since ..."; usage-mode.sh --explain keeps it
claimed_by: cc1-9f320372:4727ef036faf96b9
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-186838: HUD drops the "reading unchanged since" text

## Problem

- **Type**: feature
- The owner, 2026-12-30: 「hud 里面 "week reading unchanged since 07:20" 这个，我不需要。还占篇幅。可以去掉了。」 (he does not need it, and it takes room)
- `/hud details` adds `day|week reading unchanged since HH:MM` (and `, although requests were made`) to each usage row: `sinceSegs` in `hud/model.ts`
- Done:
  - nothing the HUD shows contains the text, `/hud help` included
  - `usage-mode.sh --explain` keeps its line (the dispatcher reads it)
  - no switch, no version bump, no tag, no release
