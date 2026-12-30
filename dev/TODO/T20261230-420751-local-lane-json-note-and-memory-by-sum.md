---
status: In Progress
estimation: 3
source: owner request, 2026-12-30, first batch of a review of ccxp ("535 做"), point 5
description: Local lane keeps a right answer with text around its JSON, and judges memory by the sum with a guard during a run
type: bug
related: T20261227-136118, T20261226-246737
claimed_by: cc1-9f320372:74683ad3ecdba1e3
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261230-420751: Local lane: keep a right answer, judge memory by the sum

## TLDR

- **Type**: bug
- **Problem**: the local lane can lose a right answer, and `room` refuses a job that fits
- **Solution**: take the one JSON value out of an `extract` or `batch` reply and say so; judge memory by the sum, with a guard that ends only our own run

## Problem

- A right answer was thrown away: an `extract` run got a complete JSON array of 31 items with one sentence before it and failed as `check-not-json` (2026-12-27, the job record)
  - Mended for `extract` the same day (`ead9a8f3`, released in v10.12.0): the current code reads that stored answer
  - Still open: the report does not say text was dropped, `picture` and `batch` replies still fail on a sentence, and JSON inside a quoted string was taken as the answer
- `room <GB>` refused as soon as one other program held more than 8 GB (`c980700d`, `heavy_programs`), also when the sum plainly fits
- Owner's rule, 2026-12-30: 「我这里的原则是，你要注意内存的使用。不要用超了。」 (watch the memory use, never overrun it)
- A session job (`lookup`, `extract`) had no look at the memory while it ran; a picture or batch run read the pressure level only

## Context

- `room` is the gate standing rule 7 asks before any program over 8 GB; `run` has its own gate, `check_memory` (`7288f946`)
- On the owner's Mac a lima virtual machine runs beside the lane; its configured size is in its `lima.yaml`
- Design approved in the owner's job order of 2026-12-30 (no design PR)

## Root cause

- `ead9a8f3` put the extraction into `local-job.py` only; `local_direct.json_of` (`d1d353f1`) kept its fence-only reading
- `c980700d` made "one heavy program at a time" a rule of size per program, not of the sum: deliberate then, after a swap incident, and too strict beside a virtual machine

## Solution

- `local_direct.json_body` serves `extract` and `batch`; a summary word `dropped_text_around_json=n`; JSON inside a string is refused
  - `picture` stays bare JSON: a yes or no has no quote check, and words around it may take it back (independent review of PR 926)
  - A `batch` empty list taken out of words leaves the piece unread
- The sum: need + `reserve_gb` + what virtual machines may still grow by (configured size less held)
  - A size that cannot be read counts as half the Mac; two big local models (over 8 GB) stay refused
- A guard during every `run`: pressure above normal, under half the reserve free, or no reading ends our own session or batch with exit 9; off with `memory_guard: false`
- Alternatives rejected:
  - Refuse beside a machine of unknown size: it would refuse every job beside Docker Desktop, the fault being mended
  - Ignore virtual machines and let the reserve cover them: a 32 GB machine holding 2 GB may still take 30 GB
  - Take the first of two JSON values: a guess

## Test plan

- [x] `tests/local_job.bats` under Python 3.14 and 3.9: 96 of 96 each; the new tests seen failing first
- [x] `tests/{local_code,job_route,first_pass,scout,hud_local}.bats` green
- [x] Real runs on one Mac: `room 20` exit 0, one small `extract` done

## Done criteria

- [x] A sentence or fence around one JSON value is dropped, judged and named: `tests/local_job.bats` "text around the one JSON value", "a reply with a sentence before its JSON", "words around an empty list"
- [x] Quoted, cut-off and double values still fail: `tests/local_job.bats` "JSON that stands inside a string", "two values or broken JSON"
- [x] `room` goes by the sum beside a big virtual machine: `tests/local_job.bats` "a big virtual machine that already holds its memory"
- [x] Two big local models stay refused, and so does a reading that cannot be had: `tests/local_job.bats` "two big local models never", "a reading that cannot be had"
- [x] The same rule in `run`: `tests/local_job.bats` "run: the same rule"
- [x] Memory tight half way ends only our own run, finished pieces kept: `tests/local_job.bats` "guard: memory", "guard: a model", "guard: free memory"

## Repo file references

| File | Change |
|---|---|
| `agent-pairing/scripts/local-job.py` | `check_memory`, `room`, `read_programs`, `machine_growth`, `run_session` guard, `MemoryWatch` |
| `agent-pairing/scripts/local_direct.py` | `json_body`, `in_a_string`, the dropped-text word |
| `agent-pairing/local-lane.md` | the rule, the guard, the switch |
| `tests/local_job.bats`, `tests/local_code.bats`, `tests/local_stub_ollama.py` | tests and stubs |
