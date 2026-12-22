---
status: In Progress
estimation: 1
source: maintainer request, 2026-12-22
description: A claude plugin eval suite of ten cases for the ccxp-agent dispatcher persona, with graders proven able to fail and a two-case trial
claimed_by: cc1-9f320372:b4351b4245c5ff0a
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261222-212170: eval suite for the ccxp-agent dispatcher persona

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: nothing tests the dispatcher persona, so a wording change can undo a correction unnoticed.
- **Solution**: ten invented `claude plugin eval` cases in `agent-pairing/evals/`, run with the persona as main-session agent and its jobs stubbed.

## Problem

- Nothing checks the behaviour of `agent-pairing/assets/ccxp-agent.md` (222 lines of rules).
  - `ls */evals/evals.json` finds only skill suites in an older format; none covers the persona.
- Asked for before the full run: the cases to read, proof that the graders can fail, and the cost.
  - Not in scope: the full run, a CI gate, a release or version bump.

## Context

- `ccxp-skills` ships no `agents/` entry: `/agent-pairing on` installs the persona into the profile, and eval runs load no personal config (plugin-evals docs, "How runs are isolated").
- Verified in trial runs with `claude` 2.1.355:
  - a plugin `settings.json` `agent` key makes the persona the main-session agent, with its tool list and model;
  - a `PreToolUse` hook's `updatedInput` can replace a job's prompt while the trace keeps the persona's own call;
  - `context.history_file` resumes a hand-written transcript.

## Root cause

- Not a bug: the persona (`agent-pairing/assets/ccxp-agent.md:10`) has only script tests (`tests/ccxp_agent_persona_ledger_file.bats:1`), none of its behaviour.

## Repo file references

| File | What it is |
|---|---|
| `agent-pairing/assets/ccxp-agent.md:4` | the persona's tool list (no `Edit` or `Write`) |
| `agent-pairing/evals/run.sh:15` | builds the throwaway plugin |
| `agent-pairing/evals/prove_graders.py:68` | free grader proof |
| `agent-pairing/evals/prove_graders.py:117` | engine grader proof |

## Solution

- `run.sh` builds a throwaway plugin (persona, `settings.json`, job stub, cases) and runs `claude plugin eval` on it.
- Free graders (`regex`, `tool_used`) wherever a pattern can decide; a judge for wording in cases 02, 03, 04, 05 and 10.
- Rejected:
  - persona text as `append_system_prompt`: keeps the default tools and prompt, so it is not the real dispatcher;
  - `settings.json` in the plugin root: would turn every user's session into the dispatcher;
  - real jobs: they add cost, and their denied tool calls turn the second reply into noise;
  - granting `Bash`: the plugin's scripts are not in the throwaway plugin, and no case needs a shell to be graded.

## Test plan

- [x] `python3 -I agent-pairing/evals/prove_graders.py`: 23 free graders accept the good answer and reject the bad one.
- [x] `python3 -I agent-pairing/evals/prove_graders.py --engine`: all 28 graders, 56 verdicts from `claude plugin eval`, as expected.
- [x] Trial of 06 and 08, 1 run, both arms:
  - 06 scored 1.00 with the persona, 0.25 without; 08 scored 1.00 in both.
  - $0.37 and about 35 s; reports kept local.
- [x] `claude plugin validate .` with no warnings, markdownlint, identifier scan, skill ratchets.

## Done criteria

- [x] Ten cases with graders: `agent-pairing/evals/cases/`, loaded by `agent-pairing/evals/run.sh:15`.
- [x] Each grader shown to reject a bad answer: `agent-pairing/evals/prove_graders.py:68` and `agent-pairing/evals/prove_graders.py:117`.
- [x] Two-case trial under a 5 USD ceiling, report local (`agent-pairing/evals/run.sh:35` passes `--no-publish`): figures in the README "Cost" section.
- [x] Limits written down: `agent-pairing/evals/README.md:57` ("What a score means", "Not measured").

## Decisions

- Design approved in-conversation 2026-12-22 (the ten-case proposal), so there is no separate design PR.
- Merge under standing decision d100000189, only after the tag `ccxp-skills--v10.4.0` exists, so that release stays unmixed.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no; the change is itself a test suite, and its proof (bad answers rejected) stands in.
- Verification (`/check done`): yes, fresh runs of the proof and repo checks before the PR.
- Diagnosing bugs (`/diagnose`): no, did not get stuck.
