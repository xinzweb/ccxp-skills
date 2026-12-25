---
status: Done
estimation: 1
source: owner request, 2026-12-23
type: feature
description: Two more uses of the local lane, closed questions about pictures and batches of files or one long text
related: T20261223-204860, T20261224-145829
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-21
---

# T20261225-413950: Local lane: closed questions about pictures, and batches

> Design approved in-conversation 2026-12-23 (the owner's request and the job brief).

## TLDR

- **Type**: feature
- Two built-in local-lane kinds: `picture` (yes / no / unclear or a short value) and `batch` (many files or one long text).
- On by default where the lane is set up, one switch and a self-watch each.
- Measured on a set drawn by script: pictures 32 of 33, long log 14 of 14, short notes 7 to 9 of 12.

## Problem

- The owner asked to use the local agent more often, with its work checked by acceptance tests.
- Looking at a picture and reading many files still go to a Claude model: the lane had `lookup` and `extract` only (`agent-pairing/scripts/local-job.py:90`, verified).
- Evidence: `run --kind picture` on the 10.8.0 launcher exits 2, "kind not allowed on the local lane" (`agent-pairing/scripts/local-job.py:753`, verified).

## Context

- The launcher already proves a lane local, guards memory and context, and keeps records and a scorecard card.
- `acceptance.check_quotes` (`agent-pairing/scripts/acceptance.py:291`) is the quote check; `scout.py` had the only self-watch.
- The default model lists `vision` and `thinking` (`/api/tags`, verified).

## Solution

- `agent-pairing/scripts/local_direct.py`: files, splitting, requests and reply checks; no I/O to Ollama.
- `local-job.py`: one `/api/chat` request per piece after the same proof, record, slot and load; no session, so the model has no tool.
- The switch and self-watch of `scout.py` moved into `local-job.py` and are shared.
- Alternatives rejected:
  - a headless session per piece with `Read`: more overhead, and nothing proves the model read the piece;
  - Ollama's `format`: broken JSON in the trial (`agent-pairing/local-lane-trial.md`);
  - two kinds in the config's `kinds` map: a config with its own `kinds` would lose them.

## Root cause

- Not a fault: the two uses were never built (lane added by T20261223-166071).

## Repo file references

| File | What |
|---|---|
| `agent-pairing/scripts/local-job.py` | the kinds, switches, self-watch |
| `agent-pairing/scripts/local_direct.py` | new |
| `agent-pairing/scripts/scout.py` | uses the shared switch |
| `tests/local_job.bats`, `tests/local_stub_ollama.py` | tests |
| `agent-pairing/evals/local-lane/trial.py` | labelled set and scoring |

## Test plan

- [x] `bats tests/local_job.bats tests/scout.bats tests/acceptance.bats tests/hud_local.bats` with stdin closed: all pass
- [x] Trial on the real model (`agent-pairing/local-lane-trial.md`)
- [x] One real job of each kind with acceptance checks: both passed, both `good` on the scorecard

## Done criteria

- [x] `picture` answers closed questions with a local vision model: `tests/local_job.bats` "picture: every question for every picture"
- [x] `batch` splits, joins, checks quotes, prints one summary line: "batch: many files and a long text", "batch: a quote not in its file"
- [x] Acceptance checks and scorecard: "batch: acceptance checks run on the joined result"
- [x] On by default where set up, one off switch: "pictures and batches are on where the lane is set up"
- [x] Self-watch: "self-watch: 3 redone of the last 20 judged switches a kind off"
- [x] Registry rows and parked removal task: `dev/DEPRECATIONS.md`, T20261225-332829
- [x] Measured trial with the wrong answers named: `agent-pairing/local-lane-trial.md`

## Closed (2026-12-25)

- Shipped in PR #865: `picture` and `batch` on the local lane, on by default where set up.
- Measured: pictures 32 of 33, long log 14 of 14, short notes 7 to 9 of 12 (`agent-pairing/local-lane-trial.md`). The notes are under 9 of 10; the self-watch is the guard.
- Follow-up: T20261225-332829 (remove the two off switches at a MAJOR).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no. The model's behaviour was measured first; the tests were written after the code, in the same PR.
- Verification (`/check done`): run by hand in Phase 3.6 (tests, lints, real jobs with acceptance checks) and by the `/pr address` gate.
- Diagnosing bugs (`/diagnose`): no. The wrong picture answers were traced by comparing request variants.
- Receiving code review: yes, 7 findings on PR #865, all fixed, no pushback.
