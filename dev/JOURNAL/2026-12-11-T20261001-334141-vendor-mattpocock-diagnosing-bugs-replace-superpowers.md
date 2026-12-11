---
status: Done
scheduled: 2026-10-12
estimation: 3
source: T20260923-292618 survey
related: T20260923-292618
claimed_by:
claimed_role:
---

# T20261001-334141: Vendor `mattpocock/skills` `diagnosing-bugs` to replace the `superpowers:systematic-debugging` soft gate

## TLDR

- Vendor `diagnosing-bugs` from `mattpocock/skills` as native `diagnosing-bugs/SKILL.md` (MIT, attributed).
- Repoint `drive/SKILL.md` Phase 3.5 and the Phase 7.0 audit line to it.
- Same pattern as PR #64 (`tdd`); standalone skill, not inline.

## Problem

- `drive/SKILL.md` Phase 3.5 (current `grep -n "superpowers:" drive/SKILL.md`
  line ~361) invokes `superpowers:systematic-debugging` whenever
  implementation gets stuck (test won't go green after 2 attempts, a
  pipeline failure, "trying things rather than forming hypotheses").
- Maintainer preference (T20260923-292618, 2026-09-23 conversation): prefer
  `mattpocock-skills`' leaner equivalents over the generic `superpowers`
  suite where one exists.
- `mattpocock/skills`' `skills/engineering/diagnosing-bugs/SKILL.md` (fetched
  2026-10-01) is a comparable disciplined debugging loop: Phase 1 is
  "build a feedback loop" (a tight pass/fail signal for the specific bug) —
  "This is the skill. Everything else is mechanical" — followed by
  bisection/hypothesis-testing/instrumentation phases, plus a secret-redaction
  rule for any captured output shown along the way. It is not currently
  vendored anywhere in `ccxp-skills`.

## Context

- Same porting pattern as T20261001-289904 (tdd) and the T20260912-279229
  precedent (`grilling` → `incept`) — vendor the substance, drop the
  external-plugin dependency.
- Lower risk than the TDD or verification-before-completion gates: this is a
  single soft-trigger call site (invoked "when the smell appears, not on
  every test failure"), not a hard pre-PR/pre-merge gate.
- Also referenced in the Phase 7.0 "Skills invoked" audit-block template
  (`Systematic debugging (\`superpowers:systematic-debugging\`)`) — update in
  the same PR, same reasoning as T20261001-289904's audit-block note.

## Solution

- Vendor `mattpocock/skills`' `diagnosing-bugs/SKILL.md` content (the
  feedback-loop-first discipline, redaction rule, phased approach) into a
  native skill or inline guidance — scope standalone-skill vs. inline
  decision during implementation.
- Swap `drive/SKILL.md` Phase 3.5's invocation target to the new name.
- Update the Phase 7.0 audit-block template line to match.
- **Alternatives rejected**:
  - *Keep `superpowers:systematic-debugging`* — rejected per maintainer
    preference.
  - *Merge this into the same follow-up PR as T20261001-289904 (tdd)* —
    rejected: each is independently scoped and independently portable; a
    combined PR risks scope creep past the single-swap-per-task convention
    this suite follows (per T20260914-412750's own precedent of filing one
    follow-up per concrete swap).

## Test plan

- [x] New skill renders correctly: `skill_score.py diagnosing-bugs` (99) and markdown lint
- [x] `drive/SKILL.md` Phase 3.5 and Phase 7.0 lines updated and consistent
- [x] Skill-score ratchet, coverage check, `tests/readme_skill_count.bats`, `tests/skill_script_contract.bats`

## Done criteria

- [x] Vendored skill exists at `diagnosing-bugs/SKILL.md:1` (covered by `skill_score.py --check`)
- [x] `grep -n "superpowers:systematic-debugging" drive/SKILL.md` returns nothing (`drive/SKILL.md:377-381`)
- [x] Phase 7.0 audit-block line names the new skill (`drive/SKILL.md:538`)

## Closed (2026-12-11)

- Shipped in the T20261001-334141 implementation PR (claim PR #65): new native skill `diagnosing-bugs/SKILL.md` (redaction, feedback-loop-first, minimise, ranked hypotheses, instrument, fix + regression test, cleanup), ported from `mattpocock/skills` `diagnosing-bugs` (MIT, attributed in the skill body). Scoped as a standalone skill. The upstream `scripts/hitl-loop.template.sh` helper was not vendored; the human-in-the-loop option is described in prose.
- `drive/SKILL.md` Phase 3.5 and the Phase 7.0 audit-block line now name `ccxp-skills:diagnosing-bugs`; `grep -n "superpowers:systematic-debugging" drive/SKILL.md` returns nothing. `README.md` row and skill count (60), `dev/quality/skill-scores.json` baseline and `dev/quality/script-exemptions.txt` reference entry added; the queue entry removed.
- Design score was 68 on pickup (done criteria unmapped); fixed in this PR to 82.
- Policy: T20261211-286460 (Cloudflare vendored-skill policy) does not apply; native port with attribution, same as `incept` and `tdd`.
- Not exercised: a live `/drive` dry run (manual read-through only).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class (prose skill; the checks were run against it afterwards)
- Verification (`superpowers:verification-before-completion`): partial, checks run before PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): n/a, see PR
