---
status: Done
scheduled: 2026-12-07
estimation: 2
source: Owner request 2026-11-23 (job 1359)
type: chore
description: Remove personal names, roles, account names and similar PII from docs and task files of the public repo
---

# T20261123-135901: Scrub PII from the public repo

## Problem

- Owner's words: "remove any PII info from the public repo."
- PR #693 (T20261122-234265) copied a spec verbatim; it named the owner and role, and described personal vs work setup
- A repo scan found more personal names, a role word, account handles and a work email in `dev/` docs and task files

## Design

- Replace names with "the owner" / "the maintainer"; replace account handles with `<owner-account>`; keep technical content
- Edit only docs, journals and task files
- Do not edit code, tests, fixtures or `.github/CODEOWNERS` (functional); list them for the owner
- Git history keeps the old text; rewriting history is not authorized (recommend only)

## Acceptance criteria

- [x] No personal names, role words, emails or account handles left in `dev/**/*.md` and `hud/README.md`
- [x] Remaining matches in code/tests/fixtures/CODEOWNERS listed in the PR

## Fix

- First pass (commit d5fee93) replaced names, roles and account handles in 24 docs and task files with role placeholders.
- Second pass (this PR): 12 newer journal and task files (10 `owner:` fields, 2 attributed quotes) had picked the owner's name up again after the first pass; replaced with `owner: owner` and unattributed "Owner (date)".
- Verified: no e-mail addresses (other than `git@` remote URLs and noreply trailers) in `dev/**/*.md` or `hud/README.md`.

## Files changed

| Area | Change |
|------|--------|
| `dev/JOURNAL/*.md`, `dev/TODO/*.md` (12 files) | owner field and attribution scrubbed |
| `dev/TODO/queue.md` | entry removed on close |

## Next steps (for the owner)

- Left alone as functional: 4 occurrences in 4 files under `tests/fixtures/design-score/` (a log line) and `hud/pure.test.ts` (account-name test fixtures); changing them needs a test-aware edit. The `xinzweb` slug stays where it is a working URL.
- Git history still holds the old text; a history rewrite is not authorized here (recommendation only).
- `/secrets-check --pii` (PR #234) with the owner's private alias list can confirm completeness.
