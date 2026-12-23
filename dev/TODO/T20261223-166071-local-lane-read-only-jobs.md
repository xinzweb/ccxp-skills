---
status: In Progress
estimation: 3
source: owner decision 2026-12-23 ("882 本地不算")
description: A launcher for read-only jobs that run entirely on the local Ollama model, usable in every usage mode, with dispatcher instructions and tests
claimed_by: cc1-9f320372:8bf09c1bed8a7a36
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261223-166071: Local lane, read-only jobs on the local model outside the job cap

## TLDR

- **Type**: feature
- **Problem**: in AMBER one job runs at a time and in RED none, although a job on the local model spends no subscription tokens.
- **Solution**: one launcher, `agent-pairing/scripts/local-job.py`, that can only start a fenced, read-only session on a local Ollama model; the usage-mode gate stays as it is.

## Problem

- `agent-pairing/scripts/usage-mode.sh:46` gives AMBER 1 job and RED 0; every dispatch counts against it.
- There is no way to run a job that costs nothing: `agent-pairing/scripts/job-launch.sh` starts `claude --bg` on the subscription only.
- Owner, 2026-12-23, answering "local jobs spend no quota, can they be left out of the count? I suggest yes, read-only jobs first" (本地任务不花额度，能不能不算在里面？我建议可以，但先限只读的任务。): **"882 本地不算"**.

## Context

- A trial on 2026-12-23 (kept outside this repo) ran a whole headless Claude Code session on a local model:
  - a lookup of one fact with file and line, and the same fields from several small files as JSON, passed;
  - long summaries where facts matter failed every time.
- Its first network fence was open: a `(local ip "localhost:*")` rule also let traffic to any address out.
- Volume is small (about 10 jobs a week at most), so the change stays small.

## Solution

- **Owner decision (2026-12-23)**: read-only jobs that run entirely on the local model do not count against the cap and may run beside a Claude job in AMBER and in RED. A job that uses a Claude model still counts; RED stays 0 for those.
- **One launcher, no switch in the gate**:
  - `dop-gate.sh`, `dop-hook.sh` and `job-launch.sh` get no "local" exemption, so no label, flag or title can get a Claude job past them;
  - `local-job.py` never asks the gate, and can only build a local session: nothing of the caller's environment or command line reaches it.
- **Proof of local, all before the start, any failure refuses**:
  - loopback `http` base URL only;
  - the model is in Ollama's `/api/tags`, with no cloud tag and no remote host;
  - a `sandbox-exec` fence that allows one loopback port, checked by a probe before every run (no packet leaves the machine, also when the check fails).
- **Read-only**: tools are Read, Grep and Glob in code (not configurable), confined to `--dir`; own empty config folder and home.
- **Limits** (tightened during the work, after the machine ran short of memory with the model loaded):
  - one local job at a time by default (at most two by config); the next waits; time limit per job;
  - no start under macOS memory pressure, or without the model's size plus a reserve free (20 GB; a loaded model counts as paid for); an unreadable state refuses;
  - the model is loaded with a bounded context (65536) and a short keep-alive (60 s); a model held with a larger context is left alone and the job waits for later.
- **Configuration** (`<profile dir>/ccxp-local.json`): URL, model, timeout, and the allowed kinds with their output check; defaults are the two kinds that passed.
- **Records**: numbers and a title only; the answer goes to a mode-600 result file, never to stdout or a log.
- **Alternatives rejected**:
  - a `local` flag on a ledger row that the gate skips: a Claude job could carry it;
  - a `dop-gate.sh check --local` option: an exemption that the caller asks for is a way around the gate;
  - `ollama launch claude`: it sets up the session itself, and every setting must be per command and visible;
  - an own tool loop over `/api/chat`: Claude Code already has confined Read, Grep and Glob.

## Design approved in-conversation 2026-12-23

The owner's decision above and the job brief set scope and limits; no separate design PR.

## Test plan

- [ ] Unit and CLI (`tests/local_job.bats`, stub Ollama on loopback, stub `claude` and `sandbox-exec`, no model):
  - refusals: a Claude model name, a cloud tag, a remote model, a model not installed, a non-loopback URL, a failed fence check, no fence tool;
  - a caller's `ANTHROPIC_*` variables do not reach the session;
  - RED and AMBER: the gate, the hook and `job-launch.sh` still refuse Claude jobs, also ones labelled local, while the local job runs;
  - one slot by default and two by config; memory, context and keep-alive limits; time limit; output checks; no answer text in stdout or records.
- [ ] macOS: the real fence rules and the probe (`local-job.py fence-check`), also that the probe catches the open rule of the trial.
- [ ] One real run against a real Ollama before the PR (done for a lookup and an extraction before the memory and context limits; those are tested with the stub only, the model being kept unloaded since; the load request follows the Ollama 0.40.2 source).

## Done criteria

- [ ] A local job starts in every mode without asking the gate: `tests/local_job.bats`.
- [ ] A job that is not provably local is refused: `tests/local_job.bats`.
- [ ] RED still refuses Claude jobs: `tests/local_job.bats`.
- [ ] Dispatcher instructions: `agent-pairing/local-lane.md` and one pointer in `agent-pairing/assets/ccxp-agent.md`.

## Root cause

- Not a bug; no root cause to trace.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `agent-pairing/scripts/dop-gate.sh` | `58-86` | the cap; unchanged |
| `hooks/dop-hook.sh` | `9-22` | refuses numbered Agent dispatches; unchanged |
| `agent-pairing/scripts/usage-mode.sh` | `46` | mode to number of jobs |
| `agent-pairing/assets/ccxp-agent.md` | `92-95` | dispatcher's usage-mode rules |
