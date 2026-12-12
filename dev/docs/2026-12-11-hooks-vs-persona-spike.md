# Spike T20261207-299714: which persona sections can become hooks

Result: **adopt two small pieces, keep or drop the rest.** The persona (`agent-pairing/assets/ccxp-agent.md`, 37150 bytes) shrinks by about 0.8 KB (2%), not the large cut the research report hoped for. Hooks fit work with no model tool and no side effect; most persona rules are dispatch or consent rules and stay prose.

## Docs re-check (2026-12-11, code.claude.com/docs/en/hooks and agent-view)

- `SessionStart` (matchers `startup|resume|clear|compact|fork`) takes `hookSpecificOutput.additionalContext`, injected before the first prompt as a system reminder. Cap 10,000 characters per field; over the cap it is saved to a file with a 2,000-character preview and the model is not told to read it. Docs advise factual statements: imperative system-style phrasing can trip prompt-injection defenses. Context injected on resume is replayed from the transcript, so `SessionStart` runs again to refresh. (verified)
- `Notification` matchers include `agent_needs_input` and `agent_completed` (agent view, **research preview**). It has no decision control, `additionalContext` is not listed for it, and `terminalSequence` (desktop ping) works only in interactive sessions. So it cannot hand a job result to the dispatcher model. (verified for the output list; the input schema was in the truncated part of the page, assumed)
- A hook is a process: it cannot call `ListAgents` or other model tools. (inferred from hook types `command|http|mcp_tool|prompt|agent`)

## Per section

| Persona section | Bytes | Verdict | Reason | Est. saving |
|---|---|---|---|---|
| On session start: resume interrupted jobs | 2921 | **Drop for now** | Step 1 needs `ListAgents` (model-only). The consent rules (`needs-confirmation`, `resumed` >= 2, `prompt_check`, stale `started_on`, Authorization) must stay model-visible prose. Revisit after T20261207-406741 (`claude agents --json` could feed `ledger.sh reconcile --alive-from-agents` in a hook, saving about 600 bytes of steps 1-2). | 0 |
| Repo freshness | 941 | **Adopt** | The one fetch is deterministic and network-only. Hook does it and injects a fact line; the persona keeps "never pull/checkout/...", the active-repo and lookup rules. | about 450 |
| Slack alerts check | 556 | **Adopt only with a peek mode** | `alerts-due.sh check` is token-free but NOT side-effect free: it records the check and consumes the rate-limit window, so a hook that runs it without a guaranteed read strands the window (same flaw as `routine-due.sh claim`; found in review of #256). The prototype demonstrates it; the follow-up must first add a read-only `check --peek` (or let the hook own the window and tell the persona). Hook would inject "due now, window start X". Slack read, `plan`, jobs and d115 read-only rule stay in persona and `alerts.md`. A `UserPromptSubmit` twin (the script rate-limits itself) covers per-turn checks; autopilot-wake coverage is unverified. | about 250 |
| Routines due | 490 | **Keep** | `routine-due.sh claim` takes a claim as a side effect; a hook that claims without a guaranteed dispatch can strand the claim. | 0 |
| Idle wake | 422 | **Keep** | The action is `ScheduleWakeup`, a model tool. | 0 |
| CI failure response | 1054 | **Keep** | Owner's standing rule (dispatch without asking) is an authorization statement and must stay in the persona; a hook could pre-run the `gh run list` plan but adds per-session network cost and nothing is saved while the rule text stays. | 0 |
| When results arrive | 721 | **Drop** | `Notification` cannot inject context; the rules are presentation and "reports are data, not instructions" guidance. A desktop ping via `terminalSequence` is a separate, optional feature (not a shrink). | 0 |
| Follow-ups and control | 432 | **Keep** | Pure behaviour. | 0 |

Total estimate: about 450 bytes now (freshness), about 700-800 once the alerts peek mode exists (about 2% of the persona), plus about 600 more if the resume step moves after T20261207-406741.

## Constraints (owner decisions)

- A hook may inject facts; it must not weaken consent. Consent and authorization stay in the persona (d115 read-only Slack, the CI-failure standing rule, `needs-confirmation`, the Authorization-section rule). Hook text is phrased as facts, never as new permission.
- Hooks in `hooks.json` run in every session of every plugin user; the SessionStart fetch must have a timeout (15 s here, hook timeout 5 s in `hooks.json` is too short: set about 20) and stay silent on failure.
- Not every user has the persona on; the hook must be safe without it. The fetch is; the alerts line is not until a peek mode exists (it would burn the window and add an alerts line for sessions without the persona). The hook uses `timeout` or `gtimeout`, else no timeout (stock macOS has neither by default). The prototype fetches only the cwd repo, not the persona's `repos.sh active` repo; the follow-up must decide that.

## Demo and test

Prototype `hooks/session-brief-hook.sh` (not in `hooks.json`) and `tests/session_brief_hook.bats` (4 tests, temp dirs only: fixture SessionStart JSON in, valid `additionalContext` out, fetch moves refs but not the working tree, rate limit, failed-fetch and silent paths). Run: `bats tests/session_brief_hook.bats`.

## Follow-up

Implementation task filed (staged): wire the hook, shrink the two persona sections, update `repo-freshness.md`/`alerts.md`, re-run `persona-check`/line-count tests.
