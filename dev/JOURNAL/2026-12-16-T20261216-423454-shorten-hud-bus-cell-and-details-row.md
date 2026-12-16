---
status: Done
estimation: 1
type: feature
source: owner conversation 2026-12-16 ("The HUD /bus stats is too long, anyway to reduce the length? give me some variations"; chose "L30, Band D, Details 2"; "L90 file it")
description: Shorten the HUD bus cell (Band D) and its details row (Details 2); update README, HELP and tests
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
related: T20261207-204874, T20261215-266416
---

# T20261216-423454: Shorten the HUD bus cell and details row (Band D + Details 2)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: the bus band cell (37 chars for 2 sessions) and its details row (about 190 chars) are too long.
- **Solution**: Band D (`bus ↑9 ↓14 ⏳1`, name dropped) and Details 2 (one short row); README, HELP and `hud/pure.test.ts` in step.
- Design approved in conversation 2026-12-16 (the owner chose "L30, Band D, Details 2" and said "L90 file it"), so no separate design PR; this section was completed on the implementation branch to clear the design-score gate.

## Problem

- **Type**: feature
- The owner said: "The HUD /bus stats is too long, anyway to reduce the length? give me some variations". Then chose "L30, Band D, Details 2".
- Today's band cell for a profile with 2 live sessions is `bus home/pointer · ↑9 ↓14 · 1 queued` (37 chars): `busVariants` in `hud/model.ts` (~line 1299) prints the address once several sessions are live, then the counts, then the queue.
- Today's details row is about 190 chars: `bus home/pointer (home) · a registered session is live (id differs) · sent 9 (0 delivered, 1 queued, 1 late) · received 14, last 14 days · 2 live sessions on this profile · others: work seen 3h ago`.
- Done looks like: the quiet-with-queue band cell is at most 15 chars and the details row for the same example is at most about 60 chars, with README, HELP and tests in step.

## Context

- The cell was built in `eacfe898` (T20261123-244661, unread only), widened by T20261207-204874 (name, counts, details row) and T20261215-266416 (`655cc8ff`, queued part).
- Each step added a part to the same line; nobody shortened the whole.
- Details is drawn once per refresh in the SESSION row (`hud/model.ts:1766`, the `one('bus', ...)` call), the band cell in `hud/model.ts:1156`.

## Solution

Source: `hud/model.ts` `busVariants` (band and details), `hud/README.md` "Bus cell" (and the SESSION row of the details table), `hud/HELP.md` `## bus | notes`, `hud/pure.test.ts` (the bus tests around lines 2507-2590 and the fixtures at 2218, 2260, 2282).

### Band D (chosen)

- Drop the name; put the counts and the queue in one group (the example is a profile `home` with 9 sent, 14 received, 1 queued, 1 late; session address `home/pointer`):

  | State | Cell | Colour |
  |---|---|---|
  | quiet | `bus ↑9 ↓14` | plain |
  | queued | `bus ↑9 ↓14 ⏳1` (14 chars) | the `⏳1` in the warning colour once a note is late (`queued_late`), else plain |
  | unread | `bus ✉2 work ↑9 ↓14` | warning; the `✉N from <agent>` form, agent name kept so it is clear who wrote |
  | name clash | `bus home ⚠ name shared` | warning; keeps the name, counts stay left out (they mix two profiles) |

- Narrow steps, in order: `bus ↑9 ↓14 ⏳1`, then `bus ⏳1` (or `bus ✉2` when unread), then hide the cell.
- The old narrow forms (`bus home`, `bus 2 · home`, `bus 2`) go away; update the `step:bus` handling and any step lists, comments and tests that name them.
- The `↑~9 ↓~14` (count may be low) marker keeps working inside the group.
- The older-helper form (no `name`: only `unread` and `from`) is not part of the owner's choice; keep it working, and fold it into the new `✉N from <agent>` wording only if that is a trivial change (record the choice in the PR).

### Details 2 (chosen)

- One short row (the example is about 53 chars):
  - healthy: `bus home/pointer · ↑9 ↓14 · work 3h`
  - queued: `bus home/pointer · ↑9 ↓14 · 1 queued (late) · work 3h`
  - unread: `bus home/pointer · ✉2 from work · ↑9 ↓14 · work 3h`
- Dropped from the row: the owner words (`live receiver`, `a registered session is live (id differs)`, `another profile holds this name`, `no live session`, `session id unknown`), the duplicate `2 live sessions on this profile` part, the `delivered` count when 0, and `last 14 days`.
- Keep a short way to see the dropped words: the `## bus | notes` HELP topic explains the arrows, the retention window (14 days by default) and the owner states; README "Bus cell" keeps the full description of the owner words and their meaning.
- The session address (`home/pointer`) stays in details, not in the band.
- The name-clash details row keeps its explicit sentence (`name "work" is also used by another profile: send --to work is ambiguous`) in its short form; the clash must stay obvious.

### Alternatives considered and rejected

- Keep the name in the band (`bus home ↑9 ↓14 ⏳1`): rejected by the owner's pick of Band D; the name is in details.
- Other band variants and other details variants the owner was shown (the "variations" asked for): rejected by the owner's choice.
- Keep the old narrow forms next to the new ones: rejected, they only exist to shrink a long cell and are not needed once it is short.

### Assumptions (the owner has not answered; recorded here)

- Keep the glyphs `⏳` and `✉` exactly as in the mock.
- If a terminal draws them double-width, an ASCII fallback (`q`, `!`) is a follow-up task, not part of this one.
- The session address stays in details only.

### Decisions taken while implementing

- Older helper (no `name`): folded into the new wording, `bus ✉2 home`, then `bus ✉2` (trivial, same code path); its details row is unchanged.
- Name clash with unread notes: the cell adds `✉2` after `name shared`, so an unread note is never hidden by the clash form.
- Details row: the `(label)` after the address is shown only when the label differs from both the address and the profile name (the example row has none).
- Details row: the delivered count is dropped altogether (the queue part says what is waiting; `/bus read` shows each note's state), and so are `(may be low)` and the session count.
- Queued part in details: `(late)` when every queued note is late, `(N late)` when some are.
- Quiet cell (no queue, nothing unread) has no narrow form: one `step:bus` does nothing, then `drop:bus` removes it.

### Out of scope

- `tests/bus.bats` line 282 (`bus 2 · home`) is the output of `_bus/bus.sh status`, a different surface from the HUD cell; leave it unchanged.
- No release, tag or version bump.

## Root cause

- `busVariants` (`hud/model.ts:1299`) builds the cell as `name · counts · queue`, and the details row as eight dot-joined parts (`hud/model.ts:1314-1323`).
- Introduced in steps: `eacfe898` (unread cell), the set-up cell and details row of T20261207-204874, and `655cc8ff` (queued part, delivered split).
- Each was deliberate and fit on its own; the sum grew past what a band row can carry (oversight of the total, not of any one part).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/model.ts` | `1290-1337` | `busVariants` band and details forms, doc comment |
| `hud/model.ts` | `1382-1383` | `step:bus` / `drop:bus` narrowing lists (unchanged: one step, then drop) |
| `hud/pure.test.ts` | `2506-2600` | bus cell tests, rewritten; `2218`, `2260`, `2282` fixtures |
| `hud/README.md` | `250`, `394` | "Bus cell" and the SESSION row |
| `hud/HELP.md` | `107` | `## bus | notes` topic |

## Test plan

- [x] `hud/pure.test.ts`: rewrite the `busVariants` expectations for the new band forms (quiet, queued, late warning colour, unread, clash, `~` truncation, older helper), the new details rows, and the step-narrowing test (`bus never narrows to ...`); the band-row tests that look for `bus 2 · home`.
- [x] Add a length assertion for the 2-session example: quiet-with-queue band cell at most 15 chars, details row at most 60 chars.
- [x] Grep the bats tests (`tests/hud_*.bats`, `tests/hud_model_refs.bats`) for any string that pins the old cell; none is expected beyond `pure.test.ts`.
- [x] Run the HUD tests (`claude plugin test .` or the repo's HUD test command, see `hud/README.md` "Notes") and `claude plugin validate .` (zero warnings); doc lint on the touched `.md` files.

## Done criteria

- [x] Band cell for the 2-session example, quiet with a queue: `bus ↑9 ↓14 ⏳1`, at most 15 chars. Pinned by `hud/pure.test.ts` (test 'bus cell: the 2-session example is short').
- [x] Details row for the same example: at most about 60 chars, in the Details 2 form above. Pinned by the same test in `hud/pure.test.ts`.
- [x] `hud/README.md` "Bus cell" and the SESSION row, `hud/HELP.md` bus topic, `hud/model.ts` doc comment, and `hud/pure.test.ts` all describe the new forms; no mention of the retired narrow forms remains. Checked by `tests/hud_help.bats` and a grep for the retired forms.
- [x] The HUD tests pass (`claude plugin test .`, 343 tests in `hud/pure.test.ts` and the other `hud/*.test.ts` files).
- [x] Release notes line noted for the next release (say it in the PR body; do not release anything): "HUD: the bus cell is shorter (`bus ↑9 ↓14 ⏳1`, `bus ✉2 work ↑9 ↓14`) and the bus details row is one short line; `bus home` and `bus 2 · home` are gone." Said in the PR body.

## Closed (2026-12-16)

- Shipped in **PR #584** (design completed there too; the claim landed in PR #583). Rebase-merged as `4d321181`, `4d7c1050`, `08d3b920`.
- Met:
  - Band cell for the 2-session example, quiet with a queue: `bus ↑9 ↓14 ⏳1`, 13 characters (limit 15); pinned by `hud/pure.test.ts` 'bus cell: the 2-session example is short'.
  - Details row for the same example: `bus home/pointer · ↑9 ↓14 · 1 queued (late) · work 3h`, 53 characters (limit about 60).
  - README "Bus cell" and SESSION row, HELP bus topic, `busVariants` doc comment and tests describe the new forms; `claude plugin test .` 343 pass, CI green (hud-ts, bats x4, lint).
- Decisions recorded in "Decisions taken while implementing" (older helper folded into the new wording, clash keeps `✉N`, delivered count dropped from details).
- Review: two independent reviews; the first found three issues (clash band named the session address, stale spec line, HELP clash form), fixed in `08d3b920`; the second was a clean bill.
- External or unverified: `⏳` and `✉` may draw double-width in some terminals (assumption recorded in the task); an ASCII fallback is a follow-up only if the owner sees it. No follow-up task filed.
- Quality probe: shellcheck clean, other scanners not installed (recorded in `dev/quality/metrics.jsonl`); no regression.
- Release notes line for the next release (nothing released): "HUD: the bus cell is shorter (`bus ↑9 ↓14 ⏳1`, `bus ✉2 work ↑9 ↓14`) and the bus details row is one short line; `bus home` and `bus 2 · home` are gone."

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests were rewritten together with the cell code and run before the PR (docs/format-style change to one pure function, 343 HUD tests green)
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 and 7.0 and /address-pr gates x2
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, /address-pr step d, 3 findings fixed, 0 pushbacks
