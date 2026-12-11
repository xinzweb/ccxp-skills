---
status: In Progress
estimation: 1
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Design doc for `/customer-support run`, scored by design-score
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-267410: customer-support run: design doc (sub-task 1 of T20261020-131330)

## Problem

- First deliverable of T20261020-131330: a design doc at `dev/docs/customer-support-run-design.md`, built from `repo-conventions/templates/design-doc.md` and the parent's `## Decisions (2026-10-28)` section.
- Docs only: no edits to `customer-support/scripts/*.sh` or `SKILL.md`.
- Must cover: inversion of control (alternatives rejected), consent checkpoints, gate preservation, background-job contract, state derived from durable facts, and the P2/P3 reconciliation (v1 has no ETA/stall comments, so it does not depend on the open owner questions Q1/Q2/Q6/Q11 of T20261211-147747).
- Done: the doc clears `design-score` (>= 70), sanitized (no real customer or issue names), and the sub-task files below point at it.
