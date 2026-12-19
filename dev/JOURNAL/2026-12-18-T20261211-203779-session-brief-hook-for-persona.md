---
status: Done
scheduled: 2026-12-14
estimation: 2
type: feature
source: spike T20261207-299714 (dev/docs/2026-12-11-hooks-vs-persona-spike.md)
related: T20261207-299714, E2
claimed_by:
claimed_role:
claimed_session:
---

# T20261211-203779: Wire the session-brief SessionStart hook and shrink two persona sections

## TLDR

- **Type**: feature
- **Problem**: the persona spends about 1.5 KB on session-start mechanics (one fetch, the alerts due test) that a hook can do with no model tool.
- **Solution**: add a read-only `alerts-due.sh check --peek`, wire `hooks/session-brief-hook.sh` into `hooks.json` (SessionStart `startup|resume`), and shrink the "Repo freshness" and "Slack alerts check" persona sections by at least 600 bytes without touching consent wording.

## Problem

- Verified: `agent-pairing/assets/ccxp-agent.md` is 39022 bytes; "Repo freshness" (line 36) and "Slack alerts check" (line 60) restate the fetch command and the session-start check that a script can run.
- Verified: the prototype `hooks/session-brief-hook.sh:25` calls `alerts-due.sh check`, which writes `last-check` (`alerts-due.sh` `ad-check`, line 83) and so consumes the 5-minute window even when no model reads the line.
- Impact: every persona session pays the bytes on each turn; the hook is not wired, so the spike saving (`dev/docs/2026-12-11-hooks-vs-persona-spike.md`) is unrealised.

## Context

- The spike (T20261207-299714) verdict: adopt freshness, adopt alerts only with a peek mode, keep routines, idle wake, CI failure rule and the resume reconcile.
- `hooks/hooks.json` already has a `startup|resume` SessionStart group (rulebook-hook); the prototype and `tests/session_brief_hook.bats` (4 tests) exist but the hook is unwired.
- Owner constraints: hook text is factual and never grants permission; consent text stays in the persona; the hook must be safe without the persona; the persona runs live in the dispatcher session, so the change needs owner awareness (the PR is the notice; nothing is applied to the live persona until the next refresh).

## Plan

- **Peek**: `alerts-due.sh check --peek` prints what `check` would print (window start, or exit 1 when not due or not duty owner) and writes nothing; `check` is unchanged.
- **Hook**:
  - fetch the cwd repo, and the active repo (`_repos/active.sh resolve`) when it is another path; timeout 15 when a `timeout`/`gtimeout` exists; silent on failure except the one stale-refs fact line.
  - alerts line only when the persona is in use (profile `settings.json` `.agent == ccxp-agent`, the pattern of `hooks/persona-check.sh:45` and `hooks/terms-hook.sh:29`), using `--peek`. the line says an alerts read is due and the window start (a fact).
  - two modes so a slow fetch cannot lose the alerts line (one JSON object is printed at the end, a timeout kill loses it all): `session-brief-hook.sh alerts` and `session-brief-hook.sh freshness`, wired as two `startup|resume` entries in `hooks.json` (alerts timeout 5, freshness timeout 20); one elapsed-time deadline (12 s) shared by the cwd and active-repo fetches: each fetch gets `timeout <remaining>` when a timeout tool exists, and the active-repo fetch is skipped once the deadline has passed; without a timeout tool the hook's own 20 s limit bounds it, and the facts are printed only after the fetches finish (a kill loses only the freshness line, never the alerts line, which is its own hook).
  - the alerts fact names no relative path: it says a read is due and the window start; `agent-pairing/alerts.md` is named in the persona, not the hook.
  - accepted: the hook ships in the same plugin as the persona and the persona refreshes from the same plugin version, so the hook loads whenever the shrunk persona is installed.
  - harden for bash 3.2 (stock macOS): the empty `tmo=()` array expands as `${tmo[@]+"${tmo[@]}"}` under `set -u` (verified failing as written at `hooks/session-brief-hook.sh:19`, which would inject a false "fetch failed" fact).
  - the freshness fetch is not persona-gated on purpose: it is read-only (writes only inside `.git`) and safe for every plugin user; only the alerts line is gated.
- **Persona**:
  - Measured: the two sections are 1609 bytes (lines 36-44 and 60-63); the draft saves about 600 to 625 bytes, so it is re-measured with `wc -c` after the edit and trimmed until the persona is at most 38422.
  - "Repo freshness": drop the session-start fetch command, the never-prune rule and the quick-lookups bullet (all kept in `agent-pairing/repo-freshness.md`, which the persona points at); keep never-touch-the-clone, the before-a-lookup refetch (5 minutes) and the active-repo rule (via `_repos/active.sh resolve`).
  - "Slack alerts check": drop the window/`plan`/`done`/`record` parenthetical (kept in `alerts.md`); when the session brief says a read is due the persona runs `check` once (it records the window, so the first turn's `check` is not a second read), and on each turn and wake `check` runs; keep d115 read-only and one `labrun-rca` job per alert.
  - The carve-out list in the inline paragraph (line 20) keeps `git fetch origin` and `alerts-due.sh`.
  - Update `agent-pairing/repo-freshness.md` and `alerts.md` to match.
- **Alternatives rejected**:
  - Hook runs real `check`: strands the window when no model reads the line (the spike flaw).
  - Drop the per-turn and per-wake `check` from the persona: whether an autopilot wake fires `UserPromptSubmit` is unverified, so that text stays; no `UserPromptSubmit` twin is added (no verified need).
  - Fetch only the cwd repo: loses the active-repo rule the persona states.

## Test plan

- [x] `bats tests/alerts_due.bats`: `check --peek` prints the window, writes no `last-check`, exits 1 when too soon or not duty owner.
- [x] `bats tests/session_brief_hook.bats`: freshness line, alerts line only with persona gate, peek leaves the window unconsumed, failed fetch, silent paths, active-repo fetch.
- [x] Persona size/lint tests and `bats tests/persona_check.bats tests/hooks_json*.bats` (whichever exist) stay green.
- [x] `wc -c agent-pairing/assets/ccxp-agent.md` is at most 38422 (re-measured after the edit); `git diff` shows no change to consent, Authorization, d115 or CI-failure wording.
- [ ] Post-merge, unverified here: an autopilot wake fires `UserPromptSubmit` (kept as persona text until confirmed).

## Done criteria

- [x] Hook wired and tested: `hooks/hooks.json` entry plus `tests/session_brief_hook.bats`.
- [x] Persona shrinks by at least 600 bytes, consent text unchanged: size check above and the diff of `agent-pairing/assets/ccxp-agent.md`.
- [x] `--peek` is read-only: `tests/alerts_due.bats` peek cases.
- [x] Owner awareness: the PR body states the persona and hook change and that the live persona refreshes via `persona-check.sh`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hooks/session-brief-hook.sh` | 1-35 | prototype to harden and wire |
| `agent-pairing/scripts/alerts-due.sh` | 73-93 | `ad-check` (window written at 83), gains `--peek` |
| `hooks/hooks.json` | 3-56 | SessionStart groups, new entry |
| `agent-pairing/assets/ccxp-agent.md` | 36-62 | the two sections to shrink |
| `agent-pairing/repo-freshness.md`, `agent-pairing/alerts.md` | all | procedure pages to keep in step (`repo-freshness.md:18` says `repos.sh active`, must become `_repos/active.sh resolve`) |
| `hooks/persona-check.sh` | 45 | refreshes the live persona from the bundled file (owner-awareness path) |

## Root cause

- Not a bug: a planned follow-up of the spike (`dev/docs/2026-12-11-hooks-vs-persona-spike.md`, "Follow-up"); the prototype was left unwired on purpose until a peek mode existed.

## Closed (2026-12-18)

- Shipped in **PR #681** (design in #680, claim in #679): `alerts-due.sh check --peek`, `hooks/session-brief-hook.sh` (modes `alerts` and `freshness`) wired as two `startup|resume` entries in `hooks/hooks.json`, persona 39022 to 38414 bytes (608 saved), `repo-freshness.md` and `alerts.md` updated, pinned tests in `agent_pairing.bats` and `bus_hooks.bats` adjusted.
- Met: tests `tests/session_brief_hook.bats`, `tests/alerts_due.bats` (peek cases), persona size test; all CI checks green on #681.
- External/unverified: whether an autopilot wake fires `UserPromptSubmit` (the per-wake `check` stays in the persona); the live persona refreshes through `hooks/persona-check.sh` after the plugin update.
- Quality probe: no regression (shellcheck warnings 2 to 1 after fixing three pre-existing warnings in `alerts-due.sh`).
- Follow-ups filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0 code-class; tests written red first
- Verification (`ccxp-skills:verification-before-completion`): yes, via the pre-merge gate and independent reviews on #679, #680, #681
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no, findings answered inline (design revised 3 times; implementation review pushbacks recorded on #681)
