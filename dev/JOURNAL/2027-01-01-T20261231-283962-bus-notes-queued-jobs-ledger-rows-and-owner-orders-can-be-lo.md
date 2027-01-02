---
status: Done
estimation: 1
source: self-check 2026-12-31
type: bug
description: "Bus notes, queued jobs, ledger rows and owner orders can be lost"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261231-283962: Bus notes, queued jobs, ledger rows and owner orders can be lost

## Problem

- A record is marked done, rewritten or left behind before its content has been delivered or carried over.
- `_bus/bus.sh:1123` (medium; still open since 2026-12-30, line as of f95e4da8): A bus note can be lost for good. bus_take_prepare saves the note id in the cursor's recent_ids (old offset) before the note is printed. If the watcher gets a signal while preparing (the branch that says it leaves the note unread), or a delivery hook is killed before printing, the next delivery reads the note again, takes it for a duplicate and skips it silently. The window is narrow (the time of a few jq calls).
  - Checked: called bus_take_prepare twice on a scratch mailbox with no print between: first count 1, second count 0 dup 1, and the commit then moved past the note; prepare code is unchanged
- `_session/merge-slot.sh:68` (medium; new): Merging session slots silently leaves behind jobs that wait in the ledger queue. They are neither moved nor a reason to refuse, the merge says it is verified, and it tells the owner to trash the source folder, which holds the only live copy.
  - Checked: Scratch slots with one queued job: merge-slot said verified and trash it when satisfied; the target ledger held no queued row.
- `_session/migrate-isolation.sh:539` (medium; new): The one-time ledger migration drops jobs waiting in the queue: they get no plan row, no review line and are not counted as skipped, and the old ledger is renamed, so they are never dispatched.
  - Checked: Ran the migration on a made-up ledger with one queued and one next row: applied, 'skipped rows: 0', the queued title is left only in the .migrated and backup files; the planner never reads .queued.
- `hud/scripts/ledger.sh:319` (medium; still open since 2026-12-30, line as of f95e4da8): One field of the wrong type anywhere in an otherwise valid ledger file (for example a thread's task link written as a string) makes the whole ledger read as empty, and the next write replaces the file: Next items, running rows and counters are lost, with no backup and no warning. The decisions file is guarded against this; the ledger is not.
  - Checked: Ran in a scratch ledger: a thread's links.tasks as a string made show report nothing, and next add then replaced the file (old Next items, running job and thread gone, no backup).
- `drive/SKILL.md:65` (medium; new): The drive reply check marks every owner order as handled as soon as it is read, before any of it is carried out. A decision for a task this run does not work, or new scope raised in a standup reply, is never offered again and is lost.
  - Checked: Read drive Phase 0.5 (resolves threads and marks every order read before Phase 1) against replies step 5 (unworked orders stay unmarked); pending.sh lists only unresolved, and ccxp says nothing reads resolved entries.
- `_threads/threads.sh:45` (medium; new, caused by the mending of 30 and 31 December): The mend for the shared thread file fails once the repo has many worktrees (about 80 with long paths, a listing over about 16 KB). awk exits at the first blank line, git gets SIGPIPE, pipefail makes the pipeline fail and the script falls back to the folder-relative path. An escalation recorded in a linked worktree then lands inside that worktree: the reply check in the main clone does not see it and releasing the worktree deletes it, with exit 0 and no message.
  - Checked: Scratch repo with 100 linked worktrees (listing 25 KB): threads add from a linked worktree exited 0 and wrote inside that worktree; list --unresolved in the main clone printed nothing.
  - **Done 2026-12-31**: awk now reads the whole list. A user will notice: an escalation recorded in a linked worktree is in the clone's file again; one already written inside a worktree is not moved. Same pattern: `oh_held` (`_worktree/only-here.sh`) could stop a branch cleanup the same way and is mended; `drive/scripts/post-merge.sh` also leaves early but runs without `set -e`, so its value is right.
- `_threads/threads.sh:45` (low; new): In a submodule, the first entry of 'git worktree list' is the git directory, not the working tree, so the state file is now placed under the superproject's .git/modules/<name>/.claude/state. Entries written before the update in the submodule's own .claude/state are no longer read, so open escalations disappear from the reply check.

## Wanted

- Nothing is marked seen, handled or merged before it is delivered; a migration or slot merge carries queued jobs or refuses; an unreadable ledger is kept and reported, not overwritten; the thread file is found however many worktrees there are.

## Test that is red today

- BATS: a slot merge with a queued ledger job refuses or carries it; a ledger with one wrong-typed field survives the next write; a killed bus delivery leaves the note unread.

## Checked again on main (2027-01-01, at c3560f91), and mended

| Finding | On main before this change | Now |
| --- | --- | --- |
| A bus note marked seen before it is printed | still there (two takes with no print: the second saw a duplicate) | mended: ids are recorded after the print |
| `merge-slot` leaves queued jobs behind | still there ("verified", target queue empty) | mended: queued jobs move with prompt, order, flags and checks, or the merge is refused; the check counts them |
| `migrate-isolation` drops queued jobs | still there (0 queued rows in any slot, "skipped rows: 0") | mended: queued rows are planned, placed, copied and counted |
| One wrong-typed field empties the ledger | still there (also: rows and keys the script did not know were dropped by a write; decisions, authz and lessons had forms of it) | mended, see below |
| Drive marks every order handled on read | still there (skill text) | mended: handled only once carried out or filed (`drive`, `ccxp`, `/slack replies`) |
| Long worktree list moves the thread file | already mended by 6df25d45 | no change |
| Thread file in a submodule | still there | mended: the checkout again; entries in both places are read |

## Release notes

- A bus note stays unread until it has been shown: a delivery that is stopped, killed or cannot print offers it again.
- Merging session slots and the one-time ledger migration take queued jobs with them, or say why they will not. A queued job may get a new number; the output lists old and new.
- One bad value in the ledger no longer empties it. Rows the script cannot read are kept under `unread` in the ledger file, with a warning. A ledger file that cannot be read at all is renamed to `<name>.unreadable-<time>-<pid>` with a message, never overwritten.
- The decisions and authorization files keep fields they do not know; one bad line in the lessons file hides no other lesson.
- An owner's order that a run reads but does not carry out or file is offered again next time.
- In a submodule, open escalations are visible again.

## Test plan

- New or extended BATS, each red before the change: `tests/bus.bats`, `tests/session_merge_slot.bats`, `tests/session_migrate_isolation.bats`, `tests/ledger_robust.bats`, `tests/threads.bats`, `tests/slack_reply_orders.bats` (the last checks skill text).
- Speed on a made-up ledger of 376 KB, old and new script in turns: `show`, `reply`, `start`, `next add`, `next done`, `finish` all within 5% (writes slightly faster: one jq run reads, changes and writes).

## Left as it is

- A kill between the print of a bus note and the record of its id (a few milliseconds) can show that note twice.
- The decisions and authorization files were already refused, not renamed, when unreadable; that stays.
- `_threads/threads.sh` still refuses a state file with a malformed entry as a whole.
