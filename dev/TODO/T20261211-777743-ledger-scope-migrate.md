---
status: In Progress
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 7 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-186336]
description: Ledger scope-migrate: backfill repo on legacy rows
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-777743: Ledger scope-migrate: backfill repo on legacy rows

## TLDR

- **Type**: feature (sub-task 7 of T20261211-307689; design in its section 4)
- **Problem**: rows written before ledger scoping (schema 5, PR #263) have no `repo`, so they show in every session forever.
- **Solution**: `ledger.sh scope-migrate` infers `repo` per row (dry run by default, `--apply` writes with a backup); `ledger.sh scope <ref> <repo>` assigns the leftovers by hand.
- **Safety**: only the added `repo` field (plus `"schema":5`) changes; unattributable rows stay as they are and are listed.

## Problem

- Verified: `hud/scripts/ledger.sh` views keep rows whose `repo` is empty in every session (`LEDGER_JQ_MINE`, `mine` predicate), so a legacy row for repo B stays visible in repo A's session.
- Owner decision Q3 (umbrella, line "Q3 legacy rows"): shown once everywhere, then backfilled by repo from the context path or title.
- Without a backfill command the owner would edit the JSON by hand.

## Context

- Registry of repos: `/repo scan` writes `ccxp-repos.json` in the profile dir (`_repos/repos.sh:40`, entries have `path`, `name`, `slug`).
- The stored `repo` value is the owner/name slug, else the directory name (`_session/session.sh:64`, `session_repo`), so the backfill stores the same form.
- Next-item contexts start with the source task path (`hud/scripts/ledger.md`, "Context file naming"); file names carry `t<taskid>`.
- Write path precedent: `ledger-update-locked` normalizes through `ledger-read`; the migration must not, so it edits the raw file.

## Solution

- `ledger.sh scope-migrate [--dry-run|--apply]`: dry run is the default; `--dry-run` is accepted and means the same.
  - Per row without `repo` (running, Next, done, parked, threads) the first hit wins:
    - the first `file://` line of its context file (briefing for threads), longest path prefix against the registry;
    - else the `t<taskid>` in the context file name, found in exactly one registered repo's `dev/TODO/` or `dev/JOURNAL/`.
  - `--apply` takes `<ledger>.lock`, copies the file to `.bak-<UTC>-<pid>`, then adds `repo` through a raw `jq` edit and writes atomically (temp + mv, mode 600).
  - A second run finds nothing to set, writes no backup, leaves the file byte-identical.
- `ledger.sh scope <ref> <repo>`: sets one row by hand (`r<n>`, `n<k>`, `k<n>`, thread slug), under the lock, backup once.
- Alternatives rejected:
  - Reuse `ledger-update` (normalized write): it would rewrite other fields and drop unknown ones, against "never rewrites anything but `repo`".
  - Apply on the default invocation: a real write to the owner's ledger needs an explicit flag; dry run is the safe default.
  - Guess from the row title: no reliable signal, would misassign; those rows are listed instead.

## Root cause

- Introduced by the schema 5 design (PR #263): new rows are stamped, old rows are left unscoped on purpose so nothing is lost; backfill was split out as this sub-task.

## Repo file references

| File | Change |
|---|---|
| `hud/scripts/ledger.sh` | `ledger-scope-*` functions before `ledger()`, two dispatch cases, usage text |
| `hud/scripts/ledger.md` | "Session scoping" backfill bullets, command list |
| `tests/ledger_scope.bats` | five migration and `scope` tests |

## Test plan

- [x] Migration bats with invented rows: inference order (file:// line, then task id), ambiguous task id left unattributed, dry run writes nothing, apply makes one `.bak`, second run changes nothing, rollback from `.bak` restores the exact file (`tests/ledger_scope.bats`, tests 26-30).
- [x] `tests/ledger*.bats` stay green (204 ok).
- Never run against the owner's real ledger from this task: every test uses `CCXP_LEDGER_FILE` temp paths.

## Done criteria

- [x] Dry run is the default and writes nothing: `tests/ledger_scope.bats` "scope-migrate: default is a dry run".
- [x] Existing ledger migrated without loss, one `.bak`, other fields untouched: `tests/ledger_scope.bats` "scope-migrate --apply".
- [x] Idempotent, and rollback restores the file: same file, "second run" assertion and "rollback by restoring the .bak".
- [x] Unattributed rows are listed and left unchanged, assignable by hand: "default is a dry run" (unattributed lines) and "scope <ref> <repo>".
