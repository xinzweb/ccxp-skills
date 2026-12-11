---
name: tdd
description: Use when implementing code-class changes or fixing a bug test-first, when the user mentions red-green-refactor, or when /drive Phase 3.0 gates a code-class task
argument-hint: "[task-id | feature or bug to build test-first]"
---

# TDD

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

The red → green loop, plus the rules that make it produce tests worth
keeping: what a good test is, where tests go, the anti-patterns. Apply every
section on every cycle: consult them before and during the loop, not after.

Ported into this suite's own prose from Matt Pocock's `tdd` skill
(`mattpocock/skills`, MIT licensed, copyright Matt Pocock) so `/drive` has no
runtime dependency on the `superpowers` plugin for this gate.

## Argument

`show` (default): print these conventions. Reference skill, no other verbs.

## Conventions

### What a good test is

Tests verify behavior through public interfaces, not implementation details.
Code can change entirely; tests should not. A good test reads like a
specification ("user can check out with a valid cart") and survives refactors
because it ignores internal structure. Match test names and interface
vocabulary to the project's glossary (`glossary.md` or `GLOSSARY.md`, when
present) and respect the design notes of the area you touch.

### Seams: where tests go

A **seam** is the public boundary you test at: the interface where behavior
is observable without reaching inside. Tests live at seams, never against
internals.

- Before writing any test, write down the seams under test, each with one
  line on what it catches and what it misses.
- Interactive: confirm the seams with the user. Unattended (`/drive` under
  `/autopilot`): the task's design is the confirmation; record the seams in
  the task file or PR body.
- No test is written at an unagreed seam. You cannot test everything; agreeing
  seams up front puts effort on critical paths and complex logic, not every
  edge case.

### Anti-patterns

- **Implementation-coupled**: mocks internal collaborators, tests private
  methods, or verifies through a side channel (querying the database instead
  of the interface). Tell: the test breaks on a refactor that changes no
  behavior.
- **Tautological**: the assertion recomputes the expected value the way the
  code does (`expect(add(a, b)).toBe(a + b)`), so it passes by construction.
  Expected values come from an independent source: a literal, a worked
  example, the spec.
- **Horizontal slicing**: all tests first, then all implementation. Bulk tests
  verify imagined behavior and commit to a structure before you understand the
  implementation. Work in **vertical slices**: one test, one implementation,
  repeat; each test is a tracer bullet that responds to what the last cycle
  taught you.

### Rules of the loop

- **Red before green.** Write the failing test first, watch it fail for the
  expected reason, then write only enough code to pass it. No speculative
  features.
- **One slice at a time.** One seam, one test, one minimal implementation per
  cycle.
- **Refactor only on green**, under passing tests, after the slice's red →
  green cycle; never mix a refactor into the cycle that makes a test pass.
- **Verify before claiming done**: run the full relevant suite and read the
  output before saying a slice is finished.

## Important Notes

- Docs-class changes skip this skill (`/drive` Phase 3.0); code-class changes need it before step 1.
- Scripts under `scripts/` still require a BATS case (`dev/guidelines.md`).
