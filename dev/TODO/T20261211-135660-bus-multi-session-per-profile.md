---
status: In Progress
estimation: 3
type: feature
source: Owner chat 2026-12-11; dispatcher filed it (assumed yes)
related: T20261207-281855, T20261211-307689
depends_on: [T20261211-599533]
description: Let several live Claude Code sessions on one profile use the bus, each with its own address
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-135660: bus: support several live sessions on one profile (per-session address)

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

## Open questions

- None; both answered under Owner decisions above.
