---
status: In Progress
estimation: 1
type: feature
source: owner conversation 2026-12-16 ("The HUD /bus stats is too long, anyway to reduce the length? give me some variations"; chose "L30, Band D, Details 2"; "L90 file it")
description: Shorten the HUD bus cell (Band D) and its details row (Details 2); update README, HELP and tests
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261216-423454: Shorten the HUD bus cell and details row (Band D + Details 2)

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- The owner said: "The HUD /bus stats is too long, anyway to reduce the length? give me some variations". Then chose "L30, Band D, Details 2".
- Today's band cell for a profile with 2 live sessions is `bus home/pointer · ↑9 ↓14 · 1 queued` (37 chars): `busVariants` in `hud/model.ts` (~line 1299) prints the address once several sessions are live, then the counts, then the queue.
- Today's details row is about 190 chars: `bus home/pointer (home) · a registered session is live (id differs) · sent 9 (0 delivered, 1 queued, 1 late) · received 14, last 14 days · 2 live sessions on this profile · others: work seen 3h ago`.
- Done looks like: the quiet-with-queue band cell is at most 15 chars and the details row for the same example is at most about 60 chars, with README, HELP and tests in step.

## Design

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

### Assumptions (the owner has not answered; recorded here)

- Keep the glyphs `⏳` and `✉` exactly as in the mock.
- If a terminal draws them double-width, an ASCII fallback (`q`, `!`) is a follow-up task, not part of this one.
- The session address stays in details only.

### Out of scope

- `tests/bus.bats` line 282 (`bus 2 · home`) is the output of `_bus/bus.sh status`, a different surface from the HUD cell; leave it unchanged.
- No release, tag or version bump.

## Test plan

- `hud/pure.test.ts`: rewrite the `busVariants` expectations for the new band forms (quiet, queued, late warning colour, unread, clash, `~` truncation, older helper), the new details rows, and the step-narrowing test (`bus never narrows to ...`); the band-row tests that look for `bus 2 · home`.
- Add a length assertion for the 2-session example: quiet-with-queue band cell at most 15 chars, details row at most 60 chars.
- Grep the bats tests (`tests/hud_*.bats`, `tests/hud_model_refs.bats`) for any string that pins the old cell; none is expected beyond `pure.test.ts`.
- Run the HUD tests (`claude plugin test .` or the repo's HUD test command, see `hud/README.md` "Notes") and `claude plugin validate .` (zero warnings); doc lint on the touched `.md` files.

## Done criteria

- Band cell for the 2-session example, quiet with a queue: `bus ↑9 ↓14 ⏳1`, at most 15 chars.
- Details row for the same example: at most about 60 chars, in the Details 2 form above.
- `hud/README.md` "Bus cell" and the SESSION row, `hud/HELP.md` bus topic, `hud/model.ts` doc comment, and `hud/pure.test.ts` all describe the new forms; no mention of the retired narrow forms remains.
- The HUD tests pass.
- Release notes line noted for the next release (say it in the PR body; do not release anything): "HUD: the bus cell is shorter (`bus ↑9 ↓14 ⏳1`, `bus ✉2 work ↑9 ↓14`) and the bus details row is one short line; `bus home` and `bus 2 · home` are gone."
