---
status: Done
estimation: 1
source: work-session report via the bus, 2026-12-13 (gap found after running the migration on its repos)
related: T20261124-177980
description: todo-deps.sh migrate leaves the legacy plain blocked-by frontmatter key behind, so the dependency is listed twice; convert it into depends_on and remove the key
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261213-342026: migrate handles the legacy blocked-by frontmatter key

## Problem

- **Type**: bug
- Found after `todo-deps.sh migrate` (T20261124-177980) ran on two consumer repos: the plain `blocked-by:` key was left in 3 + 5 task files.
- Result: the dependency shows twice, once in `blocked-by:` and once in the new `depends_on`.
- Done: `migrate` converts `blocked-by:` into `depends_on`, deduplicating against existing entries, and removes the old key.
- Running `migrate` again changes nothing (idempotent); `--dry-run` reports the conversion.
- Bats test for both the conversion and the rerun.

## Design

- Design approved in-conversation 2026-12-13 (owner brief: convert `blocked-by:` into `depends_on`, remove the key, dedupe, idempotent). Design PR skipped.
- Fourth pass in `todo/scripts/todo_deps_migrate.py`, after the `needs:` pass, mirroring it.
- Accepted values: task ids, `person:<alias>`, `ext:<text>`. Anything else (free text, the task's own id) is reported and the key is kept, never dropped.
- Test plan: `tests/todo-deps.bats` (conversion with dedup, rerun is a no-op, free text kept, dry run writes nothing).

## Done criteria

- Key converted, deduplicated, removed: `tests/todo-deps.bats` "legacy blocked-by key moves into depends_on".
- Idempotent: same test, second run checksum equal.
- Free text kept and reported: "blocked-by key with free text is reported and kept".

## Closed (2026-12-13)

- Shipped in PR #385: `todo-deps.sh migrate` now has a fourth pass that moves a legacy plain `blocked-by:` key into `depends_on` (deduplicated, key removed, idempotent; `--dry-run` reports it).
- Met: all three done criteria (see the tests named under Done criteria); `bats tests/todo-deps.bats` is green.
- Safety: a `blocked-by:` value that is free text (or the task's own id) is reported and kept, never dropped.
- Not run against the consumer repos; the owner decides the release that carries this fix.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — tests written alongside the change
- Verification (`ccxp-skills:verification-before-completion`): yes — bats run plus /address-pr gate
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no — no findings
