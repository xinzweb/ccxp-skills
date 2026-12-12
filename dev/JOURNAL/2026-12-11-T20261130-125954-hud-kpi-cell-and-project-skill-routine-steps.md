---
status: Done
estimation: 1
type: feature
source: owner request via the synxdb-build-pipeline session, 2026-12-01 (T20261130-193000 in Synx-Data-Labs/synxdb-build-pipeline; d193, d194)
related: T20261114-267875
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261130-125954: HUD KPI cell from the ops KPI JSON, and routine steps that call repo skills

## TLDR

- **Type**: feature
- **Problem**: the standing KPIs a routine writes to `ccxp-kpi/<repo>.json` are invisible in the HUD, and a routine step cannot call a repo skill.
- **Solution**: a `kpi` HUD cell fed by a new local-file helper `hud/scripts/hud-kpi.sh`, and `routine-config.py` accepting a bare name found under `<repo>/.claude/skills/`.
- **Contract**: the task text states the fields (`ci.green_of_7`, `support.backlog`, `support.ttfr.p90_hours`, `support.ttr.median_hours`, `generated_at`); the reader is tolerant (a missing field is skipped; `generated_at` is ISO 8601 or epoch seconds, assumed).

## Problem

- **Type**: feature
- Owner (2026-12-01): "Let's enable routines, we need those to start tracking our standing KPIs." The standing KPIs (nightly CI, support queue) are now computed by the `nightly-health` and `support-queue` routines of synxdb-build-pipeline, but nothing shows them in the HUD.
- The routines write a KPI JSON file at `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-kpi/synxdb-build-pipeline.json` (definitions: `dev/ops-kpis.md` in synxdb-build-pipeline; wall-clock, 24x7). Fields used by the cell: `ci.green_of_7`, `support.backlog`, `support.ttfr.p90_hours`, `support.ttr.median_hours`, `generated_at`.
- Wanted: one compact HUD cell reading that file, for example `CI 6/7 · SUP 4 open · TTFR 1.2d · TTR 5d`:
  - durations in days when 24 h or more, hours below;
  - mark a value that misses its confirmed target (TTFR p90 within 24 h) or an interim target (6 of 7 green);
  - the cell is absent when the file is missing or older than 2 days, and never blocks the HUD render.
- Second item, same task: `routine-due.sh check` resolves only plugin skills (`agent-pairing/scripts/routine-config.py`, `skill_exists`), so a routine step that calls a repo skill (`.claude/skills/<name>/SKILL.md`) is dropped as "unknown skill". synxdb-build-pipeline works around it with a prefixed name (`/project:ops-kpi`). Make `skill_exists` also accept a repo skill found under the working repo's `.claude/skills/`, then the workaround can go.
- Done looks like: the cell renders from a sample KPI JSON in a test; the missing and stale file cases are covered; `check` accepts a routine step naming a repo skill; documented in `hud/HELP.md` and `agent-pairing/rituals.md`.

## Context

- Pattern copied from the nightly cell: helper emits JSON into `hud/scripts/hud-data.sh` (`hud/scripts/hud-nightly.sh`), `hud/model.ts` parses untrusted JSON and draws a cell, `hud/config.ts` lists the field (verified).
- Repo skills: `agent-pairing/scripts/routine-config.py` `skill_problem` only looked under the plugin root (verified, before this change).

## Solution

- Helper `hud-kpi-json <repo>` reads `<profile>/ccxp-kpi/<repo>.json` (no network, no cache, no writes); null when missing, unreadable, not JSON, no value, `generated_at` missing or older than 2 days (`HUD_KPI_MAX_AGE`), so the cell is absent and nothing can block the render.
- Cell `CI 6/7 · SUP 4 open · TTFR 1.2d · TTR 5d`: durations in days from 24 h; CI below 6 of 7 and TTFR p90 over 24 h are marked `!` in the warning colour; it shrinks in steps and is dropped after issues and before bus; `fields` name `kpi` (default on); details show it in SUPPORT.
- `routine-due.sh` passes `--repo-skills <repo>/.claude/skills`; `skill_problem` accepts a plain directory name with a `SKILL.md` there after the plugin lookup (plugin skill wins). Output and exit codes of `claim`/`check` for existing routines are unchanged.
- Alternatives rejected:
  - Computing the cell text in bash: splits formatting from the HUD's width-stepping model.
  - Reading the producer repo's definitions: out of scope and owned by another session; the contract is the task text.
  - A cache like nightly: a local file read is cheap, a cache would only add staleness.

## Test plan

- [x] `tests/hud_kpi.bats`: fresh, fractional and epoch time, skipped fields, stale/future/missing/bad JSON/bad name/off, and `hud-data.sh` end to end (temp dirs only).
- [x] `hud/pure.test.ts`: formatting, targets, shrinking, absence, parsing.
- [x] `tests/routine_check.bats`: repo skill accepted, path names and SKILL.md-less dirs rejected; `routine_due`/`routine_run` unchanged.

## Done criteria

- [x] Cell renders from sample JSON: `hud/pure.test.ts` kpi cell test, `tests/hud_kpi.bats` test 1.
- [x] Missing and stale file: `tests/hud_kpi.bats` test 4.
- [x] `check` accepts a repo skill: `tests/routine_check.bats` repo skill tests.
- [x] Documented: `hud/HELP.md` `## kpi`, `hud/README.md` KPI cell, `agent-pairing/rituals.md` routine keys.

## Root cause

- Not a bug: both gaps are missing features. The nightly cell (`hud/scripts/hud-nightly.sh`) reads only `gh`; no HUD cell reads a routine-written file (verified by grep for `ccxp-kpi`, no hits before this change).
- `skill_problem` in `agent-pairing/scripts/routine-config.py` resolved only the plugin root since the routine config landed (T20261114-144275, deliberate: plugin skills only, oversight for repo skills).

## Repo file references

| File | Change |
|------|--------|
| `hud/scripts/hud-kpi.sh` | new helper |
| `hud/scripts/hud-data.sh` | `kpi` key |
| `hud/model.ts`, `hud/config.ts`, `types/index.d.ts` | parse, cell, field |
| `agent-pairing/scripts/routine-config.py`, `routine-due.sh` | repo skills |

## Closed (2026-12-11)

- Shipped in PR #252: `kpi` HUD cell (`hud/scripts/hud-kpi.sh`, `hud/model.ts`) and repo skills in `routine-due.sh check` (`routine-config.py`).
- Met: all four done criteria (tests in `tests/hud_kpi.bats`, `hud/pure.test.ts`, `tests/routine_check.bats`; docs in `hud/HELP.md`, `hud/README.md`, `agent-pairing/rituals.md`).
- Assumed, unverified against the producer: `generated_at` is ISO 8601 UTC or epoch seconds; the file name is the origin repo name. The producer's own workaround (`/project:ops-kpi`) can now be replaced by a bare repo skill name (producer-side change, not ours).
- Quality regression (shellcheck_info,max_fn_lines,file_loc): new helper and one more cell variant function in the large `hud/model.ts` and `hud/scripts/hud-data.sh`; additive and covered by tests.
- Follow-ups: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): tests written alongside the code, not red-first
- Verification (`ccxp-skills:verification-before-completion`): yes, evidence below
