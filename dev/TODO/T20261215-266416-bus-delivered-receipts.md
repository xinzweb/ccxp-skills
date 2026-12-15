---
status: Design
estimation: 1
source: Owner decision made in the work profile (session synxdb-team, decision d250), relayed by bus note, 2026-12-15
related: T20261215-410663
type: feature
description: Bus delivered-receipts - a mechanical receipt written back to the sender's sent log when a note is handed to the receiving session
claimed_by: cc1-9f320372:0b868f24b4575cad
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261215-266416: Bus delivered-receipts

## TLDR

- **Type**: feature
- **Problem**: a sender cannot tell a note still queued from one the receiving session has seen (owner decision d250: add receipts, no probe).
- **Solution**: `deliver` and `watch` append a mechanical receipt to a separate daily stream `<bus>/receipts/receipts-YYYYMMDD.jsonl` after the note is printed; `bus read`, `bus info` and the HUD cell read it and show `queued` or `delivered HH:MM`.
- **Scope**: `_bus/bus.sh`, `hud/scripts/hud-bus.sh`, `hud/model.ts`, docs, bats and HUD tests. No change to the inbox format, no wake-up, no reply.

## Problem

- **Type**: feature
- Relayed through the work session (owner's decision in the work profile, d250, decided). Owner, verbatim: "sure add a \"deliverd-receipts\" would work, in that case, we know the other end received it (or at least the hook picked up the new message)".
- Today a sender cannot tell a note still queued from one the receiving session has seen; the work session asked whether a probe or ping was needed. The owner's answer is receipts, so no probe is needed.
- Shape:
  - When `deliver` hands a note to the receiving session, the bus writes a mechanical receipt (note id, `delivered_at`, receiver session) back to the sender's sent log.
  - A receipt is metadata, not a note: it never wakes a session, is never wrapped in `<ccxp-notes>`, and never invites a reply.
  - The sender sees `queued` then `delivered HH:MM` in `bus read`, in `info` and in the HUD bus cell.
  - Optional: warn when a note stays queued longer than N hours.
- Done looks like: after `deliver`, the sender's `bus read` shows the note as delivered with the time, no new note or wake-up reaches either session, and a note never delivered shows `queued` (and the optional warning past N hours).
- Needs: bats tests in `tests/` (receipt written once, never a note, never wrapped, not duplicated on redelivery) and docs in `bus/SKILL.md`.
- Related design task: `T20261215-410663` (request lifecycle) depends on this one.

## Context

- **Where the bus stands today** (verified, `_bus/bus.sh` at `ae00e682`):
  - There is no per-sender "sent log": a note is one line in the recipient's `inbox/<key>.jsonl` (`bus_cmd_send`, `bus.sh:790-811`); `sent` in `info` is counted by scanning every inbox and archive for `from == me` (`bus.sh:1100-1104`).
  - A delivery is `bus_take_prepare` (cursor gets the new ids first) then the hook JSON is printed then `bus_take_commit` (`bus_cmd_deliver`, `bus.sh:958-988`); `watch` takes the same way and prints on stderr (`bus.sh:1013-1017`).
  - The take result lists no per-note data, only the cumulative recent ids (`bus_take_json`, `bus.sh:484`): it needs a new `got` field.
  - `watch` and the wake-up look at `inbox/` only (`bus.sh:1007-1026`), so a file in another folder never wakes a session.
  - `bus_prune_files` already prunes dated `*-YYYYMMDD.jsonl` files by name (`bus.sh:1288-1298`).
- **HUD cell**: `hud-bus.sh` whitelists every field of `info --json`; `model.ts:327-364` parses it and `busVariants` (`model.ts:1293`) draws `bus work · ↑3 ↓5`.
- **Owner words** (task Problem section): receipts, not a probe; "we know the other end received it (or at least the hook picked up the new message)".

## Solution

- **Storage**: an append-only stream, one file per day, `<bus root>/receipts/receipts-YYYYMMDD.jsonl` (dir `0700`, files `0600`, made lazily by the writer so existing bus trees need no migration). One line per delivered note: `{"v":1,"kind":"receipt","note":"<note id>","delivered_at":"<ISO UTC>","by":"<profile>/<session>"}`.
  - Not an inbox line: it has no `text` or `from`, so `isnote` is false everywhere, it is never wrapped in `<ccxp-notes>`, never counts as unread, never wakes `watch`, and nothing invites a reply.
  - Not per sender: one stream means one append and no lock. A note has exactly one receiver and a mailbox is read under its own lock, so two writers never hold the same note id; one `printf >>` of the whole delivery's receipts (one write, `O_APPEND`, a few hundred bytes) is atomic on a local filesystem; `bus_save_bad` (`bus.sh:517-522`) appends lock-free the same way.
- **Write point** (`bus_receipts_write <root> <take-json>...`, one or more take results):
  - Called by `bus_cmd_deliver` right after the hook JSON is printed and by `bus_cmd_watch` right after the context is printed, before the cursor commit. A receipt is never written for a note that was not printed. A crash between the cursor save and the print, or between the print and the receipt, leaves the note shown as `queued` for good (its id is already in `recent_ids`, so a re-take is a `dup`): the safe direction, accepted and documented.
  - A delivery can hold several mailboxes (the session's own plus the profile one, `jsons[]` in `bus_cmd_deliver`): the function takes every take result, merges their `got` lists and appends all lines with one `printf`, so one delivery is one write (at most 10 notes per mailbox, about 170 bytes a line, under 4 KB).
  - Input is a new `got: [{id}]` field of `bus_take_json` (the notes taken in this delivery, not the cumulative recent ids).
  - Once only: skip an id that already has a receipt (`grep -F` over `receipts/*.jsonl`), so a redelivery after cursor loss adds nothing. Best-effort: any failure is silent and never changes the delivery.
- **Sender view**, all read-only and lock-free, a receipt counts only for a note the reader sent (`from == me`) and only when `note` matches `okid`, `delivered_at` is a strict ISO time and `by` an address; the earliest receipt per note wins:
  - `bus read`: each note from this profile, sent inside the retention window and not older than `receipts/.since`, gets a `status="queued"` or `status="delivered 14:05"` attribute (local time via `strflocaltime`; `MM-DD HH:MM` when not today) on its `<ccxp-note>` line. A queued note older than `BUS_QUEUED_WARN_HOURS` (default 4) says `status="queued 6h, not picked up"`. Older notes (still in an unrotated inbox after their receipt was pruned) and notes the reader received get no attribute, so a delivered old note is never shown as queued. `read` merges `receipts/*.jsonl` into its one `cat` stream and splits on `kind == "receipt"` before the `isnote` filter; the status is added outside the shared `note` def, so `deliver` output stays byte-identical.
  - `bus info --json`: new counts `delivered`, `queued`, `queued_late` over the same retention window as `sent`.
  - HUD: `hud-bus.sh` passes the three counts (whole numbers, capped); the `Bus` type and the whitelist gain the three fields; `busVariants` appends a `2 queued` part after `↑3 ↓5` in the plain and the unread variants when `queued > 0` (warning colour when `queued_late > 0`), not in the clash variants (their counts are left out) nor in the narrow fallbacks (`bus work`, `bus 2`); the details row says `sent 3 (1 delivered, 2 queued)`.
- **Old notes**: `send` stamps `receipts/.since` once, with the ISO time of the note it is about to append (the `t` taken before the lock wait, so the first note is never older than its own stamp) and `noclobber` so two first sends cannot race. Notes older than the stamp, and every note while `.since` does not exist yet (no new-plugin send so far), get no status and no count, so notes delivered before the update never show as `queued`. A receiver running an older plugin copy writes no receipts, and a note the receiver never prints (dropped by its `allow_from` list) gets none either: such notes stay `queued` and can trigger the late warning (documented in `bus/SKILL.md`).
- **Retention**: `bus_prune_files` also globs `receipts/*.jsonl` (the date is in the name); the stamp file stays.
- **Docs**: `bus/SKILL.md` (sender section and `read`), `_bus/README.md` (command table, layout, tests), `hud/HELP.md` (bus cell), `dev/docs/cross-account-bus-spec.md` (new section).
- **Alternatives rejected**:
  - A receipt as a note in the sender's inbox: it would wake the sender, be wrapped as another agent's text and invite a reply, which the owner ruled out.
  - Rewriting the sent line in the recipient inbox: the inbox is append-only and read by cursor offset; an in-place edit breaks offsets and needs the recipient's lock from another profile.
  - A receipts file per sender (`receipts/<key>.jsonl`): needs a lock to prune and a name-parsing rule for `home` versus `home.session`; the single daily stream filtered by note id at read time is simpler.
  - A probe or ping: rejected by the owner (d250).

## Test plan

- [ ] Unit (`tests/bus.bats`): after `deliver`, the sender's `read` shows `delivered` with the time; before it, `queued`; a second `deliver` and a replayed inbox add no second receipt (line count stays 1).
- [ ] Unit (`tests/bus.bats`): the receipt is not a note: the sender's `status` stays empty, `deliver` for the sender prints nothing, the receipt line is absent from every inbox and from `<ccxp-notes>` output, and `watch` does not wake on it.
- [ ] Unit (`tests/bus.bats`): `BUS_TEST_CRASH=deliver-after-inject` (existing hook, `bus.bats:356`) leaves the note `queued` and a re-take adds no receipt; a delivery from two mailboxes (own plus profile) writes one receipt per note.
- [ ] Unit (`tests/bus.bats`): `watch` delivery writes the receipt; a forged receipt (bad id, bad time, note not sent by the reader) is ignored; `queued_late` flips past `BUS_QUEUED_WARN_HOURS` with `NOW` pinned; notes older than `.since`, or any note while `.since` is missing, get no status; `prune` drops old receipt files.
- [ ] Unit (`tests/bus.bats`): the existing mode check (files `0600`, dirs `0700`, `bus.bats:446`) holds with `receipts/` and `.since`; `read`, `info` and `status` never create `receipts/` (`bus.bats:573`, `hud_bus.bats:78`); a delivered note older than the window shows no status; tests pin `TZ` as well as `NOW`.
- [ ] Unit (`tests/bus.bats`): `info --json` carries `delivered`, `queued`, `queued_late`.
- [ ] Unit (`tests/hud_bus.bats`, `hud/pure.test.ts`): the cell passes the counts through and clamps hostile values; `busVariants` draws the `2 queued` part and the warning colour.
- [ ] Local: `bats` for `bus*.bats` and `hud_bus.bats`, one suite at a time; the HUD vitest file if the toolchain exists here, else CI.
- [ ] Docs: `_docs/doc-impact.sh` clean, markdown lint passes in CI.

## Done criteria

- [ ] After `deliver` the sender's `bus read` shows the note delivered with the time; a note never delivered shows `queued` (`tests/bus.bats`, receipts group).
- [ ] No new note, wrapper or wake-up reaches either session: no receipt line in any inbox, `status` unchanged, `watch` unmoved (`tests/bus.bats`, receipts group).
- [ ] Receipt written once and not duplicated on redelivery (`tests/bus.bats`, receipts group).
- [ ] The optional warning for a note queued past N hours (`tests/bus.bats`, `queued_late`).
- [ ] `info` and the HUD cell show delivered and queued (`tests/bus.bats`, `tests/hud_bus.bats`, `hud/pure.test.ts`).
- [ ] `bus/SKILL.md`, `_bus/README.md`, `hud/HELP.md` and the spec describe receipts (`_docs/doc-impact.sh`, review).

## Root cause

- Not a bug: the bus was built as at-least-once, one-way notes (`dev/docs/cross-account-bus-spec.md`, Delivery section) and never wrote anything back to the sender.
- `send` prints `queued <id>; <agent> last seen ...` (`_bus/bus.sh:813`), the last thing the sender learns; the work session therefore asked whether a probe was needed (d250).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_bus/bus.sh` | `462-489`, `958-1029`, `1068-1141`, `1194-1210`, `1288-1298` | take result, deliver/watch write point, info counts, read status, prune |
| `hud/scripts/hud-bus.sh` | `34-66` | whitelist of `info --json` fields |
| `hud/model.ts` | `327-364`, `1293-1328` | parse and draw the bus cell |
| `tests/bus.bats`, `tests/hud_bus.bats`, `hud/pure.test.ts` | n/a | new receipts tests |
| `bus/SKILL.md`, `_bus/README.md`, `hud/HELP.md`, `dev/docs/cross-account-bus-spec.md` | n/a | docs |

## Skills invoked

- Design: written by `/drive` Phase 2 from `repo-conventions/templates/design-doc.md`.
