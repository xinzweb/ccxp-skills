---
status: Done
estimation: 3
type: feature
source: Owner chat 2026-12-11; dispatcher filed it (assumed yes)
related: T20261207-281855, T20261211-307689
depends_on: [T20261211-599533]
description: Let several live Claude Code sessions on one profile use the bus, each with its own address
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-135660: bus: support several live sessions on one profile (per-session address)

## TLDR

- **Type**: feature (sub-task 5 of umbrella T20261211-307689; builds on the session registry, PR #261, `_session/session.sh`).
- **Problem**: a second live session on one profile gets its bus switched off (`_bus/bus.sh:204-206`).
- **Solution**: each registry session gets the address `profile/label` and its own mailbox; a bare profile name goes to the oldest live session; no broadcast.
- **Compatibility**: single-session profiles, old senders and old receivers behave as before (existing `tests/bus.bats` unchanged and green).
- **Owner decisions**: option A, bare name to the oldest live session, `-2` suffix (decided 2026-12-11); nothing open.

## Problem

- **Type**: feature
- Owner, 2026-12-11: "well, this seems a bug in bus. this session is sstarted from ~/.claude-home, that's fine, since i am working on xinzweb/ccxp-skills. However, I do have another session also from ~/.claude-home and working on 75033us/pointer repo. In this case, I will have more than one sessions both started from the ~/.claude-home folder. Anyway to let the /bus distinguish itself to support multiple CC sessions within the same profile?"
- Current rule (`dev/docs/cross-account-bus-spec.md`, Register: "One live session per name, enforced"): if the registered `pid` for a name is alive, a second session on that profile gets its bus switched off with a one-line warning.
- Touches: `_bus/bus.sh`, `_bus/README.md`, `bus/SKILL.md`, the bus hooks in `hooks/hooks.json`, the HUD bus cell.
- Done looks like: two live sessions on one profile can both send and receive, or have a documented, chosen alternative.
- Context: Claude Code's built-in cross-session messaging (ListAgents / SendMessage) already reaches other local sessions, which may cover same-profile sessions; the bus remains needed across profiles. Related spike: T20261207-281855 (do not duplicate it).

## Design (option A chosen 2026-12-11; B and C kept for the record)

- **A. Per-session sub-address** `<profile>/<label>`
  - Label from the repo name (e.g. `home/ccxp-skills`, `home/pointer`); one inbox per session.
  - `--to home` delivers either to a profile-level inbox any session of that profile may read, or to all sessions of the profile.
- **B. One inbox per profile, shared by all sessions**
  - Every session reads it; a shared cursor or claim decides who handles a note.
- **C. Built-in messaging for same-profile, bus cross-profile only**
  - Same-profile sessions use ListAgents/SendMessage.
  - The second session's bus is switched to read-only rather than off.

## Impact of the profile multi-session design (T20261211-307689)

- The umbrella adds a per-session registry (`ccxp-sessions/`, one record per live session: id, label from the repo name, repo, cwd, pid, last_seen). The bus should read it instead of keeping its own one-pid-per-name entry in `agents.json` (`_bus/bus.sh:195-217`).
- Mapping of the options onto the registry:
  - **A** becomes "bus address = `profile/session label`" (`main/ccxp-skills`, `main/shop-api`); labels and the two-sessions-one-repo suffix come from the registry, not from the bus. Recommended by the design.
  - **B** (shared inbox) conflicts with repo-scoped sessions: a note for one repo could be consumed by the other session. Not recommended.
  - **C** (built-in messaging, bus read-only in the second session) leaves the reported bug in place and depends on ListAgents reaching the other session. Fallback only.
- The one-live-session check (`_bus/bus.sh:204-206`) turns into "this label is held by a live pid", which the registry's label allocation already answers.
- Bare `--to home` is the main open point; the design suggests the profile's oldest live session ("primary") as default.
- Order: registry sub-task first, then this task (it is sub-task 5 of the umbrella); `T20261211-307689` lists the others.

### Owner decisions (decided 2026-12-11)

Owner, 2026-12-11 (n179): "n179 all recommended". Umbrella T20261211-307689 Q1 and Q9:

- Option A is chosen: address `profile/label`.
- A bare profile name (`--to home`) goes to the oldest live session.
- Label for two sessions on one repo: repo name plus `-2`, then `-3`.

## Consequences to cover

- **HUD cell**: show which session address this is, and the count of live sessions on the profile.
- **`info`**: list the sessions per profile, not one pid per name.
- **Register / lock**: the one-live-session-per-name check moves to per-address (A), is dropped (B), or becomes a read-only mode (C).
- **Retention**: per-session inboxes need their own expiry; shared inbox (B) needs claim cleanup.
- **Migration**: existing `agents.json` entries (one per profile name) must keep working or be rewritten.

## Solution

Implementation design (refines the chosen option A; verified against `_bus/bus.sh` and `_session/session.sh` at `main` 24bde4c):

- **Session identity**: `bus_resolve_session` asks the registry (`session.sh whoami --json`: hook session id, process ancestry, cwd) for this session's label and `started_at`; a hook that runs before the registry's own SessionStart hook registers the session itself (hooks run side by side). The label becomes a bus slug (lowercase `a-z0-9-`, 32 chars).
- **Mailbox key**: `<profile>.<slug>` for a session, `<profile>` for the profile mailbox; inbox, cursor, lock and watcher pid are all keyed by it, so the existing take, rotate and lock code is reused unchanged.
- **Where a bare-name note goes** (decision recorded here): the sender always writes `inbox/<profile>.jsonl`; the reader picks the owner. The profile's oldest live session (registry `started_at`, then slug, process alive) reads it in addition to its own mailbox. The choice is the reader's, so a note sent while nobody runs waits (the bus's durability goal), passes to the next session when the primary ends, and an older plugin copy that writes or reads `inbox/<profile>.jsonl` keeps working.
- **All sessions**: no broadcast. One note, one session; sending to several means addressing each. Reason: fan-out multiplies the injection surface and the reply-loop risk the safety properties exist to prevent. Can be added later as an explicit `--to home/*`.
- **Format**: `from` stays the profile name (allow_from and old receivers keep working); optional `from_session` carries the sender's label; the tag renders `session="label"`. Replies go to `--to <from>/<from_session>`.
- **Registry entry**: `agents.json` `<profile>.sessions.<slug>` = `{session, pid, started_at, registered_at, last_seen}`; the old profile-level fields stay. The one-live-session check stays only for a session the registry cannot resolve (legacy path, same warning, same exit codes).
- **Consequences covered**: HUD cell (`address`, live `sessions`, `hud/model.ts`), `info` (`address`, `sessions` with you/primary/live), self-send guard (own address and bare profile name both exit 2), retention (`prune` drops dead long-unseen entries and their read mailboxes), migration (none: entries without `sessions` work as before).

### Alternatives rejected

- **B, one shared inbox with a claim**: a note for one repo could be consumed by the other session (conflicts with repo-scoped sessions).
- **C, built-in ListAgents/SendMessage for same-profile**: leaves the reported bug (bus off in the second session), breaks no-auto-reply, and the spike (`dev/docs/2026-12-11-bus-transport-spike.md`) shows it has no durability.
- **Sender-side resolution of the bare name to the oldest live session**: races with session start and end, loses the note when nobody is live, and old receivers would not find it.
- **Broadcast for the bare name**: see "All sessions" above.

## Root cause

- The bus keyed everything on the profile name and enforced one live pid per name (`_bus/bus.sh:195-217`, spec line 83); introduced with the bus (T20261123-352398) as a deliberate single-session rule, not an oversight.

## Test plan

- [x] `tests/bus_sessions.bats` (18 cases): two sessions register without a warning; per-session and bare-name routing; primary hand-over and durable wait; `from_session` and `session=` rendering; reply routing; unknown session exit 3; self-send guard; status, info, `/clear`; legacy fallback; old-format note; size and permission checks on session mailboxes; read scoping; prune.
- [x] `tests/bus.bats`, `tests/bus_hooks.bats`, `tests/bus_transport_spike.bats`, `tests/hud_bus.bats` unchanged and green (two-profile behavior and exit codes).
- [x] `tests/hud_bus.bats` case for `address` and `sessions`; `hud/pure.test.ts` case for the cell text (not run in CI, no node setup).
- [ ] Manual after merge: two real sessions on one profile, `bus.sh info`, a note to each label (owner's end-to-end check, as in the umbrella).

## Done criteria

- [x] Two live sessions on one profile both receive: `tests/bus_sessions.bats` "two live sessions ... both register" and "a note to home/<label> reaches that session only".
- [x] Bare name goes to the oldest live session, with hand-over: `tests/bus_sessions.bats` cases 4 to 6.
- [x] Notes stay data, no auto reply, limits and permission checks hold: `tests/bus_sessions.bats` "a reply goes to the sender's session address and stays user-driven" and "the size limit and the permission check cover the session mailbox", `tests/bus.bats` unchanged.
- [x] `info` lists the sessions and the HUD cell shows the address: `tests/bus_sessions.bats` "info lists the sessions", `tests/hud_bus.bats` last case.
- [x] Existing single-session behavior and exit codes unchanged: `tests/bus.bats` (60 cases) green.
- [x] Design recorded in the spec and docs: `dev/docs/cross-account-bus-spec.md` "Several sessions on one profile", `_bus/README.md`, `bus/SKILL.md`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_bus/bus.sh` | `bus_resolve_session`, `bus_claim_session`, `bus_primary_slug`, `bus_my_keys`, `bus_cmd_deliver`, `bus_cmd_watch`, `bus_cmd_send` | per-session address, mailbox keys, reader-side primary |
| `_session/session.sh` | `session_whoami`, `session_register` | registry the bus reads |
| `hud/scripts/hud-bus.sh`, `hud/model.ts` | cell data and text | address and live count |
| `tests/bus_sessions.bats` | all | new behavior |

## Closed (2026-12-12)

- Shipped in PR #PRNUM: per-session address `profile/label`, per-session mailboxes, bare profile name read by the oldest live session, `info` and HUD cell show sessions; tests `tests/bus_sessions.bats` (18), existing bus and HUD bus tests unchanged.
- Quality probe: shellcheck clean (0 errors, 0 warnings). One-line summary: 12 files, design score 100.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): bus.sh grew by the session layer (about 260 lines, two long functions: `bus_cmd_info` and `bus_cmd_deliver` gained session handling); splitting `bus.sh` is out of scope here and not filed as its own task.
- Not verified: the manual end-to-end check with two real sessions on one profile (owner's machine, after merge); the TypeScript test `hud/pure.test.ts` was added but is not run in CI.
- Follow-ups: none filed. Possible later: explicit broadcast (`--to home/*`) if the owner wants it.

## Skills invoked

- `drive`, `address-pr`, `design-score`, `tdd` (bats written with the change).

## Open questions

- None; both answered under Owner decisions above.
