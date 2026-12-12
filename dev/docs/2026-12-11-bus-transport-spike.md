# Spike T20261207-281855: bus transport on channels or cross-session messaging

Result: **drop both as a replacement; keep `_bus/bus.sh`.** Neither covers the bus's goal "a note survives while the receiver is closed", and messaging was already shown live (owner live test, Nov 22, build not recorded; spec "Still open", closed) not to cross two `CLAUDE_CONFIG_DIR` profiles, and channels give no shared path either. No implementation task is filed.

## Docs re-check (2026-12-11; read on the pages named, figures as printed there, not tested live)

| | Channels | Cross-session messaging |
|---|---|---|
| Page | code.claude.com/docs/en/channels, channels-reference | code.claude.com/docs/en/cross-session-messaging |
| Status | **research preview**; flags and protocol "may change" | no preview banner; on by default from v2.1.224 (macOS/Linux) |
| What it is | an MCP server (stdio subprocess of one session) that pushes `<channel>` events into that session | `ListAgents` / `SendMessage` over a per-session Unix socket (`/tmp/cc-socks-<uid>`); same-machine never goes through Anthropic servers |
| Needs | claude.ai or Console login; Team/Enterprise org must enable `channelsEnabled`; `--channels` per session | nothing to enable; `crossSessionInbound` setting controls receive |
| Custom channel | not on the allowlist: needs `--dangerously-load-development-channels` plus an interactive confirmation; the flag is ignored under `-p` | n/a |
| Idle receiver | event "arrives in the session you already have open"; "Events only arrive while the session is open" | "When the receiving session is idle, Claude Code starts a new turn with the message" |
| Receiver closed | no queue: nothing to receive it (the server dies with the session) | no queue: the socket is per session; only an `offline` Remote Control session queues, which needs claude.ai and is another machine |
| Two profiles, one machine | not addressed; each session spawns its own server, so a shared mailbox would still be ours | **does not cross**: the page is silent, but the owner confirmed live on Nov 22 (build not recorded; the code read was 2.1.330) that the two profiles show completely different agent lists (spec, "Still open", closed). Not re-run on a newer build |
| Framing | `<channel source=...>` tag; "An ungated channel is a prompt injection vector" so the server must gate senders itself | "came from another session, not from you"; cannot approve anything; commands are plain text; receiver's own permission prompts still apply |
| Auto-reply | two-way only if a reply tool is exposed; instructions decide | the receiving Claude "can reply to the sender with `SendMessage`"; slow loops "can exchange thousands of messages without a prompt from you" |
| Unattended receivers | permission prompts pause the session unless bypassed | with no `crossSessionInbound` set, a session that bypasses permission prompts **holds** messages from a prompting sender for approval (dialog expires in 5 minutes, then drops) |

## Bus requirement by requirement

| Bus requirement (spec Goals / Safety) | Channels | Messaging | Bus today |
|---|---|---|---|
| Survives while the receiver is closed | No | No | Yes (inbox file) |
| Wakes an open but idle session | Yes | Yes | Yes (`watch` + async hook) |
| Delivered once | Not specified | Not specified | Yes (cursor + `recent_ids`) |
| Notes are data, never the user's instructions | Server's job (framing + sender gate) | Yes, documented | Yes (`<ccxp-notes>` wrap, escaped) |
| No auto-reply, no loops | Server's job | **No**: the receiving Claude may reply on its own, throttled only | Yes (replies are user-driven) |
| Permission checks | Relay would let a sender approve tools: do not declare it | Receiver prompts still apply | Hook runs no tool |
| Two profiles, no link between the accounts | Needs claude.ai/Console login per profile, org switch | No (agent lists are per profile, Nov 22 live test) | Yes (files under `~/.ccxp/bus/`) |
| Works in headless `-p` / autopilot sessions | Dev flag ignored under `-p` | `-p` binds a socket unless `--bare`; default inbound hold for bypass sessions | Yes |
| Stable interface | Preview, may change | Stable page, but the cross-profile behavior is undocumented | Ours |

## Why drop

- **Durability is the deciding gap**: the owner's use is a note from one profile to a session that may not be running yet. Both natives only reach a live session, so we would keep the inbox, cursor and prune code anyway, and add a second delivery path.
- **Channels add moving parts, not fewer**: a Bun or Node MCP server per session, a development flag with an interactive prompt on every start, an org policy switch, and a preview contract. The wake we need already works through the existing async hook.
- **Messaging breaks two safety properties**: no auto-reply (a receiving Claude may answer and start a loop; only a throttle stops it) and unattended delivery (a bypass-permission autopilot session holds the note for a dialog nobody answers).
- **A2A** stays rejected (too heavy, as in the research note).

## Open, not blocking

- The Nov 22 finding was on one build; if a later Claude Code release documents cross-profile listing, re-check before reconsidering.
- Unattended delivery under `crossSessionInbound` (a bypass-permission autopilot receiver holds notes from a prompting sender) is from the docs only, not tested.
- Re-check channels when they leave preview or add a durable queue.

## Demo and test

- `tests/bus_transport_spike.bats` (temp dirs, two fake profiles, no real bus): a note sent before the receiver's next hook run waits in the inbox file and is delivered once, is wrapped as another agent's words, and the receiver sends nothing back by itself; plus a check that this note's verdict lines stay present. Run: `bats tests/bus_transport_spike.bats`.
- Not run on purpose: any live channel, MCP server, `SendMessage` or socket write, and any read of `~/.ccxp/bus/` or another profile.
