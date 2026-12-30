---
status: Done
estimation: 1
type: feature
source: owner request, 2026-12-30
description: The HUD no longer prints "day|week reading unchanged since ..."; usage-mode.sh --explain keeps it
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-186838: HUD drops the "reading unchanged since" text

## TLDR

- **Type**: feature (a text removed at the owner's request)
- `/hud details` loses `day|week reading unchanged since HH:MM` and `, although requests were made`
- `usage-mode.sh --explain` and `--json` are unchanged: the dispatcher reads them
- No switch, no version bump, no tag, no release

## Problem

- The owner, 2026-12-30: 「hud 里面 "week reading unchanged since 07:20" 这个，我不需要。还占篇幅。可以去掉了。」 (he does not need it, and it takes room)
- *Verified*: `sinceSegs` (`hud/model.ts:877` at `d65fc85a`) added the text to every usage row of `/hud details` that had a `since`
- *Verified*: `hud/HELP.md:149` (shown by `/hud help`) described it

## Context

- The data comes from `usage-mode.sh --json` as `since` and `stuck`, added by T20261229-272826
- The band (`usageRow`, `hud/model.ts`), the VS Code line (`compactLine`) and the web view (`hud/web/server.py:69` passes neither field) never showed it

## Solution

- Delete `sinceSegs` and its call in `usageLines` (`hud/model.ts`)
- Drop `since` and `stuck` from the HUD's parser and `UsageModeWindow` (`types/index.d.ts`): no reader is left
- `hud/HELP.md` drops the sentence; `hud/README.md` says only `--explain` has it
- **Rejected**: a switch to turn the text back on (the owner asked for removal; one more thing to keep)
- **Rejected**: removing `since` and `stuck` from `usage-mode.sh` (its `--explain` line and the dispatcher need them)

## Test plan

- `claude plugin test .`: one new test renders the band, details and the VS Code line at four widths with `since` and `stuck` set
- `bats tests/hud_usage_drop.bats` unchanged: `--explain` still says it

## Done criteria

- [x] Nothing the HUD draws says it: test `neither the band nor details says since when a reading is unchanged` in `hud/pure.test.ts`
- [x] `/hud help` does not mention it: `hud/HELP.md:149`
- [x] `--explain` keeps its line: `tests/hud_usage_drop.bats`, `mode: --explain says since when the reading is unchanged`
- [x] No version bump, tag or release: `.claude-plugin/plugin.json` not in the diff

## Root cause

- Not a defect: T20261229-272826 added the text on purpose (introduced in `9ee8d223`); the owner does not want it on screen

## Repo file references

| File | Change |
|---|---|
| `hud/model.ts` | `sinceSegs`, its call and the two parsed fields removed |
| `types/index.d.ts` | `since`, `stuck` removed from `UsageModeWindow` |
| `hud/HELP.md`, `hud/README.md` | text updated |
| `hud/pure.test.ts` | one test replaced, one trimmed |

## Closed (2026-12-30)

- Shipped in PR #915 (rebase merge, `c4142e7c` and `a393ecdf` on `main`); all required checks passed, a fresh review found nothing
- `claude plugin test .`: 432 pass; the new test fails on the old `hud/model.ts`
- Not released: the version bump and the tag wait for the owner's word; until then an installed plugin still shows the text
- No follow-up task

## Skills invoked

- TDD (`ccxp-skills:tdd`): no - a removal with its test; the test was checked to fail on the old code
- Verification (`/check done`): no separate skill run - tests, bats and `claude plugin validate` above, then the merge gate
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no - the review of PR #915 had no findings
