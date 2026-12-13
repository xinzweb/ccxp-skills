---
status: Done
estimation: 1
source: work-session report via the bus, 2026-12-13 (gap found after running the migration on its repos)
related: T20261124-177980
description: todo-deps.sh migrate leaves blocks lines that name ids with no task file, or free text, so lint keeps warning; decide and implement a safe, visible behaviour
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261213-315919: migrate and unresolvable blocks lines

## Problem

- **Type**: bug
- `migrate` leaves a `blocks:` line as-is when it names an id with no task file, or holds free text; lint then warns on it forever.
- Done: the behaviour is decided and recorded here, then implemented. Candidates: report and keep with a clear warning naming the file, line and missing id, or an opt-in `--prune-missing`.
- Hard rule: free text is never dropped silently.
- Bats test for each case.

## Design

- Design approved in-conversation 2026-12-13 (owner brief: report and keep with a clear warning, or a `--prune-missing` option; never drop free text silently). Design PR skipped.
- **Decision**: do both. Default is report-and-keep; `--prune-missing` is the explicit opt-in removal.
  - Default: a `blocks:` id with no task file stays in `blocks:`; the warning names the task, the id and the whole line. A free-text line with no id is now kept whole (it used to be removed with a report) and warned about.
  - `--prune-missing`: removes missing ids and id-less free-text lines, printing every removed line verbatim as `pruned`. Resolvable ids on the same line are still converted.
  - A new line `SUMMARY-BLOCKS-UNRESOLVED kept=N pruned=N` gives the counts.
- Alternatives rejected: pruning by default (silent data loss risk for free text); a separate `--keep-text` flag (more surface for no gain).
- Code: `todo/scripts/todo_deps_migrate.py` (blocks pass), flag parsing in `todo/scripts/todo-deps.sh`.

## Done criteria

- Default keeps and warns with line and id: `tests/todo-deps.bats` "unresolvable blocks lines are kept and warned about".
- `--prune-missing` removes, prints each line, dry run writes nothing, rerun is a no-op: "migrate --prune-missing removes missing ids".
- Free text never dropped silently: the id-less test case in the existing "an id-less blocks line is reported" test (now asserts the line is kept).

## Closed (2026-12-13)

- Shipped in PR #387: `todo-deps.sh migrate` keeps unresolvable `blocks:` entries and warns with the task, line and missing id; new `--prune-missing` removes them, printing every removed line.
- Behaviour change: an id-less free-text `blocks:` line is now kept by default (it was removed with a report before).
- Met: all three done criteria; `bats tests/todo-deps.bats` green (40 tests).
- The consumer repos keep their lint warnings until their owners run `migrate --prune-missing` or edit the lines; release timing is the owner's call.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written alongside the change
- Verification (`ccxp-skills:verification-before-completion`): yes — bats run plus /address-pr gate
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no — see PR
