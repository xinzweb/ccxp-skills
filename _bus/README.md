# _bus

Same-machine mailbox so Claude Code sessions on different profiles (`CLAUDE_CONFIG_DIR`) can leave each other short text notes. Single owner: `bus.sh`. Spec: [dev/docs/cross-account-bus-spec.md](../dev/docs/cross-account-bus-spec.md).

| Command | Called by | Does |
|---|---|---|
| `init --name N [--label L]` | the owner, once per profile | writes `<profile>/ccxp-bus/config.json`; the bus is inert without it; exits 7 when another profile's config (`~/.claude`, `~/.claude-*`, or `CCXP_BUS_PROFILE_DIRS`) already uses the name |
| `name [NEW]` | the owner | prints this profile's name, or renames it: config, registry entry, session mailboxes and cursors move to NEW (exit 7 when another profile uses NEW; refuses an email or any name outside `a-z0-9-`); `init --name` on an already named profile does the same |
| `whoami [--json]` | Claude or the owner | this session's address `<profile>/<session>` and its ledger slot; session = anchor = slot folder = address slug |
| `send --to A [--reply-to ID] TEXT` | Claude (the `bus` skill) | appends one note to A's inbox (`A` is a profile name, or `profile/session` for one session of a multi-session profile); prints `queued <id>; A last seen ...` |
| `deliver [--register]` | `SessionStart`, `UserPromptSubmit` hooks | prints unread notes as hook JSON (`systemMessage` + wrapped `additionalContext`) |
| `watch` | async hook | waits for a note, prints it on stderr, exits 2 (wakes the idle session) |
| `status` | HUD | `bus 2 · home` when notes are unread, else nothing; read-only, no lock |
| `info [--json]` | HUD | setup, agent name, owner (`me`/`other`/`live`/`none`/`unknown`), name clash, sent and received counts over the retention window, unread, other agents, this session's `address` and the profile's `sessions` (label, live, you, primary); silent when the profile is not set up; read-only, no lock, counts only (never note text) |
| `read [--thread ID]` | Claude or the owner | history from inbox and archives, wrapped like a delivery |
| `prune [--days N] [--registry]` | `deliver`, once a day (without `--registry`) | deletes archives older than the retention (default 14 days); `--registry` also drops stale registrations: a key no profile config names (a session that registered as a profile, an old profile name) with no live process, and a dead session entry that is no anchor of this profile; unread notes stay |

- **Exit codes**: 0 ok or nothing to do, 2 usage, 3 unknown recipient or not configured, 4 mailbox full, 5 unsafe bus, 6 lock timeout, 7 init name already used by another profile. Hook commands never fail loudly.
- **Names** (T20261213-359208): an address is `<profile>/<session>`. The profile name is the owner's choice per profile (`home` for the personal account, `work` for the synx org account; never an email), set with `init --name` or renamed with `name`. The session name is the anchor and nothing else (`CCXP_ANCHOR`, `ccx --anchor`, `/session anchor`; default the start repo's name lowercased), and it is also the ledger slot folder `ccxp-sessions/<anchor>/`; a `/session anchor` rename moves the slot, the address and the unread mailbox together. `info` lists only real profiles in `others` (a registry key some profile config names) and only live sessions or real anchors in `sessions`; `stale` counts what it left out, and `prune --registry` removes it.
- **Config** (`<profile>/ccxp-bus/config.json`): `name` (a-z0-9-, 32 chars; else the profile folder's base name), optional `label`, `retention_days`, `allow_from` (list of agent names; absent allows every registered agent).
- **Layout** under `~/.ccxp/bus/` (`0700`, files `0600`): `agents.json`, `inbox/`, `cursor/`, `lock/`, `watch/`, `archive/`, `bad/`.
- **Delivery**: at least once, deduped by `id` (the last 200 delivered ids sit in the cursor). The cursor is saved with the new ids first, then the offset after the output, so a crash in between repeats nothing.
- **Limits**: 4000 characters per note, 10 notes and 8000 rendered characters per delivery, 500 unread notes or 5 MB before "mailbox full".
- **Several live sessions on one profile** (T20261211-135660): the session registry (`_session/session.sh`) is the address book.
  - Each session has the address `profile/label` (label = the session's anchor from the registry, lowercased to `a-z0-9-`; there is no `-2`: a second live session on a held anchor is registered `unanchored-<pid>` by the registry, and the bus refuses a slug another live session holds; T20261212-190407) and its own mailbox `inbox/<profile>.<label>.jsonl` with its own cursor, lock and watcher. `--to home/ccxp-skills` reaches that session only.
  - A bare profile name (`--to home`) writes to the profile mailbox `inbox/<profile>.jsonl`, which the profile's oldest live session (the "primary") reads, in addition to its own. It waits there while no session runs, and passes to the next oldest session when the primary ends. There is no broadcast: a note goes to one session.
  - A note sent from a session carries `from_session` (its label); the receiver sees `<ccxp-note from="home" session="ccxp-skills" ...>` and replies to `--to home/ccxp-skills`. The `from` field stays the profile name, so older receivers and `allow_from` keep working.
  - **Per-session isolation on** (`session.sh isolation status`, T20261212-831210; design T20261212-144625 section 7): the label is the slot, the address is `<profile>/<label>`, unique on the machine.
    - The flag read is the sender's profile; the rules below apply to every recipient profile that has session records.
    - No bare-profile address: `--to home` exits 3 and lists the live `home/<label>` addresses. A profile with no session records (older plugin copy) still takes its bare name.
    - Unknown label (never registered): exit 3, nothing written, live addresses listed. Known but dead label: queued with `warning: ... not live, queued`, delivered when a session registers that label again (restart), expired by the normal retention.
    - The mailbox stays in the shared bus tree as `inbox/<profile>.<label>.jsonl` (one per slot): a sender on another profile must not write into this profile's directory, and the bus tree carries the permission and sync-folder checks.
    - Flag off: every rule above this bullet is unchanged.
  - A session the registry cannot resolve (older plugin copy, no record) keeps the old rule: one live session per name, a second one gets the bus switched off with a warning. A new session id under the same process (`/clear`, `/resume`) is never a second session.
  - Retention: session mailboxes rotate and archive like the profile mailbox; `prune` drops a session entry whose process is gone and that was not seen for the retention days, and removes its mailbox once everything in it was read.
- **Trust**: notes are sanitized (control and bidi characters stripped, `<` escaped, each line prefixed with a greater-than sign) and wrapped in `<ccxp-notes>` with a label saying they are another agent's words, not the user's. Nothing in a note is executed or fetched; there are no automatic replies.
- **Needs**: bash 3.2 or newer, `jq`, POSIX tools. Locks come from `_session/lock.sh`, never `flock`. The bus refuses network, fuse and synced folders.
- **Tests**: `tests/bus.bats`, `tests/bus_sessions.bats` (several sessions on one profile), `tests/bus_names.bats` (rename, stale registrations, one name for anchor, slot and address); `NOW=<YYYY-MM-DDTHH:MM:SSZ>` pins the clock, `BUS_STRESS_NOTES` sets the notes per writer of the concurrency test (default 250; the spec's 1000 passes too).
