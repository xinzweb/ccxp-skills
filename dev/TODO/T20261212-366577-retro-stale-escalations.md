---
status: In Progress
scheduled: 2026-12-14
estimation: 2
source: T20261211-274104 survey of ccxp and retro SKILL.md (epic E2)
description: retro: script Phase 1c's stale escalation rules A and B
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
related: T20261211-274104 (retro prose-to-scripts survey), T20261212-247805 (sibling retro script work)
---

# T20261212-366577: retro: script Phase 1c's stale escalation rules A and B

## TLDR

- **Type**: chore
- **Problem**: `retro/SKILL.md` Phase 1c has an LLM re-run Rule A, Rule B, the >14-day surfaced list and three counters by hand every retro, though all of it is deterministic.
- **Solution**: new `retro/scripts/stale-escalations.sh` (gh behind `STALE_ESCALATIONS_GH`), bats in `tests/retro_stale_escalations.bats`, Phase 1c shortened to one call.

## Problem

- Phase 1c (`retro/SKILL.md:118-153`) is a fixed procedure over `threads.sh list --unresolved` plus the journal dir:
  - Rule A: key ends `-pr<N>` and `gh pr view <N>` says MERGED.
  - Rule B: a `dev/JOURNAL/*T<id>-*.md` exists.
  - Leftovers older than 14 days are surfaced; three counters feed Phase 5 and 6.
- No judgment call is involved, so `skill-conventions` section 9 says to script it (verified: the sibling Phase 1/2 steps already did, e.g. `retro/scripts/journal-sweep.sh`).

## Context

- Sibling scripts show the shape: `retro/scripts/interventions.sh:42` takes the gh command from an env var (`INTERVENTIONS_GH`), tests fake it with `fake_gh` (`tests/test_helper.bash:176`).
- `_threads/threads.sh` owns every read and write of the state file; `resolve` is atomic and exits 3 when absent or already resolved.
- `_date/date.sh` gives `d_ago` and `d_epoch`, honouring `NOW=` so tests pin the clock.

## Solution

- `retro/scripts/stale-escalations.sh [--threads-file F] [--journal-dir D]`:
  - Per unresolved entry: Rule A first (resolve at `mergedAt`), else Rule B, else surface when `sent_at` is older than 14 days.
  - Prints TSV lines `resolved-a`, `resolved-b`, `surfaced`, then one `counts` line (`auto_resolved_a=`, `auto_resolved_b=`, `stale_surfaced=`).
  - Behaviour identical to the prose: same key pattern, same journal glob, same resolution texts, A wins over B.
  - Added edge handling the prose left open: a gh failure for one PR warns on stderr and the entry falls through to Rule B and surfacing; an entry with no `sent_at` has no age and is not surfaced.
- `retro/SKILL.md` Phase 1c: the procedure becomes one call plus a description of the output; Phase 5 and 6 keep reading the same three counters.
- Alternatives rejected:
  - Extending `threads.sh` with a `sweep` verb: it would pull gh and the journal layout into the state-file owner, which stays dependency-free.
  - Rule A for legacy keys without the `-<digits>` part (`T254701-pr5`): not matched by the prose pattern either, so behaviour parity wins; left as is.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `retro/scripts/stale-escalations.sh` | new | the sweep |
| `tests/retro_stale_escalations.bats` | new | parity cases, offline |
| `retro/SKILL.md` | 118-153 | Phase 1c shortened to one call |
| `_threads/threads.sh` | 1-30 | state-file contract (unchanged) |

## Test plan

- [ ] Unit (bats, `tests/retro_stale_escalations.bats`): Rule A resolves at `mergedAt` with the exact resolution text; open and closed-unmerged PRs are left alone.
- [ ] Unit: Rule B resolves from a journal file, with and without a `-pr<N>` suffix; A wins when both match.
- [ ] Unit: surfaced list honours the 14-day cutoff; counts line matches; resolved and fresh entries are untouched; gh failure and malformed file behave as documented.
- [ ] Local: full `bats tests/retro_stale_escalations.bats` and the repo lint checks (skill-quality, markdown) pass.
- [ ] CI: all required checks finish green on the PR.

## Done criteria

- [ ] The script lands with bats cases (`tests/retro_stale_escalations.bats`, all green).
- [ ] The SKILL.md Phase 1c prose is replaced by a call (`git diff` of `retro/SKILL.md:118-153`; `skill_score.py --coverage` shows no `unreferenced-script`).
- [ ] Behaviour parity: resolution texts and counter names unchanged (cases in `tests/retro_stale_escalations.bats`).
