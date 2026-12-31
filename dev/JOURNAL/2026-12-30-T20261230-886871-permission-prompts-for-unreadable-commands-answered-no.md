---
status: Done
estimation: 3
source: owner in chat, 2026-12-30 (decision d100000355)
type: feature
description: A PermissionRequest hook answers No to commands nobody can read at a glance
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-886871: Permission prompts for commands nobody can read are answered No by a hook

## TLDR

- **Type**: feature
- **Problem**: the owner is prompted to approve long inline scripts that cannot be judged at a glance.
- **Solution**: a `PermissionRequest` hook for Bash that only ever denies, plus a rule so agents do not write such commands.

## Problem

- The owner, 2026-12-30: "i kept getting claude promoting on reviewing scripts that claude cannot assess the safetiness of the code. please always say NO and ask the claude to revise the code so that claude can understand. please don't bother me with reading code again."
- Claude Code's prompt reads "Claude Code can't be sure it read this command the way the shell will, so it can't rule out a dangerous removal."
- He refused about nine such prompts in one session, each for a long inline script of a job, and had to read code each time.
- The prompt appears in bypass mode too, so a permission mode does not remove it.

## Context

- Hook input carries `tool_name`, `tool_input` and `permission_suggestions`, no reason or warning text: <https://code.claude.com/docs/en/hooks.md>, "PermissionRequest input". The hook must judge the command itself.
- Verified 2026-12-30 with Claude Code 2.1.358, a throwaway profile and a local stub model:
  - `PermissionRequest` fires for a background agent's prompt shown in the main session (input has `agent_id`).
  - It fires in `bypassPermissions` mode for the dangerous-removal prompt ("too many command substitutions to analyze").
- The event runs only when a prompt is about to be shown, so a refusal never stops a command that would have run by itself.
- `hooks/rm-guard.py` already has a shell lexer; `hooks/env-guard.py` reuses it.

## Solution

- `hooks/unreadable-command.sh` (`PermissionRequest`, matcher `Bash`) with `hooks/unreadable-command.py`, on by default, off with `CCXP_UNREADABLE_DENY=0`.
- It answers `behavior: deny` (no `interrupt`) with what to do instead, or prints nothing. It never answers `allow`. Any fault of its own: nothing.
- Few rules, judged on the lexed command:
  - code on the command line with several lines, over 100 characters or with quotes of both kinds; code fed by heredoc, here-string or a pipe of text; a heredoc that writes a code file
  - `eval`; a command substitution in what is written or deleted, or inside another one
  - more than 6 commands in one call, or over 400 unquoted characters in one command
- `rm-guard.py` also records each redirection target, and keeps a pipeline together when `|` ends a line (so it now sees a delete piped to a shell on the next line).
- Rule for agents: `agent-pairing/standing-rules.md` rule 11, the job brief and `job-prompt.md`, one line in the persona.
  - Rule 10 ("do not reword a blocked command") gets its one exception: this refusal is about the form, not the action.
- Alternatives rejected:
  - `PreToolUse` deny: it would refuse commands that never prompt anyone, so every false refusal would cost.
  - Grep for patterns instead of lexing: commit messages and prose heredocs would be refused.
  - A prompt-based hook: it cannot deny on this event, and it would cost a model call per prompt.

## Test plan

- [x] `tests/unreadable_command_hook.bats`: at least 8 unreadable samples denied, at least 8 plain ones silent
- [x] broken input, no `python3` and the off switch are silent; no output ever says allow
- [x] `tests/rm_guard_hook.bats`, `tests/env_guard_hook.bats`, standing-rules and persona tests still pass
- [x] CI on the PR (all checks passed on the code head `c68cf9f`)

## Done criteria

- [x] The hook denies the unreadable samples: `tests/unreadable_command_hook.bats`
- [x] Plain commands that need consent still reach the owner: the allow list in `tests/unreadable_command_hook.bats`
- [x] The rule for agents is in `agent-pairing/standing-rules.md`, `agent-pairing/assets/job-brief.md` and the persona: `tests/unreadable_command_hook.bats`
- [x] The off switch is documented in `README.md`: `tests/unreadable_command_hook.bats`

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hooks/hooks.json` | `151-181` | hook registration |
| `hooks/rm-guard.py` | `237-404` | the shell lexer reused here |
| `agent-pairing/standing-rules.md` | `14` | rule 10, the blocked-command rule |

## Root cause

- No hook answers `PermissionRequest`, so every such prompt reaches the owner (`hooks/hooks.json` has no such key).
- Nothing tells agents to keep commands readable.

## Closed (2026-12-30)

- Shipped in PR 968 (claim: PR 967). It goes into release 11.0.0; no version bump here.
- Evidence: `unreadable_command_hook.bats` 30 pass, `rm_guard_hook.bats` 29, `env_guard_hook.bats` 10; all checks on PR 968.
- Tried in the real binary (2.1.358, stub model) with the first version of the rules: a background agent's prompt was answered No and the agent got the text; a plain `touch` still prompted.
- Independent review found missed forms and wrong refusals; all reported findings were mended with tests.
- Limits: the hook gets no warning text, so a prompt for a command the rules call readable still reaches the owner. The exact "can't be sure it read this command" wording was not reproduced; its sibling dangerous-removal prompt was. It takes effect after a plugin update and a new session.
- Quality regression (max_fn_lines,file_loc): the only shell file among those touched is the new 34-line wrapper with one short function, so any size counts as a rise.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no; tests were written with the code and each review finding got a test
- Verification (`/check done`): by hand, the test files and checks named above
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no
