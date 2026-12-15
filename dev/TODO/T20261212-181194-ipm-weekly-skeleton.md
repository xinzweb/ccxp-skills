---
status: In Progress
scheduled: 2026-12-14
estimation: 3
source: T20261211-179014 survey of ipm/SKILL.md (epic E2)
description: ipm: script step 5's ipm-weekly.md skeleton and scheduled stamping
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261212-181194: ipm: script step 5's ipm-weekly.md skeleton and scheduled stamping

## TLDR

- **Type**: chore
- **Problem**: `/ipm` step 0 (the Monday date) and step 5 (the `ipm-weekly.md` tables, the `Pre-IPM staging` marker drop and the `scheduled:` stamping) are mechanical work an LLM re-derives each run (`ipm/SKILL.md` step 0 one-liner, step 5 template and bullets before the change).
- **Solution**: `ipm/scripts/ipm-weekly.sh` with `monday` and `render`; SKILL.md calls it once per step, judgment (what is committed or cut, and why) stays with the caller.
- **Behaviour**: identical for every case the prose covered; the one deliberate difference is step 0's Monday on Tuesday to Sunday under GNU `date` (see Context).

## Problem

- Given the committed ids and cuts (judgment, passed in), render the `ipm-weekly.md` tables with `taskid-mdlink`, drop the `Pre-IPM staging` marker of an existing stub, and set `scheduled: ${SCHEDULED}` (always overwrite) on each committed task file; also step 0's Monday computation. Step 5b's ROADMAP archive rule (4-week roll-off) is a later, separate candidate.
- Evidence (verified): `ls ipm/scripts` shows `ipm-carry.sh`, `ipm-cut.sh`, `ipm-eligible.sh` and no renderer; `ipm/SKILL.md` step 5 carried a 35-line markdown template plus the link and `scheduled:` rules in prose.
- Follow `skill-conventions` section 9: script under `ipm/scripts/`, bats cases in `tests/ipm.bats`, SKILL.md step shortened to one call, behaviour identical.

## Context

- Siblings that just merged: `ipm-cut.sh` (T20261212-277861) and `ipm-eligible.sh` (T20261212-157032); same layout, same `_ipm_cut_*` frontmatter helpers (the new script sources `ipm-cut.sh` and reuses `_ipm_cut_fm`, `_ipm_cut_title`, `_ipm_cut_set_scheduled`, `_ipm_cut_add_days`).
- Real format (verified): `dev/JOURNAL/2026-12-07-ipm-weekly.md` is the only committed IPM file in the repo (`git log --all -- '*ipm-weekly.md'` finds no other); the renderer reproduces its title line, `**Scheduled**` / `**IPM duration**` header, the section order and the table headers, and a bats case diffs those lines against that file.
- Disagreements found, kept as the real file has them:
  - The real file links tasks with a blob URL (`.../blob/main/dev/TODO/...`), while `ipm/SKILL.md` says `taskid-mdlink`, which defaults to the issue URL; the script follows the SKILL.md (issue URL, falling back to a search link).
  - The real file has no `## Carry-over candidates` (no prior cuts) and no italic notes under Mid-week or Cut; the script omits both.
  - The stub header written by `ipm-cut.sh` (`**Status**: Pre-IPM staging`) cannot be compared with a real stub: no committed history holds one (the `/task stage` template is not in the repo).
- Step 0 under GNU `date`: `date -d monday` returns the NEXT Monday from Tuesday on, BSD `date -v-Mon` the previous one; `_date/date.sh monday` (documented there as the replacement) returns the Monday on or before today, which is what the SKILL.md text ("the current iteration's Monday") and the real 2026-12-07 run (executed on the Friday 2026-12-11) mean. Same result on a Monday.
- Known bug kept out of the output: `_taskid/url.sh` `taskid-repo-slug` does not understand an SSH host alias remote (`git@github-work:owner/repo`), so `taskid-mdlink` builds `search?q=repo:git@github-work:owner/repo+...`. This clone's own origin is such an alias. The script redefines `taskid-repo-slug` after sourcing `url.sh` (last two path segments of origin), and a bats case asserts the alias remote yields `acme/demo` links. The bug in `url.sh` itself stays open (outside this task's scope).

## Solution

- `ipm-weekly.sh monday [DATE]` prints the Monday on or before DATE (default today) via `_date/date.sh`.
- `ipm-weekly.sh render --scheduled MON [--duration T] [--commit T<id> "<why>"]... [--cut T<id> "<reason>"]... [--prev-ipm D --candidate T<id> "<prior>" "<disposition>"]... [--note T]... [--replace]`:
  - Resolves every task file first (a missing one prints `missing`, exits 3, writes nothing).
  - Rows in `queue.md` order, `Status` / `Est` / `Deadline` from frontmatter, title from the H1, `|` escaped.
  - Stub with the `Pre-IPM staging` marker: revised in place (marker dropped, `## Candidates` kept, missing sections added); no file: created; a committed file: exit 4 unless `--replace`.
  - Stamps `scheduled: MON` on each `--commit` task, always overwriting (later, empty and missing values included).
- Alternatives rejected:
  - Fix `url.sh` in this change: outside the scope limit (SKILL.md, the new script, `tests/ipm.bats`); the local override contains the bug and the fix stays a separate task.
  - Reuse `_ipm/stamp-scheduled.sh`: it is forward-only and resolves its own date, while step 5 says always overwrite with the explicit `${SCHEDULED}`.
  - Keep the template in SKILL.md next to the script: two copies of the format drift apart; the bats case against the real file is the guard.

## Test plan

- [x] Unit: 23 new `weekly:` cases in `tests/ipm.bats` (Monday, cold render and order, real-format parity, pipe escaping, alias-host and https/ssh remotes, stub revision, refuse and `--replace`, always-overwrite stamping, cuts untouched, candidates and notes, missing task, usage, empty or tab why, duplicate ids, marker only on the header line, queue entry order, bash 3.2, no origin, no frontmatter, newline in text).
- [x] Regression: `bats tests/ipm.bats tests/ipm_current.bats tests/ipm_cron_eligibility.bats tests/skill_script_contract.bats tests/stamp_scheduled.bats`.
- [x] Gates: `skill_score.py --check` and `--coverage --coverage-check` stay green.

## Done criteria

- [x] The script lands with bats cases (`ipm/scripts/ipm-weekly.sh`, `tests/ipm.bats` cases prefixed `weekly:`).
- [x] The SKILL.md prose is replaced by a call (`ipm/SKILL.md` step 0 and step 5; `git diff` of `ipm/SKILL.md`).
- [x] Behaviour identical: always-overwrite stamping, marker drop, linked task cells, `queue.md` order (`tests/ipm.bats` cases `weekly: scheduled is always overwritten`, `weekly: a staging stub is revised in place`, `weekly: cold render writes the committed table`).
- [x] No real `/ipm` run and no edit of any real `ipm-weekly.md` or `scheduled:` outside bats temp fixtures (scope limit).
- [x] The `taskid-mdlink` alias-host bug does not reach the tables (`tests/ipm.bats` case `weekly: an SSH host alias remote`).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `ipm/scripts/ipm-weekly.sh` | whole file | new script |
| `ipm/SKILL.md` | step 0, step 5 | prose replaced by calls |
| `tests/ipm.bats` | `weekly:` cases | parity and edge cases |
| `dev/JOURNAL/2026-12-07-ipm-weekly.md` | whole file | the real format the renderer is checked against |
| `_taskid/url.sh` | `taskid-repo-slug` | alias-host bug worked around locally |

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests written alongside the script (behaviour-preserving extraction)
- Verification (`ccxp-skills:verification-before-completion`): yes, test, score and CI gates run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): to be filled at close
