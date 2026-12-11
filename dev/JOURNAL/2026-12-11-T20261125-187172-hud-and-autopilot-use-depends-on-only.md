---
status: Done
estimation: 2
depends_on: [T20261125-255147]
source: split of T20261125-264487 (retire blocks), epic E3
related: T20261125-264487, T20261124-158321
description: HUD blocked bucket counts open depends_on, autopilot big-task rule gives the umbrella depends_on its sub-tasks instead of sub-tasks blocks the umbrella
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261125-187172: HUD blocked bucket and autopilot big-task rule on depends_on

## TLDR

- **Type**: feature
- **Problem**: the HUD queue cell's `blocked` bucket only sees legacy `Blocked by T<id>` status, and the autopilot Big tasks rule still tells sub-tasks to carry `blocks: <original>`.
- **Solution**: count an open `depends_on` entry (and an open task's legacy `blocks:` target) as blocked; the umbrella gets `depends_on: [sub-ids]`, status untouched.

## Problem

- **Type**: feature
- HUD `hud/scripts/hud-lib.sh` "blocked" bucket counts only legacy `Blocked by T<id>` status; it must also count a task with an open `depends_on` entry (and, from the compat reader, a task named in an open task's legacy `blocks:`). Update `hud/README.md`, `hud/HELP.md`, `hud/model.ts` comment.
- `autopilot/SKILL.md` Big tasks rule tells sub-tasks to carry `blocks: <original>`. Change it: the original gets `depends_on: [sub-ids]` and queue order puts the sub-tasks right before it; its `status:` stays untouched. Keep net-zero size (the file is size-sensitive); `autopilot-state.sh` comments follow.
- Tests: `tests/hud_queue_source.bats` (blocked bucket), `tests/autopilot_state.bats`. Rebase on HUD changes already on main first.

## Context

- `depends_on:` is the only authored relation (T20261125-255147); consumers read dependants from it (T20261125-361713, PR #36).
- Compat reader: `todo-deps` and `todo-legacy-blocks` in `todo/scripts/_lib.sh:40-90` parse flow and block-list forms.
- The bucket is computed by one awk plus one jq in `sl-queue-json` (`hud/scripts/hud-lib.sh:574-627`); the `blocked` branch is `hud-lib.sh:624`.

## Solution

- **HUD**: the queue awk also collects each queued task's `depends_on:` ids (flow or list form, `#` comments stripped); a second awk over every open `dev/TODO/T*.md` collects ids named by legacy `blocks:` lines. jq marks `blocked` when any dep, or the task itself via a legacy `blocks:`, is still in `dev/TODO/`. The legacy `Blocked by` status rule stays. Order stays epic, blocked, claimed, ready.
- **Docs**: `hud/README.md` (queue cell, bucket rule 2), `hud/HELP.md`, `hud/model.ts` comment, and the `hud-lib.sh` header comment say "open `depends_on` or legacy `Blocked by`".
- **Autopilot**: Big tasks rule in `autopilot/SKILL.md:111` becomes: the original gets `depends_on: [sub-ids]` (edit its frontmatter, status untouched), `/stage <sub-id>` puts each sub-task right before it; net-zero size by dropping the now-redundant `Blocked by` aside.
- **Decision**: autopilot pickability (`ap-eligible`, `top`, `autopilot-state.sh:812`) is unchanged and stays order-only for `depends_on`, as the task text says (queue order puts the sub-tasks right before the umbrella; its `status:` is untouched). The HUD may count the umbrella as blocked while the autopilot can still reach it after the sub-tasks are done or held; a `depends_on` gate in `ap-eligible` is out of scope here.
- **Rejected**: counting closed deps (a closed dependency is resolved, matches the existing `Blocked by` rule); changing the epic precedence (out of scope); a new pass over journal files (open means present in `dev/TODO/`, same as today).

## Test plan

- [x] `tests/hud_queue_source.bats`: a task with an open `depends_on` (flow and list form) is `blocked`; a closed dep is `ready`; a task named in an open task's legacy `blocks:` is `blocked`.
- [x] `tests/autopilot_state.bats`: the SKILL.md Big tasks text names `depends_on` and not `blocks: T<original-id>`; size cap test still passes.
- [x] Full `bats tests/` and CI green.

## Done criteria

- [x] Open `depends_on` counted as blocked: `tests/hud_queue_source.bats` new cases.
- [x] Legacy `blocks:` target counted as blocked: `tests/hud_queue_source.bats` new case.
- [x] Big tasks rule uses `depends_on`: `autopilot/SKILL.md:111`, `tests/autopilot_state.bats`.
- [x] Docs updated: `hud/README.md`, `hud/HELP.md`, `hud/model.ts:935`.

## Closed (2026-12-11)

- Shipped in **PR #40** (design PR #38, claim PR #37).
- Met: open `depends_on` and legacy `blocks:` targets count as blocked (`hud/scripts/hud-lib.sh`, `tests/hud_queue_source.bats` 4 new cases); Big tasks rule on `depends_on` (`autopilot/SKILL.md:111`, `tests/autopilot_state.bats`); docs updated. 278 related bats pass locally; full suite left to CI.
- Not done by design: autopilot pickability stays order-only for `depends_on` (see Solution, Decision).
- Quality regression (shellcheck_error,shellcheck_warning,max_fn_lines,file_loc): first scoreboard record for these files; the two shellcheck findings (SC2066 at hud-lib.sh:33, SC2010 at :618) exist on main unchanged, and the growth is the added awk/jq block in a large existing function.

## Skills invoked

- TDD (`superpowers:test-driven-development`): yes, tests written red first (code-class)
- Verification (`superpowers:verification-before-completion`): yes, related bats run before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, design review findings addressed on PR #38
