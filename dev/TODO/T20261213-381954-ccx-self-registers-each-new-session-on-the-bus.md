---
status: In Progress
estimation: 1
source: owner request, this conversation, 2026-12-13
related: [T20261213-359208, T20261213-371253]
depends_on: ["ext:ccx launcher exports the CCXP_VIA_CCX marker (companion task in 75033us/pointer)"]
type: feature
description: A new ccx session registers itself on the bus with no owner step, so sessions of one account can note each other
claimed_by: cc1-9f320372:77f13c41a99b9799
claimed_role: interactive
scheduled: 2026-12-14
---

# T20261213-381954: ccx self-registers each new session on the bus

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: feature
- Owner's words: "as soon as a new ccx is running, it should self-register a bus. Then, in this case, if you have /repo open with an independent tmux session, CC sessions can automatically [talk to] one another through /bus."
- Goal: starting `ccx` (in tmux, one tmux session per repo) is the only step; every session is then reachable as `<profile>/<session>` (for example `home/pointer`) by every other live session, with no `/bus init`.
- Terms (see `glossary.md`): **soft switch** (`/repo switch`, same account only, moves the **active repo** pointer, never the cwd), **hard switch** (`/repo open`, a new tmux window; deferred by owner decision d100000033). This task makes the hard switch's receiving end possible; it does not build `/repo open`.

### What exists today (read before designing)

- Registration already runs on every session start: `hooks/hooks.json` SessionStart `startup|resume` calls `_bus/bus.sh deliver --register` (then an async `watch`), and `startup|resume|clear` calls `_session/session.sh register`.
- The gate is `bus_configured` (`_bus/bus.sh`): without `CCXP_BUS_NAME` or `<profile>/ccxp-bus/config.json` every bus hook stays silent. That file exists only after the owner runs `/bus init <name>` once per profile. This is the one manual step in the way.
- Per-session addresses exist (T20261211-135660, T20261213-359208): address `<profile>/<anchor>`, one mailbox per session, `--to home/<label>` reaches one session of the same profile. The anchor comes from `CCXP_ANCHOR` (`ccx --anchor NAME`, task T20261213-375481 in the 75033us/pointer repo; referenced by id only), else the start repo's name.
- `prune` drops a dead session entry only after `retention_days` (14) without a heartbeat, so a crashed session stays in the registry for up to two weeks: `info` already hides a dead entry that is not an anchor of the profile and marks the rest `live:false`, and `send` to a dead address queues the note with a warning (`bus.sh:714`, deliberate).

### Design: where registration runs

- **Decision: the plugin SessionStart hook, not the `ccx` wrapper.** `ccx` stays dumb: it picks the account folder and execs `claude`.
  - The hook has what the wrapper lacks: the session id, the real pid, `cwd`, the resolved anchor and the session registry (`session.sh register`). `ccx` execs claude, so it never sees a session id.
  - The hook also covers a session started without `ccx`, `--resume`, and a plugin update, with one code path and one bats suite.
  - Cost: it needs the plugin installed in that profile (already the premise of every ccxp feature) and fits the 5 s hook timeout.
- The change is inside `bus_hook_start`: when `--register` finds no config, the ccx marker is set and auto-init is not opted out, run a quiet `bus_auto_init` first, then continue as today. No new hook entry.

### Design: owner decisions (2026-12-13)

- **Q1, which sessions: only sessions started by ccx.** Owner: "only for ccx sessions."
  - Marker: `ccx` exports `CCXP_VIA_CCX=1` before its `exec` (named like `CCXP_ANCHOR`, which it already exports). The SessionStart hook auto-inits and registers only when the marker is set.
  - Marker unset (plain `claude`): the bus stays inert unless the owner ran `/bus init` for that profile, exactly as today. A profile that was `init`ed keeps its old behavior for every session, marker or not.
  - Opt-out for ccx sessions: `bus.sh init --off` (writes `auto: false` into the profile's bus config) or `CCXP_BUS_AUTO=0`.
  - Auto-created versus owner-made config: `bus_auto_init` writes `"auto": true`; `/bus init <name>` writes no `auto` key and removes one from an auto-created config (the owner takes over; `bus_write_cfg` otherwise keeps old keys). `bus_configured` treats a config with `auto: true` as configured only for marker-set sessions, and a config with `auto: false` as not configured for everyone (so `init --off` turns auto-registration off rather than the bus on). A config without `auto` is the owner's and applies to every session, as today. `init --off` is its own parse path (no name needed) and is refused on an owner-made config. `CCXP_BUS_AUTO=0` skips auto-init and makes an `auto: true` config count as not configured.
  - Where the marker lives: the `ccx` launcher, installed from the 75033us/pointer repo's `setup-ccx` skill. Read-only check of that repo's origin/main: T20261213-375481 (`ccx --anchor`) is already Done (its journal entry), so it is not the place; the marker needs a companion task there, T20261213-104505 (this task files nothing in the pointer repo). It is recorded as `depends_on` (external condition); the companion task is T20261213-104505 in that repo. The hook side can be built and tested first with the marker set by the test.
- **Q2, profile name: decided as written.** Owner: "yes, follow your way to derive the profile name."
  - Derive from the profile folder base name with a leading `.claude-` stripped (`.claude-home` gives `home`, `.claude-work` gives `work`); `.claude` gives `claude`.
  - A derived name that another profile uses (exit 7) or that came from an email-like folder name (contains `@`) is not used: stay off and warn once. Never an email, never an account name.
- **Q3, tmux pane id: dropped.** Owner: "since we don't support /repo open, then we don't need this change yet." No tmux field in the registry. Deferred with `/repo open`.

### Design: other choices

- **Session name**: the anchor and nothing else (one-name rule of T20261213-359208: anchor = ledger slot = bus slug). A tmux window or session name is never read as the name: it is mutable, not unique and may hold characters the address rejects.
- **Addressing sessions of the same profile**: `--to <profile>/<anchor>` already works; make it dependable.
  - A profile's own name is always allowed as sender when `allow_from` is set (a same-profile note must not be dropped by an allowlist that lists only other profiles).
  - Sending to one's own address is already refused (`cannot send to yourself`); only a test is added.
  - Add `bus.sh peers [--json]`: live sessions of every profile, own marked (reads the registry as `bus_live_addresses` does; `info.sessions` covers only the own profile).
- **Dead sessions**: at registration, under the lock the registry write already takes, drop entries whose pid is gone and whose mailbox has nothing unread (never a live one, never unread notes); `prune --registry` stays the full sweep. A reused pid must not keep a dead entry alive (compare process start time as `session_pid_start` in `_session/session.sh` does; `bus_entry_alive` only checks `kill -0`).
- **Idempotent**: the second start of the same session (resume, `/clear`, hook run twice) changes nothing; auto-init never overwrites an existing config, never renames, keeps `allow_from` and `retention_days`.
- **A failure never blocks a launch**: exit 0 always, inside the 5 s timeout, no output unless one warning line (as `perm-warned` already does) for an unsafe bus tree, a name clash or a missing `jq`; the session starts regardless.
- **Privacy**: local only, no network, no daemon. The registry holds profile name, anchor, pid, timestamps; no tmux data, no email, token, account name or file contents. Folder and tree permissions are the existing checks (`0700`/`0600`, no synced folder).

### How `/repo` uses it

- **Refused soft switch** (cross-account, per d100000033): the refusal (specified in T20261213-371253, not on main yet) will print `cd <path> && ccx --anchor <anchor>`. With this task the line adds `then reachable as <profile>/<name>`, and once that session is live the refusing session may `/bus send <profile>/<name>` a handoff note (only on the user's word, as `bus` requires).
- **Future hard switch** (`/repo open`, deferred; the tmux field and a wait-until-live primitive wait for it, owner Q3): a new tmux window would run `ccx --anchor <anchor>`; because ccx sessions self-register, the address `<profile>/<name>` is then reachable with no further step. Nothing for it is built here.
- The bus works across accounts and the soft switch does not; they stay separate. The bus carries notes, never a switch of repo or account.

## Done when

- A first ccx session (marker `CCXP_VIA_CCX=1` set) on a fresh profile (no `ccxp-bus/config.json`) is registered by the SessionStart hook with no owner step: `bus.sh whoami` prints `<profile>/<anchor>`, `bus.sh info` shows it live.
- Two live sessions of one profile (anchors `pointer` and `ccxp-skills`) send each other notes with `--to home/<anchor>`; `peers` lists both.
- A dead session is gone from the registry at the next registration (so `info` lists it no more and `send --to` it is an unknown recipient unless its mailbox holds unread notes); a live one and any unread note are untouched.
- A session without the marker on a fresh profile stays inert; a profile the owner `init`ed behaves as before, marker or not.
- Opt-out (`init --off`, `CCXP_BUS_AUTO=0`) works; a failure (unsafe tree, name clash, no `jq`) never fails the hook and never blocks the launch.
- Docs updated: `bus/SKILL.md` (`init` becomes optional for ccx sessions, `peers`), `_bus/README.md`, `dev/docs/cross-account-bus-spec.md` (a "Self-registration" section), and the `/repo` refusal text. `glossary.md` is not edited here (its terms landed with PR #402).

### Open points from review (decide at drive time, not filing facts)

- **Dead-session drop versus queue-on-dead.** The drop changes documented and tested behaviour: `tests/bus_names.bats` (a real anchor stays, a merged-away anchor stays dead and addressable), the "Bus on slots" section of `dev/docs/cross-account-bus-spec.md` and `bus/SKILL.md:38` (a note to a dead label is queued until that label registers again, the restart case). Drop only entries that are not anchors, or drop anchored ones too and change those tests and docs?
- **Warnings without `jq` or a bus folder.** `bus_emit_warn` and `bus_write_cfg` need `jq`, and the `perm-warned` dedupe file lives in `<profile>/ccxp-bus/`, which does not exist when no config is written. Needs a non-`jq` warning path and another dedupe location (or accept a repeated warning).
- **Hook race.** The async `watch` hook sits in the same `startup|resume` group as `deliver --register`; on a fresh profile it can run before auto-init writes the config and exit silently, leaving the first session without a watcher until its first Stop hook. Order them, or have `watch` retry once.
- **Name fallback.** Q2 strips `.claude-` (`home`); today's `bus_name` fallback strips only leading dots (`claude-home`). Align `bus_name` with Q2, or keep both because the fallback is unreachable without a config.

## Test plan (bats, temp profile and `CCXP_BUS_ROOT`, as `tests/bus_hooks.bats`)

- New file `tests/bus_autoreg.bats`:
  - `marker set: the SessionStart hook on an unconfigured profile writes config.json and registers the session`
  - `marker unset: an unconfigured profile stays inert (no config, no registry entry, no output)`
  - `marker unset on a profile that was init-ed: registers and delivers exactly as before`
  - `profile name comes from the folder: .claude-home gives home, .claude-work gives work, .claude gives claude`
  - `an email-like folder name or a name another profile uses leaves the bus off with one warning and exit 0`
  - `a second start (resume, hook run twice) changes neither config nor registry, except last_seen timestamps`
  - `auto config matrix: auto true with the marker unset stays inert; auto false with the marker set is off; an owner config (no auto key) applies to every session; /bus init on an auto config clears the flag`
  - `only CCXP_VIA_CCX=1 counts as the marker: 0, empty and yes stay inert`
  - `an existing config is never renamed and keeps allow_from and retention_days`
  - `CCXP_BUS_AUTO=0 and init --off keep a fresh profile inert even with the marker set`
  - `two sessions of one profile reach each other with --to home/<anchor>; sending to one's own address is refused`
  - `allow_from listing only other profiles still admits the own profile's sessions`
  - `a dead session with no unread notes is dropped at registration; a live one and an unread mailbox stay`
  - `a reused pid does not keep a dead entry alive`
  - `jq missing, unsafe bus tree and a 5 s stall each end in exit 0 within the timeout`
  - `registry and config hold no email, token or path outside the profile and bus tree`
  - `peers --json lists the live sessions of every profile, own marked (dead entries are not listed)`
- Extend `tests/bus_hooks.bats`: the `SessionStart` entries keep their order and timeouts (no new hook entry).
- Extend `tests/bus_names.bats`: the auto-derived name passes the same validation as `init --name`, and anchor, ledger slot and address still agree.
- `tests/repos.bats`: the refused-switch line includes the address.

## Not in scope

- `/repo open` itself and any tmux control; cross-machine messaging; a daemon.
- Editing `glossary.md` (landed with PR #402) or the `ccx` launcher: the `CCXP_VIA_CCX=1` export is the companion task T20261213-104505 in the pointer repo (T20261213-375481, which added `--anchor`, is already Done).
- tmux pane or session fields and a wait-until-live primitive (deferred with `/repo open`).
