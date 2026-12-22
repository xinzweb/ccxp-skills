---
status: In Review
estimation: 5
scheduled: 2026-12-21
source: maintainer request, 2026-12-22
related: T20261222-225298, T20261124-607534
claimed_by: cc1-9f320372:3b42285bf5a61d8c
claimed_role: interactive
claimed_session: 6dc8b215
---

# T20261222-752168: build the first tools of the distill chain and decide how the plugin gives them to the agent

> `<skills-root>` = this repo's root in the commands below.

## TLDR

- **Type**: feature
- **Problem**: the distill chain ends in "tool" on paper (`distill/SKILL.md`), but no tool exists and `persona-review.sh` still names the last stage `script`.
- **Solution**: the plugin's own hooks module registers tools (`$.tool.register`); four pilot tools wrap tested scripts; the bucket and stage are renamed; the cap is set and tested.

## Problem

- Maintainer, 2026-12-22: "And the ccxp retro distill let us change the last step. It is not scripts it is tools. We build tools based on the skills and so that the agent can directly using those tools."
- T20261222-225298 changed the rule text only. `distill/scripts/persona-review.sh` still prints the target stage `script`.
- The dispatcher composes `bash <plugin-dir>/.../ledger.sh start <n> "<title>" ... --prompt-stdin` with a heredoc for every job.

## Context

- The plugin already ships one hooks module (`hooks/hooks.json` `modules`, `hud/register.tsx`), tested in CI by `claude plugin test .`.
- The scripts under the pilot are tested: `hud/scripts/ledger.sh`, `agent-pairing/scripts/line-counter.sh`.

## Solution

### How a plugin gives tools: a mod, not a bundled MCP server

| Question | Mod (`$.tool.register`) | Bundled MCP server |
|---|---|---|
| Main session and background sub-agent | both (spike below) | both (documented) |
| Permission rules and prompts | apply when served at `tool.run` (spike: refused without an allow rule) | apply |
| Start-up cost | none beyond the module already loaded | one more process per session |
| Schema in context | name only; behind ToolSearch by default | the same |
| New dependency for users | none | a language runtime and a protocol server |
| Tests | `claude plugin test`, already in CI | a new harness |
| Where it does not work | Claude Code older than mods, `disableAllHooks`, `--safe-mode`, a managed policy | MCP blocked by policy |
| After a plugin update | `/reload-plugins` or restart | the same |

- Chosen: the mod. Where mods are off, the tools are absent and the scripts work as before.
- Rejected: `tool.call` hooks, because they answer before the permission check.
- Rejected: `isDeferred: false`, because it would put every schema into every session of every user of the plugin.
- Spike (2.1.355, a throwaway plugin, `claude -p --plugin-dir`): the tool was called from the main session and from a background sub-agent, an agent with a `tools:` list got it when the list named it, and without an allow rule the call was refused.

### Which operations earn a tool

- Counted in local session transcripts over 14 days (counts only): ledger `start` about 5100, ledger `finish` about 4100, line-number `reserve` about 3900, ledger `job next` about 1100.
- Next: routine claim about 430, ledger `reply` about 260, alert check about 250. Usage mode about 160: not in the pilot.
- Honest limit: composing errors are rare today (under 1% of calls with a failed shell step). The gain is typed input, a job prompt that needs no heredoc, and a structured answer.
- No tool for: rare use, judgment work, what a hook does better, and owner-only actions (authorizations, recording decisions, releases, deletes).

### Pilot: four tools, thin wrappers

| Tool | Runs | Result |
|---|---|---|
| `job_next` | `ledger.sh job next` | `{ok, job}` |
| `job_start` | `ledger.sh start <job> <title> ...`, `prompt` on stdin | `{ok, job, title, prompt_saved}` |
| `job_finish` | `ledger.sh finish <job>` | `{ok, job, warning?}` |
| `reserve_lines` | `line-counter.sh reserve <count>` | `{ok, prefixes}` |

- Full names are `mcp__ccxp-skills__<tool>`. Code: `tools/`, imported by the one hooks module.
- The script runs by an argument vector, never a shell string. No input names a ledger path.
- Input is checked in code: types, ranges, known keys, a title that cannot be read as an option, and a refusal of text that looks like a credential.
- Bash hooks do not see a tool call, so `job_start` asks `hooks/secret-guard.sh` about the command the same fields would have made (analyzed, never run). Where the two differ the tool is stricter: an allow-list glob written for the Bash form may not match, and the tool's own token check has no override.
- The session is passed as `CCXP_SESSION` (the session id), so the tool writes the ledger that Bash writes.
- The persona names the plugin's tools in its `tools:` list (`mcp__ccxp-skills`). The rule to prefer a listed tool lives in `agent-pairing/hud-ledger.md` and `line-numbers.md`; the persona's ledger pointer says "Tools first".

### The cap

- At most 8 tools in the plugin, each spec (name, description, input schema) at most 1800 bytes, all deferred. A test enforces the three.

### Names in the distill script

- Bucket `script-or-hook` becomes `tool-or-hook`, stage `script` becomes `tool`.
- No code reads a bucket name from stored data (grep: only test fixtures and journal text), so no alias is needed.

## Root cause

- A gap, not a defect. The chain ended at `script` since `distill/scripts/persona-review.sh` was added (T20261124-607534), when a plugin could not register a tool without an MCP server.
- The rule changed in T20261222-225298 (`distill/SKILL.md`, "The last stage: tools") without code.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/register.tsx` | module entry | the one hooks module; imports the tools |
| `hooks/hooks.json` | `modules` | unchanged |
| `distill/scripts/persona-review.sh` | 95-107, 128 | stage and bucket names |
| `agent-pairing/assets/ccxp-agent.md` | frontmatter, Style | tool names and the rule to prefer them |
| `tests/session_brief_hook.bats` | 89 | the persona size limit |

## Test plan

- [x] `claude plugin test .`: input checks, argument vectors, errors, the cap
- [x] `bats tests/distill.bats tests/agent_pairing.bats tests/session_brief_hook.bats`
- [x] Each tool once in the main session and once in a sub-agent, from a local load of the plugin, with a temporary ledger
- [x] The ten persona eval cases once, compared with the latest result

## Done criteria

- [x] Four tools registered and served (`tools/ledger-tools.ts`, `tools/ledger-tools.test.ts`)
- [x] `persona-review.sh` names the stage `tool` (`tests/distill.bats`)
- [x] `distill/SKILL.md` states the cap and lists the tools (`distill/SKILL.md`, "The last stage: tools")
- [x] The persona uses a tool when listed and the script otherwise (`tests/agent_pairing.bats`)
