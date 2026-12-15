---
status: In Progress
scheduled: 2026-12-14
estimation: 1
source: T20261211-274104 survey of ccxp and retro SKILL.md (epic E2)
description: ccxp: script step 1.3b's changed-markdown lint guard
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-247805: ccxp: script step 1.3b's changed-markdown lint guard

## TLDR

- **Type**: chore
- **Problem**: the changed-markdown lint recipe is copied in `ccxp/SKILL.md` step 1.3b and `ccxp/scripts/reclaim-sweep-pr.sh`, so a fix lands twice (or once and drifts); `gcpr/scripts/gcpr-prep.sh` holds a third, already `-z`-based parser
- **Solution**: one script, `ccxp/scripts/lint-changed-md.sh [-- pathspec]`, called from both; bats cases on a temp git repo

## Problem

- **Type**: chore
- `ccxp/SKILL.md:384-405` (step 1.3b) derives `$CHANGED_MD` from `git status --porcelain` (skips deletes, strips a rename to the new path, keeps `*.md`) and runs `_docs/lint-docs.sh` check-only.
- `ccxp/scripts/reclaim-sweep-pr.sh:48-64` repeats the same awk and `xargs` call with a `-- dev/TODO/*.md` pathspec. The recipe has needed three fixes already: T20260910-919422 (rename/delete), T20260928-608242 (check-only, mandatory path), T20260929-128287 (zsh word-splitting). Each had to be applied in more than one place (verified: `grep -rn CHANGED_MD` lists both files plus `tests/changed_md_portable.bats`).
- A third copy exists: `gcpr/scripts/gcpr-prep.sh:65-84` (`_gp_changed_all`, NUL-safe, `--untracked-files=all`), behind `gcpr-prep.sh lint`/`changed md|tasks|refs`. It serves `/gcpr` and also feeds the tasks/refs lints and the secrets scan, so it stays out of scope here; listed so the next change checks it.

## Context

- Chore: the friction is the next fix, not a daily cost. Step 1.3b is an LLM-run prose recipe each ccxp tick; the cron script runs the copy.
- `skill-conventions` section 9: deterministic logic goes to `<skill>/scripts/`; siblings to follow are `retro/scripts/journal-sweep.sh` (function-wrapped, sourceable, scoped check-only lint, `::warning::` on stderr) and `ccxp/scripts/reclaim-sweep-pr.sh` (`SKILLS_ROOT` seam).

## Solution

- New `ccxp/scripts/lint-changed-md.sh [-- <pathspec>...]`: `git status --porcelain -z --untracked-files=all [-- pathspec]` (same flags as `gcpr-prep.sh`), skip any entry with `D`, take the new path of `R`/`C`, keep `*.md`, then `_docs/lint-docs.sh <files>`; a lint failure prints `::warning::` and the script still exits 0. No markdown changed: no output.
- `ccxp/SKILL.md` step 1.3b: the bash fence becomes one call; the prose (why, check-only policy) stays short.
- `reclaim-sweep-pr.sh`: the awk block becomes `lint-changed-md.sh -- 'dev/TODO/*.md'`, resolved from its own directory, `SKILLS_ROOT` passed through so its existing test seam still holds.
- `tests/changed_md_portable.bats`: its two recipe-string cases tested the inline snippet that goes away; the argv-per-file guarantee moves to the new script's tests, the "no bare `$CHANGED_MD`" grep stays.
- Rejected: leaving the awk inline in the cron script and only shortening the SKILL.md (keeps the duplication this task exists to remove); sourcing a function from `_docs/` (`gcpr-prep.sh` keeps its own parser: it also feeds the tasks/refs lints and the secrets scan, so merging the two is a separate task).
- Behaviour differences, all deliberate: `--untracked-files=all` (a new `.md` inside a new directory is linted; the old `?? dir/` line was never matched, so it was silently skipped); `-z` parsing (a path with a space or quote is linted, not skipped as a quoted string); direct argv instead of `xargs -0` (one `lint-docs.sh` run, not one per batch); lint output and the warning go to stderr (the cron script's stdout is the summary it forwards to Slack).

## Test plan

- [ ] Unit (bats, temp git repo via `mktemp -d`): modified, added-and-staged, untracked, a new `.md` inside a new directory, renamed (new path linted, old path not), deleted (skipped), a non-markdown change, a name with a space, a pathspec that narrows the scan.
- [ ] Unit: no changed markdown prints nothing and exits 0; lint failure exits 0 with `::warning::` on stderr; outside a git repo exits 3; unknown argument exits 2.
- [ ] Regression: `tests/reclaim_sweep_pr.bats`, `tests/changed_md_portable.bats`, `tests/ccxp.bats` stay green.
- [ ] Docs: `lint-docs.sh ccxp/SKILL.md` clean; `skill_score.py --coverage-check` shows no new gap.

## Done criteria

- [ ] Script exists with bats cases covering rename, delete, untracked, no-md (verify: `tests/ccxp_lint_changed_md.bats`).
- [ ] `ccxp/SKILL.md` step 1.3b is a call, not the awk recipe (verify: `git diff ccxp/SKILL.md`, no `CHANGED_MD` left in it).
- [ ] `reclaim-sweep-pr.sh` calls the script, no duplicate awk (verify: `ccxp/scripts/reclaim-sweep-pr.sh`, `tests/reclaim_sweep_pr.bats` green).

## Root cause

- Not a bug: the recipe was written inline in a SKILL.md step (T20260910-919422 era), then carried into the cron script (with a pathspec) in the initial public release; nobody extracted it because each fix was small. The 2026-12-12 survey (T20261211-274104) ranked it as the remaining deterministic duplicate in ccxp.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `ccxp/SKILL.md` | 384-405 | step 1.3b, the prose recipe to replace |
| `ccxp/scripts/reclaim-sweep-pr.sh` | 48-64 | the duplicate with a pathspec |
| `gcpr/scripts/gcpr-prep.sh` | 65-84 | third parser, out of scope (see Solution) |
| `tests/changed_md_portable.bats` | 1-35 | recipe-string tests to retarget |
| `tests/reclaim_sweep_pr.bats` | 1-90 | `SKILLS_ROOT` seam that must keep working |
| `retro/scripts/journal-sweep.sh` | 1-70 | sibling script style to follow |
