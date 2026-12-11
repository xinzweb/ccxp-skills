---
status: Done
estimation: 1
depends_on: [T20261211-106390, T20261211-419206]
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: ccxp-agent persona rule: dispatch the rule book export after rule changes (slice 3b of T20261112-143063)
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-412627: ccxp-agent persona rule: dispatch the rule book export after rule changes (slice 3b of T20261112-143063)

## Problem

- Slice 3b of umbrella T20261112-143063: add the dispatcher rule to the ccxp-agent persona (`agent-pairing/assets/ccxp-agent.md`).
  - When the pending-export notice appears, dispatch one export job running the generic renderer to the configured rule book path, then clear the marker.
  - Document the whole feature once in `agent-pairing/` docs; with the key unset the persona behaves as before.
- Done looks like
  - Persona rule present and within the persona line cap; docs updated; related persona-lint tests green.

## TLDR

- **Type**: feature (persona text, docs, one bats test)
- **Problem**: the export-pending hook note (slice 2) tells the agent what to do only through hook text; the persona itself has no rule, so the behaviour is not owned or documented.
- **Solution**: one bullet in the persona's "Decisions log" section tells the dispatcher to run one job for `rulebook-pending.sh export` when the note appears; `agent-pairing/rulebook.md` documents the whole feature. Key unset: no note, no change.

## Context

- Builds on merged slices: `agent-pairing/scripts/rulebook-path.sh` (PR #144), `render-rulebook.sh` (PR #149), `hooks/rulebook-hook.sh` and `rulebook-pending.sh export` (PR #153); *verified* by reading them.
- Size guard: `tests/agent_pairing.bats` ("persona distill ... 45000 B guard") had 69 bytes of headroom, `ccxp-agent.md` was 44931 B; *verified* with `wc -c`.

## Solution

- Add one bullet to `agent-pairing/assets/ccxp-agent.md` (Decisions log section): on the `Rule book export pending` note, dispatch ONE job running `bash <plugin-dir>/agent-pairing/scripts/rulebook-pending.sh export`, then tell the owner.
- Pay for the bytes by tightening wording in the same section and the repo-context paragraph (no behaviour change; every grep in `tests/agent_pairing.bats` still passes). Result 44997 B, 226 lines.
- Document the rule once in `agent-pairing/rulebook.md` ("The persona rule") and the `SKILL.md` index line.
- Alternatives rejected:
  - Raise the 45000 B guard: it exists to keep the persona small; trimming is cheaper than loosening it.
  - Put the full procedure in the persona: the hook note already carries the command, so the persona keeps one line and the docs hold the rest.

## Test plan

- [x] `bats tests/agent_pairing.bats` (new test "persona dispatches the rule book export ...", size guard, every existing grep).
- [x] `bats tests/persona_check.bats tests/distill.bats tests/terms.bats tests/rulebook_pending.bats tests/rulebook_path.bats tests/render_rulebook.bats` pass (full `bats tests/` not run: it can hang on gh-go/bus tests).
- [x] CI green on the PR.

## Done criteria

- [x] Persona rule present: `agent-pairing/assets/ccxp-agent.md` (Decisions log, "Rule book export" bullet), `tests/agent_pairing.bats` new test.
- [x] Within the size/line cap: 44997 B (< 45000 guard, < 48500 cap), `tests/agent_pairing.bats` size guard test.
- [x] Docs updated: `agent-pairing/rulebook.md` "The persona rule", `agent-pairing/SKILL.md` index line.
- [x] Key unset behaves as before: no marker and no hook output (`tests/rulebook_pending.bats` test 1); the persona rule fires only on the note.

## Closed (2026-12-11)

- Shipped in **PR #156** (claim PR #155); CI green and an independent review posted on the PR.
- All done criteria met (see mapping above); this was the last slice of umbrella T20261112-143063.
- Quality probe: skipped, the change is persona text plus one bats test, no measurable source files.
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no — persona text plus one structural bats test
- Verification (`ccxp-skills:verification-before-completion`): yes — fresh bats runs, CI, independent review
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no — didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): no — see PR comments
