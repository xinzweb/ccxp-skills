---
status: Design
scheduled: 2026-12-14
estimation: 2
type: feature
source: spike T20261207-299714 (dev/docs/2026-12-11-hooks-vs-persona-spike.md)
related: T20261207-299714, E2
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
claimed_session: 89c13ab7
---

# T20261211-203779: Wire the session-brief SessionStart hook and shrink two persona sections

## TLDR

- **Type**: feature
- **Problem**: the persona spends about 1.5 KB on session-start mechanics (one fetch, the alerts due test) that a hook can do with no model tool.
- **Solution**: add a read-only `alerts-due.sh check --peek`, wire `hooks/session-brief-hook.sh` into `hooks.json` (SessionStart `startup|resume`), and shrink the "Repo freshness" and "Slack alerts check" persona sections by at least 600 bytes without touching consent wording.

## Problem

- Verified: `agent-pairing/assets/ccxp-agent.md` is 39022 bytes; "Repo freshness" (line 36) and "Slack alerts check" (line 60) restate the fetch command and the session-start check that a script can run.
- Verified: the prototype `hooks/session-brief-hook.sh:26` calls `alerts-due.sh check`, which writes `last-check` (`alerts-due.sh` `ad-check`, line 77) and so consumes the 5-minute window even when no model reads the line.
- Impact: every persona session pays the bytes on each turn; the hook is not wired, so the spike saving (`dev/docs/2026-12-11-hooks-vs-persona-spike.md`) is unrealised.

## Context

- The spike (T20261207-299714) verdict: adopt freshness, adopt alerts only with a peek mode, keep routines, idle wake, CI failure rule and the resume reconcile.
- `hooks/hooks.json` already has a `startup|resume` SessionStart group (rulebook-hook); the prototype and `tests/session_brief_hook.bats` (4 tests) exist but the hook is unwired.
- Owner constraints: hook text is factual and never grants permission; consent text stays in the persona; the hook must be safe without the persona; the persona runs live in the dispatcher session, so the change needs owner awareness (the PR is the notice; nothing is applied to the live persona until the next refresh).

## Plan

- **Peek**: `alerts-due.sh check --peek` prints what `check` would print (window start, or exit 1 when not due or not duty owner) and writes nothing; `check` is unchanged.
- **Hook**:
  - fetch the cwd repo, and the active repo (`_repos/active.sh resolve`) when it is another path; timeout 15 when a `timeout`/`gtimeout` exists; silent on failure except the one stale-refs fact line.
  - alerts line only when the persona is in use (SessionStart input `agent_type` is `ccxp-agent`, or the profile `settings.json` `agent` is `ccxp-agent`), using `--peek`; the line says an alerts read is due and the window start (a fact).
  - wire in `hooks.json` as its own `startup|resume` group, timeout 20.
- **Persona**:
  - "Repo freshness": drop the session-start fetch and the command line; keep never-touch-the-clone, the before-a-lookup refetch (5 minutes), active repo and lookups rules, and say the session brief reports the start fetch.
  - "Slack alerts check": say the session brief reports when a read is due at session start (then run `check` once to take the window); keep each-turn and each-wake `check`, d115 read-only, one `labrun-rca` job per alert.
  - The carve-out list in the inline paragraph (line 20) keeps `git fetch origin` and `alerts-due.sh`.
  - Update `agent-pairing/repo-freshness.md` and `alerts.md` to match.
- **Alternatives rejected**:
  - Hook runs real `check`: strands the window when no model reads the line (the spike flaw).
  - Drop the per-turn and per-wake `check` from the persona: whether an autopilot wake fires `UserPromptSubmit` is unverified, so that text stays; no `UserPromptSubmit` twin is added (no verified need).
  - Fetch only the cwd repo: loses the active-repo rule the persona states.

## Test plan

- [ ] `bats tests/alerts_due.bats`: `check --peek` prints the window, writes no `last-check`, exits 1 when too soon or not duty owner.
- [ ] `bats tests/session_brief_hook.bats`: freshness line, alerts line only with persona gate, peek leaves the window unconsumed, failed fetch, silent paths, active-repo fetch.
- [ ] Persona size/lint tests and `bats tests/persona_check.bats tests/hooks_json*.bats` (whichever exist) stay green.
- [ ] `wc -c agent-pairing/assets/ccxp-agent.md` is at most 38422; `git diff` shows no change to consent, Authorization, d115 or CI-failure wording.
- [ ] Post-merge, unverified here: an autopilot wake fires `UserPromptSubmit` (kept as persona text until confirmed).

## Done criteria

- [ ] Hook wired and tested: `hooks/hooks.json` entry plus `tests/session_brief_hook.bats`.
- [ ] Persona shrinks by at least 600 bytes, consent text unchanged: size check above and the diff of `agent-pairing/assets/ccxp-agent.md`.
- [ ] `--peek` is read-only: `tests/alerts_due.bats` peek cases.
- [ ] Owner awareness: the PR body states the persona and hook change and that the live persona refreshes via `persona-check.sh`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hooks/session-brief-hook.sh` | 1-37 | prototype to harden and wire |
| `agent-pairing/scripts/alerts-due.sh` | 77-97 | `ad-check`, gains `--peek` |
| `hooks/hooks.json` | 28-38 | SessionStart groups, new entry |
| `agent-pairing/assets/ccxp-agent.md` | 36-62 | the two sections to shrink |
| `agent-pairing/repo-freshness.md`, `agent-pairing/alerts.md` | all | procedure pages to keep in step |

## Root cause

- Not a bug: a planned follow-up of the spike (`dev/docs/2026-12-11-hooks-vs-persona-spike.md`, "Follow-up"); the prototype was left unwired on purpose until a peek mode existed.
