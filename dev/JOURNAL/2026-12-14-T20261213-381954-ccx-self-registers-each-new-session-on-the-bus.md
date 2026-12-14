---
status: Done
estimation: 1
source: owner request, this conversation, 2026-12-13
related: [T20261213-359208, T20261213-371253]
depends_on: ["ext:ccx launcher exports the CCXP_VIA_CCX marker (companion task in 75033us/pointer)"]
type: feature
description: A new ccx session registers itself on the bus with no owner step, so sessions of one account can note each other
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261213-381954: ccx self-registers each new session on the bus

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## TLDR

- **Type**: feature
- **Problem**: a new ccx session is on the bus only after the owner ran `/bus init <name>` once per profile, so sessions of one account cannot note each other out of the box.
- **Solution**: the SessionStart hook creates the profile's bus config and registers the session when `CCXP_VIA_CCX=1` is set; plain sessions stay inert.
- **Also**: same-profile addressing made dependable (`peers`, own profile always allowed), dead sessions dropped at registration, opt-out by `init --off` or `CCXP_BUS_AUTO=0`.

## Problem

- **Type**: feature
- Owner's words: "as soon as a new ccx is running, it should self-register a bus. Then, in this case, if you have /repo open with an independent tmux session, CC sessions can automatically [talk to] one another through /bus."
- Goal: starting `ccx` (in tmux, one tmux session per repo) is the only step; every session is then reachable as `<profile>/<session>` (for example `home/pointer`) by every other live session, with no `/bus init`.
- Terms (see `glossary.md`): **soft switch** (`/repo switch`, same account only, moves the **active repo** pointer, never the cwd), **hard switch** (`/repo open`, a new tmux window; deferred by owner decision d100000033). This task makes the hard switch's receiving end possible; it does not build `/repo open`.

- Evidence (verified at `_bus/bus.sh` before this change): `bus_configured` was `[[ -n "$CCXP_BUS_NAME" ]] || [[ -f config.json ]]`, so a fresh profile returned silently from `bus_hook_start` and nothing registered.

## Context

### What exists today (read before designing)

- Registration already runs on every session start: `hooks/hooks.json` SessionStart `startup|resume` calls `_bus/bus.sh deliver --register` (then an async `watch`), and `startup|resume|clear` calls `_session/session.sh register`.
- The gate is `bus_configured` (`_bus/bus.sh`): without `CCXP_BUS_NAME` or `<profile>/ccxp-bus/config.json` every bus hook stays silent. That file exists only after the owner runs `/bus init <name>` once per profile. This is the one manual step in the way.
- Per-session addresses exist (T20261211-135660, T20261213-359208): address `<profile>/<anchor>`, one mailbox per session, `--to home/<label>` reaches one session of the same profile. The anchor comes from `CCXP_ANCHOR` (`ccx --anchor NAME`, task T20261213-375481 in the 75033us/pointer repo; referenced by id only), else the start repo's name.
- `prune` drops a dead session entry only after `retention_days` (14) without a heartbeat, so a crashed session stays in the registry for up to two weeks: `info` already hides a dead entry that is not an anchor of the profile and marks the rest `live:false`, and `send` to a dead address queues the note with a warning (`bus.sh:714`, deliberate).

## Solution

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

### Alternatives considered and rejected

- **Register from the `ccx` wrapper** (rejected): `ccx` execs `claude` and never sees the session id, the real pid or the resolved anchor, and a session started without `ccx` or resumed would need a second path.
- **Register every session, marker or not** (rejected by owner Q1): "only for ccx sessions"; a plain `claude` session stays inert.
- **Name the session after the tmux window or session** (rejected): mutable, not unique, may hold characters the address rejects; the anchor is the one name.
- **A new hook entry for auto-init** (rejected): the existing `deliver --register` hook is the place; every bus hook may create the config instead, which also removes the race with the async `watch`.

### How `/repo` uses it

- **Refused soft switch** (cross-account, per d100000033): the refusal (specified in T20261213-371253, not on main yet) will print `cd <path> && ccx --anchor <anchor>`. With this task the line adds `then reachable as <profile>/<name>`, and once that session is live the refusing session may `/bus send <profile>/<name>` a handoff note (only on the user's word, as `bus` requires).
- **Future hard switch** (`/repo open`, deferred; the tmux field and a wait-until-live primitive wait for it, owner Q3): a new tmux window would run `ccx --anchor <anchor>`; because ccx sessions self-register, the address `<profile>/<name>` is then reachable with no further step. Nothing for it is built here.
- The bus works across accounts and the soft switch does not; they stay separate. The bus carries notes, never a switch of repo or account.

### Decisions at drive time (d85: per-task decisions live in the task file)

- **Dead-session drop versus queue-on-dead**: drop dead entries with no unread note, anchored ones included (the Done criteria say so); a dead label with an unread note, or one no session has re-registered, still queues. Changes the documented "known but dead label is queued" only for an empty mailbox; the spec and `_bus/README.md` were updated (no existing test relied on it).
- **Warnings without `jq` or a bus folder**: the hand-built `systemMessage` (no `jq`) is printed by the start hook only and repeats per start (no stamp); other warnings are deduped through `<profile>/ccxp-bus/auto-warned`, which is created on demand.
- **Hook race**: every bus hook calls `bus_auto_init` (idempotent, `mv -n`), so the async `watch` that runs before `deliver --register` finishes creates the same config instead of exiting silently; no ordering change in `hooks.json`.
- **Name fallback**: `bus_name`'s fallback now shares `bus_folder_name` with the auto-init (a leading `.claude-` is dropped); an email-like folder gives no name.

## Root cause

- Not a defect: a missing step. `bus_configured` (`_bus/bus.sh`, file unchanged since the T20261123-352398 first version for this gate) keyed the whole bus on the owner running `init`; the per-session addresses of T20261211-135660 and T20261213-359208 made several sessions per profile normal, so the one manual step now blocks the common case.
- Deliberate at the time: the bus shipped as opt-in per profile (a work profile must not join silently); the marker keeps that property (only ccx sessions, opt-out available).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `_bus/bus.sh` | `bus_configured`, `bus_auto_init`, `bus_hook_start`, `bus_drop_dead_sessions`, `bus_cmd_init`, `bus_cmd_peers` | the whole change |
| `hooks/hooks.json` | `SessionStart` | unchanged; guarded by `tests/bus_hooks.bats` |
| `bus/SKILL.md`, `_bus/README.md`, `dev/docs/cross-account-bus-spec.md` | Self-registration | docs |
| `tests/bus_autoreg.bats`, `tests/bus_hooks.bats`, `tests/bus_names.bats` | new and extended | tests |

## Test plan

Checkboxes tick as each is verified; all in `bats`, temp profile folders, `CCXP_BUS_ROOT` and fake pids, never the real profile or `~/.ccxp`.

- [x] `tests/bus_autoreg.bats` (new, 23 cases):
  - `marker set: the SessionStart hook on an unconfigured profile writes config.json and registers the session`
  - `marker unset: an unconfigured profile stays inert`, `marker unset on a profile that was init-ed: registers and delivers exactly as before`
  - `profile name comes from the folder`, `an email-like folder name ...`, `a name another profile uses ...`
  - `a second start ... changes neither config nor registry, except last_seen`
  - `auto config matrix ...`, `init --off is refused on a config the owner made ...`, `only CCXP_VIA_CCX=1 counts as the marker`
  - `an existing config is never renamed and keeps allow_from and retention_days`, `CCXP_BUS_AUTO=0 and init --off keep a fresh profile inert ...`
  - `two sessions of one profile reach each other ...`, `allow_from listing only other profiles still admits the own profile's sessions`
  - `a dead session with no unread notes is dropped ...`, `a reused pid does not keep a dead entry alive`
  - `jq missing, an unsafe bus tree and a held lock each end in exit 0 within the timeout`, `registry and config hold no email, token or path ...`
  - `peers --json ...`, `peers on an unconfigured profile exits 3`
- [x] `tests/bus_hooks.bats`: the `SessionStart` entries keep their order, matchers and timeouts (no new hook entry).
- [x] `tests/bus_names.bats`: the folder-derived name passes the same validation as `init --name`; anchor, slot and address agree for an auto session.
- [x] Existing bus suites (`tests/bus.bats`, `bus_sessions.bats`, `bus_slots.bats`, `bus_names.bats`, `bus_hooks.bats`) stay green.
- [ ] CI (`tests`, `Markdown Lint`, `skill-quality`, `context-budget`) green on the PR.
- [ ] Post-merge, owner step: after `~/.local/bin/ccx` exports `CCXP_VIA_CCX=1` (companion in the pointer repo), start `ccx` on a fresh profile and check `bus.sh whoami` and `bus.sh peers` (not run here).

## Done criteria

- [x] A first ccx session (marker `CCXP_VIA_CCX=1`) on a fresh profile is registered by the SessionStart hook with no owner step: `bus.sh whoami` prints `<profile>/<anchor>`, `bus.sh info` shows it live: `tests/bus_autoreg.bats` "marker set".
- [x] Two live sessions of one profile send each other notes with `--to home/<anchor>`; `peers` lists both: `tests/bus_autoreg.bats` "two sessions of one profile reach each other" and "peers --json".
- [x] A dead session is gone from the registry at the next registration (`send --to` it is an unknown recipient unless its mailbox holds unread notes); a live one and any unread note are untouched: `tests/bus_autoreg.bats` "a dead session with no unread notes is dropped", "a reused pid".
- [x] A session without the marker on a fresh profile stays inert; an `init`ed profile behaves as before, marker or not: `tests/bus_autoreg.bats` "marker unset" (two cases), "only CCXP_VIA_CCX=1 counts".
- [x] Opt-out (`init --off`, `CCXP_BUS_AUTO=0`) works; a failure (unsafe tree, name clash, no `jq`, held lock) never fails the hook: `tests/bus_autoreg.bats` "CCXP_BUS_AUTO=0 and init --off", "jq missing, an unsafe bus tree and a held lock".
- [x] Docs updated: `bus/SKILL.md` (section 5), `_bus/README.md` (table, config, self-registration), `dev/docs/cross-account-bus-spec.md` ("Self-registration"). `glossary.md` untouched.
- [ ] The `/repo` refusal line `then reachable as <profile>/<name>` and its `tests/repos.bats` case: left to follow-up T20261214-240060 (the refusal landed on `main` during review and its file is being reshaped by T20261213-371253's sub-tasks; see Closed).

## Not in scope

- `/repo open` itself and any tmux control; cross-machine messaging; a daemon.
- Editing `glossary.md` (landed with PR #402) or the `ccx` launcher: the `CCXP_VIA_CCX=1` export is the companion task T20261213-104505 in the pointer repo (T20261213-375481, which added `--anchor`, is already Done).
- tmux pane or session fields and a wait-until-live primitive (deferred with `/repo open`).

## Closed (2026-12-14)

- Shipped in **PR #409** (`_bus/bus.sh`, `tests/bus_autoreg.bats`, docs); claim in PR #407.
- Met: every Done criterion except the `/repo` refusal line; verified by `bats tests/bus_autoreg.bats` (23 cases), the extended `tests/bus_hooks.bats` and `tests/bus_names.bats`, and the unchanged existing bus suites (113 cases green), shellcheck clean.
- External, not verified here: the end-to-end start of a real `ccx` session. The launcher side (`CCXP_VIA_CCX=1`) is merged in the pointer repo (PR #868); `~/.local/bin/ccx` still needs the owner's reinstall, after which `bus.sh whoami` and `bus.sh peers` in a fresh `ccx` session confirm it.
- Known limit (review finding, documented in the spec): `CCXP_VIA_CCX=1` is inherited, so a `claude` child process of a ccx session also self-registers; a launcher pid in the marker would close it, the owner chose the plain `1`.
- Not done: the `/repo` refusal line. The refusal (T20261214-664125) landed on `main` while this PR was in review, and `_repos/repos.sh` and `tests/repos.bats` are being reshaped by T20261213-371253's sub-tasks, so the one-line extension is filed as **T20261214-240060** instead of colliding with them.
- Quality regression (file_loc): `_bus/bus.sh` grows by about 125 lines (auto-init, dead-session drop, `peers`, `init --off`); the bus is one script by design, no split attempted in this change.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests were written right after the code in the same sitting (the new suite fails without the change: the first four cases and the drop cases)
- Verification (`ccxp-skills:verification-before-completion`): partial, evidence run by hand (bats suites, shellcheck, lints) before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see the PR comments
