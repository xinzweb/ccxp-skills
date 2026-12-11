---
name: diagnosing-bugs
description: Use when implementation gets stuck (a test will not go green after 2 attempts, a pipeline fails unexplained, you are trying things instead of forming hypotheses), or when the user asks to diagnose or debug something broken, failing, or slow
argument-hint: show
---

# Diagnosing Bugs

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

A feedback-loop-first discipline for hard bugs and performance regressions.
Skip a phase only with a stated reason.

Ported into this suite's own prose from Matt Pocock's `diagnosing-bugs` skill
(`mattpocock/skills`, MIT licensed, copyright Matt Pocock) so `/drive` has no
runtime dependency on the `superpowers` plugin for this gate.

## Argument

`show` (default): print this discipline. Reference skill, no other verbs.

## Conventions

When exploring, read the project's glossary (`glossary.md` or `GLOSSARY.md`,
when present) and the design notes of the area you touch.

### Redact

Every command, output and captured artifact you show must have secrets
replaced with `<REDACTED>` first. Build loops against environment variables so
the credential stays in the environment, not in what you show. Captured
artifacts carry auth headers: quote only the lines that carry the signal. If
redacted output is not enough to diagnose, say so and ask the user.

### Phase 1: Build a feedback loop

**This is the skill.** A tight pass/fail signal that goes red on this bug lets
bisection, hypothesis-testing and instrumentation do their work; without one,
staring at code will not save you. Spend disproportionate effort here.

Ways to build one, roughly in order:

1. Failing test at whatever seam reaches the bug (unit, integration, e2e).
2. Curl or HTTP script against a running dev server.
3. CLI invocation with a fixture input, diffed against a known-good snapshot.
4. Headless browser script asserting on DOM, console or network.
5. Replay a captured trace (request, payload, event log) through the code path in isolation.
6. Throwaway harness: a minimal subset of the system with mocked dependencies.
7. Property or fuzz loop: 1000 random inputs for "sometimes wrong output".
8. Bisection harness: automate "boot at state X, check" so `git bisect run` works.
9. Differential loop: same input through old and new version (or two configs), diff the outputs.
10. Human-in-the-loop script, last resort: a human clicks, a script structures and captures what they report.

**Tighten the loop** once you have one: faster (cache setup, narrow scope),
sharper (assert the specific symptom, not "didn't crash"), more deterministic
(pin time, seed RNG, isolate filesystem, freeze network). A 2-second
deterministic loop beats a 30-second flaky one.

**Non-deterministic bugs**: aim for a higher reproduction rate, not a clean
repro. Loop the trigger 100 times, parallelise, add stress, narrow timing
windows. A 50% flake is debuggable; 1% is not.

**Cannot build a loop**: stop and say so. List what you tried and ask for
access to a reproducing environment, a redacted captured artifact, or
permission for temporary production instrumentation. Do not hypothesise
without a loop.

**Phase 1 is done** when you can name one command you have already run at
least once (invocation and redacted output shown) that is:

- **Red-capable**: drives the real bug path and asserts the user's exact symptom, so it can go green once fixed. "Runs without erroring" does not count.
- **Deterministic**: same verdict every run (or a pinned, high reproduction rate).
- **Fast**: seconds, not minutes.
- **Agent-runnable**: usable unattended.

Reading code to build a theory before this command exists is the exact
failure this skill prevents. No red-capable command, no Phase 2.

### Phase 2: Reproduce and minimise

Run the loop and watch it go red. Confirm it shows the failure the user
described (a different nearby failure means the wrong fix), that it repeats,
and capture the exact symptom so Phase 5 can verify against it.

Then **minimise**: cut inputs, callers, config, data and steps one at a time,
re-running after each cut, keeping only what is load-bearing. Done when
removing any remaining element turns the loop green. A minimal repro shrinks
the hypothesis space and becomes the regression test. Do not proceed until
reproduced and minimised.

### Phase 3: Hypothesise

Write 3 to 5 ranked, falsifiable hypotheses before testing any of them; one
hypothesis anchors on the first plausible idea. Format: "If X is the cause,
then changing Y will make the bug disappear (or Z will make it worse)." A
hypothesis with no prediction is a vibe: sharpen or discard it.

Show the ranked list to the user before testing when one is present (they
often re-rank instantly); do not block on it when unattended.

### Phase 4: Instrument

Each probe maps to one prediction from Phase 3; change one variable at a time.

1. Debugger or REPL inspection when available: one breakpoint beats ten logs.
2. Targeted logs at the boundaries that distinguish hypotheses; never "log everything and grep".
3. Tag every debug log with a unique prefix such as `[DEBUG-a4f2]` so cleanup is one grep.

**Performance regressions**: logs are usually wrong. Establish a baseline
measurement (timing harness, profiler, query plan), then bisect. Measure
first, fix second.

### Phase 5: Fix and regression test

Write the regression test before the fix, but only at a **correct seam**: one
where the test exercises the real bug pattern as it occurs at the call site
(see `tdd` for seams). A shallow seam that cannot replicate the triggering
chain gives false confidence. If no correct seam exists, that is itself a
finding: note it, because the architecture prevents locking the bug down.

With a correct seam:

1. Turn the minimised repro into a failing test.
2. Watch it fail; if you forced the red by mutating code or a fixture, diff against a pristine copy to prove the mutation landed.
3. Apply the fix and watch it pass.
4. Re-run the Phase 1 loop against the original, un-minimised scenario.

### Phase 6: Cleanup

Required before declaring done:

- The original repro no longer reproduces (Phase 1 loop re-run).
- The regression test passes, or the absence of a seam is documented.
- All `[DEBUG-...]` instrumentation is removed (grep the prefix).
- Throwaway prototypes are deleted or moved to a clearly marked debug location.
- The hypothesis that proved correct is stated in the commit or PR message.

## Important Notes

- `/drive` Phase 3.5 invokes this soft: when the smell appears, not on every test failure.
- Scripts under `scripts/` still require a BATS case (`dev/guidelines.md`).
