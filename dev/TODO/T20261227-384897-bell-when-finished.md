---
status: In Progress
estimation: 3
source: owner request, conversation, 2026-12-27
description: ccxp rings the terminal bell when an answer or a job is finished, twice when the owner must decide
type: feature
claimed_by: cc1-9f320372:706aac053d176a57
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-21
---

# T20261227-384897: Bell when finished

## TLDR

- **Type**: feature
- **Problem**: nothing tells the owner that an answer, a job or a question is waiting while he looks elsewhere.
- **Solution**: command hooks return `terminalSequence` BEL: one when something long or a background job is finished, two when he must decide, none for a quick answer or an empty wake.

## Problem

- Owner, 2026-12-27: "also, for ccxp response, can you generate a bell sound in the claude code to notify me? I am not sure whether we should integrate with the macos notification, thoughts?" To the proposal below: "bell".
- The built-in `terminal_bell` channel rings about 60 s after an answer and not while a background agent runs (hooks documentation, `idle_prompt`): no use for a dispatcher session.
- A hook has no terminal; it can only return `terminalSequence` (verified: hooks documentation, "Emit terminal notifications").

## Context

- He sits at a laptop, through mosh and tmux (`bell-action any`) or a local iTerm2.
- Facts verified in a real Claude Code 2.1.358 session before the code:
  - `UserPromptSubmit` also fires for a finished background command or agent (prompt `<task-notification>` with `<status>`), for a scheduled wake (the raw prompt) and for a message typed mid-turn (same `prompt_id`).
  - `AskUserQuestion` and permission prompts send the `permission_prompt` notification after about 6 s.
  - Hooks of a `-p` run see `CLAUDE_CODE_SESSION_ATTENDED=0`; those of a `claude --bg` job see `CLAUDE_JOB_DIR`.

## Solution

- `hooks/bell.sh` with the rule in `hooks/bell.jq`, wired after the present hooks in `hooks/hooks.json`:
  - `start` on `UserPromptSubmit` notes when and why the turn began (owner, job, wake);
  - `ring` and `again` on `Stop` and `Notification`: two entries, so the second bell leaves 0.4 s later.
- Must decide at `Stop`: a question to him near the end of the last message (the ledger tail left out), or a new `Next:` item or waiting thread. When unsure, one bell.
- Rejected:
  - `"\u0007\u0007"` in one string: mosh sends one bell per frame, so it is heard as one.
  - A macOS notification: it would show on the machine that runs Claude Code, not on his laptop.
  - The built-in `terminal_bell`: late, and silent while a background agent runs.
  - Asking the model to mark its questions: costs persona bytes and can be forgotten.

## Root cause

No defect: nothing ever rang. `git log -S terminalSequence` on `origin/main` (`faa7648f`) finds no hook that returns it, and `hooks/hooks.json` had no `Notification` entry (verified).

## Repo file references

| File | Role |
|---|---|
| `hooks/bell.sh` | the hook: switch, silent sessions, lock, state file, output |
| `hooks/bell.jq` | the rule: why a turn began, what is asked, what waits |
| `hooks/hooks.json` | four new entries after the present ones |
| `hooks/bell.md` | what rings when, terminal settings |
| `hud/show.ts:105` | the switch in `/hud config` |
| `tests/bell_hook.bats` | the tests |

## Test plan

- [x] `bats tests/bell_hook.bats` (rule, events, switch, broken input; written first, seen red)
- [x] `claude plugin test .` (the `/hud config` line) and `claude plugin validate .`
- [x] Real interactive session in a pseudo-terminal, bare BEL bytes counted, the model scripted by a stub on 127.0.0.1
- [x] The same inside a throwaway tmux server
- [ ] Heard by the owner through mosh and iTerm2 (only he can: after a release)

## Done criteria

- [x] One bell for a long turn or a finished job, two apart to decide, none when quick: `tests/bell_hook.bats` and the real runs below.
- [x] No bell for empty wakes, headless or detached sessions, sub-agents, or twice for one event: `tests/bell_hook.bats`.
- [x] Broken input, no `jq`, no state folder: exit 0, no output: `tests/bell_hook.bats`.
- [x] On by default, `CCXP_BELL=0` off, shown by `/hud config`, documented in `hooks/bell.md`: `tests/bell_hook.bats`, `hud/pure.test.ts`.

## Measured

- Hook time per entry, 30 runs on the owner's Mac: start 26 ms, first Stop entry 42 ms, second 64 ms (median); the second adds 0.4 s only when it rings.
- Real session, `CCXP_BELL_SECONDS=8`:

| Case | Bare BEL bytes |
|---|---|
| quick answer | 0 |
| 10 s turn | 1 |
| 10 s turn ending in a question | 2, 0.38 s apart |
| background command of 12 s, then its answer | 1 |
| background agent of 12 s | 1 |
| `AskUserQuestion` dialog / permission prompt | 2, 0.44 s apart; 0 after the answer |
| `--agent` main session, 10 s turn / dialog | 1 / 2 |
| `CCXP_BELL=0`, `claude -p` | 0 |
| in tmux: quick / question / long turn or question from another window | 0 / 2 / 1 or 2 |
