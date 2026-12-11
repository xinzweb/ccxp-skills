---
status: Done
estimation: 1
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Design doc for `/customer-support run`, scored by design-score
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-267410: customer-support run: design doc (sub-task 1 of T20261020-131330)

## TLDR

- **Type**: feature (docs-only deliverable: the design doc for `/customer-support run`).
- **Problem**: the parent T20261020-131330 has decisions but no scored design doc, and its implementation steps must not start before one exists.
- **Solution**: land `dev/docs/customer-support-run-design.md` built from `repo-conventions/templates/design-doc.md`, plus back-links from the sub-task files.

## Problem

- Parent task text says the first deliverable is a design doc that clears `design-score`; none exists (`ls dev/docs` shows no run design).
- Implementation sub-tasks T20261211-242009, -367967, -136729, -272094 need one reference for gates, consent and the background-job contract.
- Hard constraints from the parent: `accept` never automated, `deliver` evidence-gated (`customer-support/scripts/deliver_gate.sh`), all label writes via `customer-support/scripts/transition.sh`.

## Context

- Verified: gates are sourced before any label write at `customer-support/scripts/transition.sh:38-41`; the tracking comment leak is at `transition.sh:72-89`.
- Verified: customer-support tests live in `tests/customer_support_*.bats` (10 files), the pattern new tests follow.
- The parent's `## Decisions (2026-10-28)` section is the source; this task restructures it, it makes no new product decision.
- The sibling owner-decision task T20261211-147747 (Q1, Q2, Q6, Q11) concerns P2 reporting; v1 `run` excludes ETA and stall comments, so it is not blocked by them.

## Solution

- Write `dev/docs/customer-support-run-design.md` with the TLDR, Problem, Context, Solution (alternatives rejected), Test plan and Done criteria sections.
- Cover: stateless loop, durable-fact state, consent checkpoints, gate preservation, background-job contract, P2/P3 reconciliation, edge cases.
- Alternatives rejected (full list in the doc): new skill, replacing the 13 verbs, naming it `drive`, posting the task-tracking comment, in-`run` ETA scheduling.
- Add a `Design: dev/docs/customer-support-run-design.md` line to sub-tasks 2-5 so each links the doc.

## Test plan

- [x] Docs lint: `bash _docs/lint-docs.sh dev/docs/customer-support-run-design.md` reports 0 errors.
- [x] `design-score` on this task file is >= 70 (the doc is a design reference, not a task file, so it has no frontmatter to score).
- [x] Task frontmatter lint (`repo-conventions/scripts/lint_tasks.py --all .`) shows no new violation.

## Done criteria

- [x] Design doc exists at `dev/docs/customer-support-run-design.md` and this task file clears the gate: `design-score/scripts/score.sh <this file>` >= 70.
- [x] Sub-tasks 2-5 link the doc: `grep -l customer-support-run-design.md dev/TODO/T20261211-*-customer-support-run-*.md` lists four files.
- [x] No code touched: `git diff --name-only origin/main` shows only `dev/**` files.

## Closed (2026-12-11)

- Shipped in **PR #113**: `dev/docs/customer-support-run-design.md` plus back-links in sub-tasks 2-5; task file design-score 81.
- All done criteria met; docs-only, no code touched.
- Follow-ups: none new; next in the chain is T20261211-242009 (planner + transition flags).

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, docs-class
- Verification (`superpowers:verification-before-completion`): yes, Phase 3.6 gates (lint, design-score)
- Systematic debugging (`superpowers:systematic-debugging`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, no findings
