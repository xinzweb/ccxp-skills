---
status: Done
estimation: 1
source: this conversation, 2026-10-12
description: Machine-local cache mapping claimant ids to clone path, repo and branch, with a whois verb
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261012-342180: Local reverse-lookup cache for claimant ids (who owns what on this box)

## TLDR

- **Type**: feature
- **Problem**: `claimed_by` (`cc1-<machine>:<hash>`) is opaque, so nobody can tell which clone holds a claim.
- **Solution**: a mode-600 TSV cache under the profile dir, upserted on `acquire`/`claimant-id`, read by new `task_claim.sh whois` and `claimants [--prune]` verbs.
- **Scope**: informational only; it never feeds claim, reclaim or merge decisions, and never stores the secret.

## Problem

- **Type**: feature
- Verified: `claimed_by` is `cc1-<machine-id>:<path-hash>` (`_session/claimant-id.sh:90-96`, wrapped by `_tc_claimant_id` at `_session/task_claim.sh:106`).
  - The machine-id half is stable per box (`claimant_machine_id`, `claimant-id.sh:83`).
  - The path half is a 16-hex hash of the clone path keyed with a per-machine secret (`claimant_secret`, `claimant-id.sh:37,84`), so it cannot be recomputed from outside the box and is opaque even on it.
- Verified: `pr-owner` prints `owned:<claimed_by>` (`task_claim.sh:947`) and `/todo list`'s Claimed column shows the raw value (`lifecycle.md:102`). Nobody can tell which clone, repo, branch or session holds a claim.
- Verified: `_tc_is_own_cross_repo_clone` (`task_claim.sh:941`) already needs the real clone path passed separately, because the hash cannot be read back.
- Wanted: on one dev box, resolve a claimant id to clone path / repo / branch, so "who owns what" is answerable locally.

## Context

- Identity is defined once in `_session/claimant-id.sh:90-96`; the secret lives in `<profile>/state` (`claimant-id.sh:84`) and is never copied.
- Profile dir has one definition, `_session/profile-dir.sh:21-37` (`CCXP_PROFILE_DIR`); the lock helper `_session/lock.sh` (`lock_acquire`, noclobber-based) is reusable for concurrent writers.
- Verbs live in `_tc_main` (`_session/task_claim.sh:1135-1145`); `_tc_acquire` is at `task_claim.sh:595`.

## Solution

- **Decisions on the open questions** (settled here, per /drive Phase 2):
  - Profile dir: the active profile only, via `CCXP_PROFILE_DIR` (one definition; the same dir that holds the machine id, so ids and their lookup always live together). No cross-profile merging.
  - Session name / pid: not recorded (no liveness; out of scope).
  - Ephemeral cross-repo target clones: `whois` derives `hub_task=T<id>` from a basename matching `<task-id>-*-target`.
  - Reclaim sweep: purely informational. A missing path is flagged `missing` but never feeds `reclaimable`.
- **Cache file**: `$CCXP_PROFILE_DIR/ccxp/claimants.tsv`, one line per claimant id, columns `id, clone_path, repo_slug, branch, last_seen`.
  - TSV, not JSON: no `jq` dependency, atomic rewrite is a plain `awk`; a path containing a tab or newline is skipped (not recorded).
  - Created mode 600 in a 700 dir; rewritten via temp file in the same dir plus `mv`, under `lock_acquire` on `claimants.tsv.lock` (max-age 30 s, 100 tries, 0.1 s pause).
  - Override `CLAIMANT_CACHE_FILE` for tests. The host column is dropped: the machine half of the id already says which host.
- **New file** `_session/claimant-cache.sh` (sourceable, function-wrapped): `claimant_cache_record`, `claimant_cache_whois`, `claimant_cache_list`, `claimant_cache_prune`.
- **Write side**: `_tc_acquire` and the `claimant-id` verb call `claimant_cache_record` best-effort (a failure never blocks a claim); each records the id for the clone path it was computed from.
  - Idempotent upsert; `last_seen` refreshed each call.
  - Repo slug comes from `git remote get-url origin` (no network); branch from `git rev-parse --abbrev-ref HEAD`.
- **Read side**: `task_claim.sh whois <id|owned:<id>>` and `task_claim.sh claimants [--prune]`.
  - Hit: prints `clone_path=... repo=... branch=... last_seen=... path=ok|missing [hub_task=T...]`, exit 0.
  - Machine half differs from this box: `unknown (other host)`, exit 2. Same machine, not cached: `unknown (not in cache)`, exit 1.
  - `claimants` lists all entries (marks missing paths); `--prune` deletes the missing ones.
- **Alternatives rejected**:
  - JSON/JSONL file: needs `jq` or hand-rolled escaping for the same value.
  - Recording into the repo or the task file: would publish the path, which the opaque id exists to avoid (`claimant-id.sh:16-18`).
  - Scanning claimed tasks across clones for enrichment and wiring the path into `/todo list` / `address-pr` messages: bigger surface, follow-up if wanted.

## Test plan

- [x] Unit (`tests/claimant_cache.bats`, temp `CLAUDE_CONFIG_DIR`): upsert idempotency, file mode 600, no secret in the file, concurrent writers, whois hit / miss / foreign host / `owned:` prefix, prune, `CLAUDE_CONFIG_DIR` override, `hub_task` derivation.
- [x] Integration (`tests/task_claim.bats` neighbours): `acquire` records the claimant; a cache write failure does not fail `acquire`.
- [x] CI: `shellcheck`, markdown lint and the repo checks pass on the PR.

## Done criteria

- [x] Upsert is idempotent and keeps mode 600: `tests/claimant_cache.bats` (upsert, mode tests).
- [x] Concurrent writers do not corrupt the file: `tests/claimant_cache.bats` (concurrent test).
- [x] `whois` hit, miss and foreign host: `tests/claimant_cache.bats` (whois tests), `_session/task_claim.sh` `whois` verb.
- [x] `CLAUDE_CONFIG_DIR` override respected: `tests/claimant_cache.bats` (override test).
- [x] `claimants --prune` removes only missing paths: `tests/claimant_cache.bats` (prune test).
- [x] Docs: `_session/README.md` verbs list and `lifecycle.md` Claimed-column note mention `whois`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_session/claimant-id.sh` | 83-96 | identity and secret; read-only for this task |
| `_session/profile-dir.sh` | 21-37 | profile dir resolution |
| `_session/lock.sh` | 1-60 | `lock_acquire` / `lock_release` for the cache |
| `_session/task_claim.sh` | 595, 1135-1145 | `_tc_acquire` hook and verb dispatch |

## Closed (2026-12-11)

- Shipped in the PR titled "feat(session): claimant-id reverse-lookup cache" (see the merged PR for this task); design settled in PR #91, claim in PR #90.
- Met: cache, `whois`, `claimants [--prune]`, docs (`_session/README.md`, `lifecycle.md`); `tests/claimant_cache.bats` (13 tests) plus `claimant_id` and `task_claim` suites green.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the new 140-line script adds two SC2015 info notes on intentional `A && B || C` cleanup chains, and the `acquire` split into a wrapper plus `_tc_acquire_inner` moves an existing long function; file_loc is the new script and tests.
- Not done by design: surfacing the resolved path in `/todo list` and the address-pr `owned:` message; follow-up only if wanted.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no — tests written alongside, not red-first
- Verification (`superpowers:verification-before-completion`): yes — related bats suites run before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): n/a — pending PR review
