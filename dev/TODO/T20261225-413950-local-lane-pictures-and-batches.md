---
status: In Progress
estimation: 1
source: owner request, 2026-12-23
type: feature
description: Two more uses of the local lane, closed questions about pictures and batches of files or one long text
related: T20261223-204860, T20261224-145829
claimed_by: cc1-9f320372:34c8fff8ee3ef36f
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261225-413950: Local lane: closed questions about pictures, and batches

## Problem

- **Type**: feature
- The owner asked to use the local agent more often, with its work checked by acceptance tests.
- Two uses still go to a Claude model: looking at a picture to answer a closed question, and reading many files or one long text for the same fields.
- Done: both run on the local lane, are on by default where set up with one off switch each, pass the acceptance checks and the scorecard, and have a measured trial that names the wrong answers.

## Scope

- [ ] `picture`: yes / no / unclear or a short value per picture and question, by a local model with "vision"
- [ ] `batch`: one call for many files or one long text, split to fit the context, JSON joined, quotes checked, one summary line
- [ ] Off switch, self-watch, `dev/DEPRECATIONS.md` row and a parked removal task
- [ ] Trial on pictures and files drawn by script, numbers written down
