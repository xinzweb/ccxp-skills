---
status: Done
estimation: 1
type: feature
source: Owner chat 2026-12-11 (two sessions on one profile); design written by job r945
related: T20261211-135660, T20261207-281855
depends_on: [T20261211-226150, T20261211-599533, T20261211-186336, T20261211-246068, T20261211-135660, T20261211-369114, T20261211-777743, T20261211-336874]
description: Design for a profile session registry so several live Claude Code sessions share one profile without mixing ledger rows, killing each other's jobs or losing the bus
claimed_by:
claimed_role:
---

# T20261211-307689: Profile supports multiple concurrent Claude Code sessions (session registry; ledger, bus, HUD scoping)

## TLDR

- **Type**: feature (umbrella; this file is the design, the eight sub-tasks are filed (see Sub-tasks))
- **Problem**: one profile runs two sessions (one per repo) but the ledger, the reconcile step and the bus treat the profile as one session.
- **Solution**: a per-session registry in the profile, keyed by repo; ledger rows and threads get a `repo` and a `session`, views and reconcile filter on them, the bus address becomes the session label.
- **Stays profile-wide**: decisions, authz, terms, rate limits, persona file; job and ref counters stay one global sequence, now allocated under a lock.
- **Owner decisions**: all nine answered 2026-12-11 (see Decisions); the bus task T20261211-135660 is sub-task 5.

## Problem

- Owner, 2026-12-11: "i need your help to build profile to support multiple CC sessions. Think about how this will impact the T20261211-135660 bus multi-session task".
- Setup that triggers it: one profile (`CLAUDE_CONFIG_DIR=~/.claude-home`) runs a session on one repo and a second session on another repo at the same time.
- Symptom 1, ledger bleed: every session reads the one profile ledger, so a Next item added for repo B shows in the repo A session. `ledger-read` has no repo notion (`hud/scripts/ledger.sh:202-237`), and `reply` and `thread list` take no repo filter (`hud/scripts/ledger.sh:1322-1334`).
- Symptom 2, bus off: the second session's bus is switched off with "one session per profile" (`_bus/bus.sh:204-206`, warning text at `_bus/bus.sh:484`; spec `dev/docs/cross-account-bus-spec.md:83`).
- Hidden symptom 3, reconcile kills foreign jobs: the persona reconciles every turn with the job numbers its own ListAgents shows alive (`agent-pairing/assets/ccxp-agent.md:25`, `:154`), and `reconcile` returns every running row not in that list (`hud/scripts/ledger.sh:1253-1286`). Session B therefore reports session A's live jobs as dead, and the persona's resume step can restart them.
- Hidden symptom 4, lost writes and reused numbers: `ledger-update` is an unlocked read-modify-write (`hud/scripts/ledger.sh:279-300`; header line "Not locked: concurrent writers are last-write-wins"). Two writers lose each other's rows, and two dispatchers can both start job r946; `start` of an existing number merges into the old row (`hud/scripts/ledger.sh:1222-1241`).
- Why it matters: the owner works on two repos in parallel on purpose, so each session must show only its own work and must never act on the other's.

## Context

- Builds on what exists:
  - Hooks already receive `session_id` on stdin (`_bus/bus.sh:463-468`); the HUD already keys its bus cache by it (`hud/scripts/hud-bus.sh:21-24`) and the last-input stamp is one file per session (`hud/scripts/last-input-hook.sh:57-68`).
  - A process-ancestry lookup of the `claude` process already exists (`_bus/bus.sh:172-181`), usable from a plain Bash call that has no hook JSON.
  - Locks: `_session/lock.sh` (noclobber lock file, stale break) is the shared primitive; decisions and authz already use it (`hud/scripts/ledger.sh:605-611`).
  - Decisions already carry `--scope global|repo:name` (`agent-pairing/decisions.md:16`), so the standing-rule side is half done.
- Related tasks: `T20261211-135660` (bus per-session address, depends on this design now), `T20261207-281855` (bus transport spike; not duplicated here).
- Evidence labels in this doc: "verified" = read in the cited file; "assumed" = not run, to be confirmed in the registry sub-task's first test.

## Inventory: profile-level shared state with 2+ sessions

Legend: SC = shared-correct (profile-wide on purpose), SS = needs session or repo scoping, RR = race risk (needs a lock or atomic claim). All paths are under the profile dir unless noted.

| State (file or script) | Behavior with 2+ sessions | Class | Anchor |
|---|---|---|---|
| Ledger job counter (`lifetime_jobs`, `next_job`) | One global sequence is right (numbers are never reused). Allocation is read then write with no lock: two dispatchers can pick the same number, and `start` then merges the two jobs into one row. | RR | `hud/scripts/ledger.sh:279-300`, `:1222-1241` |
| Ledger running rows | No owner field. Rows from all sessions render in every session; WORKING (N) counts all. | SS | `hud/scripts/ledger.sh:202-237`, `hud/scripts/hud-lib.sh:408` |
| Ledger `reconcile` | Compares all rows to the caller's own alive list, so it reports another session's live jobs as dead (and a resume could duplicate them). | SS (worst) | `hud/scripts/ledger.sh:1253-1286`, `agent-pairing/assets/ccxp-agent.md:154` |
| Ledger Next, Done (last 20), Parked | No repo field; an item for repo B appears in A. The 20-item Done cap is shared, so a busy repo evicts the other's history. | SS | `hud/scripts/ledger.sh:383-418` |
| Ledger threads and `thread default` | No repo field. `default` returns exit 3 when several threads wait on you, which two repos make normal. | SS | `hud/scripts/ledger-threads.sh:285-292` |
| Ledger write path (all subcommands but `context set`, decisions, authz) | Unlocked; last write wins; the md view is re-rendered from whichever write was last. | RR | `hud/scripts/ledger.sh:276-300`, header "Not locked" |
| Ref counters n, s, k (`ref next`) | Global is right; the unlocked increment can issue the same ref twice. | RR | `hud/scripts/ledger.sh:1360-1373` |
| Prompts dir `ccxp-prompts/N.md` | Keyed by global job number, so safe once numbers are unique. | SC after fix | `hud/scripts/ledger.sh:513-534` |
| Context dir `ccxp-context/` | Names carry global refs (n, r, k), so files do not collide. | SC | `hud/scripts/ledger.md` "Context file naming" |
| Start log `ccxp-ledger-starts.log` | Append-only; `stats` (24 h vs lifetime) becomes profile-wide, which is fine as a profile number. | SC | `hud/scripts/ledger.sh:126-150` |
| Decisions log (`ccxp-decisions.json`) | Locked read-modify-write already; entries have a `global` or `repo:name` scope. Owner rules apply in every session. | SC (add repo filter on display) | `hud/scripts/ledger.sh:601-633`, `agent-pairing/decisions.md:27` |
| Authz list (`ccxp-authz.json`) | Locked, atomic; the owner's typed words, apply everywhere. | SC | `hud/scripts/ledger.sh:933-1013` |
| Terms (`wtf.json`) | Atomic temp-file write but "Not locked: last write wins"; two sessions capturing a term at once can drop one. Rare. | SC (RR minor) | `agent-pairing/scripts/terms.sh:48` |
| Bus `agents.json` | One entry per profile name with one `pid`/`session`; a second live session is refused. | SS | `_bus/bus.sh:195-217` |
| Bus inbox, cursor, locks, watcher pid | One inbox, one cursor, one watcher per name; two sessions would split or double-deliver notes. Locks themselves are correct. | SS | `_bus/bus.sh:303-352`, `:522-533` |
| HUD caches (`state/hud-cache`, `hud-ci`, `hud-queue`, trend) | Keyed by repo root, workflow, or profile plus session id; written temp file then `mv`. | SC | `hud/scripts/hud-lib.sh:186-195`, `hud/scripts/hud-ci.sh:128`, `hud/scripts/hud-bus.sh:21-24` |
| HUD `rate-limits.json` | One account, one limit: profile-wide on purpose. | SC | `hud/scripts/hud-rate-cache.sh:10` |
| HUD last-input stamp | One file per session id. | SC | `hud/scripts/last-input-hook.sh:57-68` |
| Autopilot state | Already per repo: `dev/.autopilot-state.json` in the clone, own lock. Two sessions in different repos do not touch each other. | SC | `autopilot/scripts/autopilot-state.sh:122-124`, `:204` |
| Rituals and routines markers | Per repo key, generation claims created with O_EXCL; exactly one session wins. | SC | `agent-pairing/scripts/ritual-due.sh:1-30` |
| Alerts check (`ccxp-alerts/last-check`, `last-seen`) | Profile-wide Slack channel on purpose, but the rate-limit check is read then write: two sessions can both pass and dispatch the same alert (the "has a reply" check softens it). | RR | `agent-pairing/scripts/alerts-due.sh:62-82` |
| Idle wake (`ccxp-idle/next-at`) | One pending-wake record per profile, but `ScheduleWakeup` belongs to one session (assumed): session B sees "a wake is pending" and never arms its own. | SS | `agent-pairing/scripts/idle-wake.sh:26`, `:66`, `:94` |
| Persona refresh hook | Rewrites the shared `agents/ccxp-agent.md` and `ccxp-persona-check.json` (temp file + `mv`); two sessions starting together can both refresh and leave two `.bak` copies. Idempotent by content hash. | SC (RR minor) | `hooks/persona-check.sh:35-72` |
| Rule-book pending stamp | `marker.surfaced` is one file: the first session to see "export pending" hides it from the others. | SS (minor) | `agent-pairing/scripts/rulebook-pending.sh:51-57` |
| Claimant id (`cc1-machine:path-hash`) | Derived from the clone path, so two sessions in different clones differ; two in one clone collide (already forbidden by convention). | SC | `_session/claimant-id.sh:1-30` |

## Solution

### 1. Session identity layer: `ccxp-sessions/`

- **Storage**: one file per session, `<profile>/ccxp-sessions/<session_id>.json`, mode 600, written atomically (temp file + `mv`).
  - Why a directory and not one `sessions.json`: heartbeats run on every prompt, and a single shared file would make every heartbeat a locked read-modify-write; one owner per file needs no lock, only label allocation does.
- **Record**: `{"schema":1,"session":"id","label":"ccxp-skills","repo":"xinzweb/ccxp-skills","cwd":"/abs/path","pid":1234,"pid_start":"Fri Dec 11 09:00:00 2026","started_at":"...","last_seen":"...","aliases":["older-session-id"]}`.
- **Register** at SessionStart (`startup|resume`), **heartbeat** (`last_seen`) at UserPromptSubmit and Stop; the same hook entries that call `bus.sh deliver` today (`hooks/hooks.json:20-35`, `:60-67`) call `session.sh touch`.
- **Label**: repo basename; when another live session has the same repo, add a numeric suffix (`shop-api`, `shop-api-2`), allocated under `ccxp-sessions/.lock` (`_session/lock.sh`) and never changed for the life of the session.
- **Live** = pid alive and `pid_start` matches (guards pid reuse). Dead records older than 7 days are swept at register time.
- **`/clear` and `/resume`** change `session_id` under the same process; a record with the same pid and cwd is updated in place and the old id is kept in `aliases` (the same rule as `_bus/bus.sh:203`).
- **Resolve** (`session.sh whoami`), first hit wins:
  1. `CCXP_SESSION` in the environment (jobs launched by the dispatcher pass it; `job-launch.sh --env` already exists).
  2. `session_id` in hook JSON.
  3. Process ancestry to the `claude` pid, then the record with that pid (the walk in `_bus/bus.sh:172-181`).
  4. The git repo of the cwd, when exactly one live session has it.
  5. None: behave as today (unscoped, sees everything). That is also the single-session and old-plugin path.
- **Repo name** comes from the `origin` remote (`owner/name`), else the directory name. Detached jobs run in a non-git directory by design (`agent-pairing/bg-jobs.md:60`), so they must inherit `CCXP_SESSION`, not derive the repo from cwd.

### 2. Profile-wide versus session or repo scoped

| Stays profile-wide (applies in every session) | Becomes scoped |
|---|---|
| Decisions (global ones; `repo:name` ones show only in that repo's session), authz, terms, rule book | Ledger running rows: `session`, `repo` |
| Job, ref and decision counters (one sequence, allocated under the lock) | Ledger Next, Done, Parked: `repo` |
| Rate limits, persona file, `ccxp-context/`, `ccxp-prompts/`, start log and `stats` | Threads: `repo` (empty = cross-repo, shown everywhere) |
| Alerts watch (one session at a time, see 5) | Idle-wake pending record: per session |
| | Bus address: per session (see T20261211-135660 note) |

### 3. Ledger changes (schema 5)

- **New fields**: `repo` and `session` (session id) plus `session_label` for display on running rows; `repo` on next, done, parked and threads. Written from `session.sh whoami` at `start`, `next add`, `park`, `thread add`.
- **Default view**: `reply`, `render`, `show`, `thread list`, `check` and the HUD jobs cell filter to rows whose `repo` equals this session's repo or is empty (cross-repo or not yet assigned).
  - A footer line gives the rest: `+4 in other sessions (shop-api: 3 next, 1 running)`.
  - Flags: `--repo name`, `--all`, `--mine` (default when two or more sessions are live).
  - With one live session or no registry the output is byte-identical to today, no footer.
- **`check`** must use the same filtered view, otherwise every draft reply reports the other repo's items as MISSING.
- **`thread default`** counts waiting threads inside the scope, so two repos each with one waiting thread no longer give exit 3.
- **Reconcile safety**: `reconcile --alive` only considers rows whose `session` is the caller's. Rows of another live session are skipped and counted ("3 rows belong to live session shop-api, not touched"). Rows whose session is dead are orphans: reported only to a session on the same repo (or shown, never auto-resumed, when none is live). Rows with no `session` (legacy) are reported only when no other session is live, which is today's behavior.
- **Locking**: every ledger write goes through `ledger-with-lock "$(ledger-file).lock"` (the helper already exists, `hud/scripts/ledger.sh:605`). New `ledger.sh job next` reserves the next job number under that lock and writes a placeholder; the persona uses it instead of reading `next_job` from `show`. `ref next` is already a read-modify-write and gets the same lock. Renders stay best-effort.
- **Done cap**: keep 20 per repo rather than 20 overall, so one busy repo does not evict the other's history.

### 4. Migration of the existing ledger

- Schema 4 files load unchanged (as v3 did): `ledger-read` fills `repo: ""`, `session: ""` for every old row; the first write backs up to `.bak-<UTC>-<pid>` through the existing migrate-backup path (`hud/scripts/ledger.sh:266-277`, which today keys on `schema == 4` and must key on 5).
- `ledger.sh scope-migrate [--dry-run]` (explicit, idempotent) infers `repo` per row, in this order:
  - the first `file://` line of the context file, matched to a repo from the `/repo scan` registry (`_repos/`), because Next-item contexts start with the source task path (`hud/scripts/ledger.md` "Context file naming");
  - the `t<taskid>` in the context file name, looked up in each known repo's `dev/TODO/` and `dev/JOURNAL/`;
  - otherwise left empty and printed, for the owner to assign with `ledger.sh scope n12 repo`.
- An empty `repo` row stays visible in every session, marked `(unscoped)`, so nothing disappears silently.
- Running rows of a pre-registry session stay `session: ""` and follow the legacy reconcile rule above.
- Rollback: restore the `.bak` file; a schema 4 script ignores the extra fields (assumed from the `//` defaults in `ledger-read`; to be tested).

### 5. Other state, short decisions

- **Alerts check**: single duty owner. `alerts-due.sh check` runs only in the oldest live session (registry `started_at`); others return "not due". Replaces the racy read-then-write window.
- **Idle wake**: `next-at` becomes `ccxp-idle/<session label>/next-at`; each session arms its own wake.
- **Rule-book surfaced stamp**: per session id.
- **Persona refresh and terms**: wrap the write in one lock file each (small, can ride with the registry task).
- **HUD**: a chip with the session label and `+N other sessions` when more than one is live; the jobs cell shows this session's count, with the profile total in the detail view.

### 6. Impact on T20261211-135660 (bus)

- The registry is the address book the bus lacks: the bus asks `session.sh list` instead of keeping its own one-pid-per-name `agents.json` entry.
- Option A (per-session sub-address) maps directly: address = `profile/label` (`main/ccxp-skills`, `main/shop-api`), label from the registry, inbox `inbox/main/shop-api.jsonl`.
  - Recommended: A, with bare `--to main` delivered to the profile's oldest live session (the "primary") unless the owner chooses broadcast.
- Option B (one shared inbox) conflicts with the scoping above: a note for the shop-api repo could be consumed by the ccxp-skills session. Not recommended.
- Option C (built-in messaging for same profile) stays a fallback only: it does not cover a session that has no ListAgents entry, and it leaves the bus off in the second session, which is the reported bug. Not recommended as the main path.
- Registration stops being the guard: the one-live-session check (`_bus/bus.sh:204-206`) becomes "label taken by a live pid", which the registry's label allocation already answers.

### Alternatives considered and rejected

- **One shared `sessions.json`**: rejected; every heartbeat becomes a locked write on a hot file (see 1).
- **Separate ledger file per session**: rejected; job numbers, refs and Next items must survive a session, the HUD and `render` read one file, and merging per-session files is the same filter with more moving parts.
- **Separate profile per repo** (what the owner avoids by sharing `~/.claude-home`): rejected; decisions, authz, terms and plugins are meant to be shared.
- **Filter by cwd git repo only, no registry**: rejected; detached jobs run in non-git directories, a repo can have two sessions, and the bus needs a live-session list anyway.
- **Hide other sessions' rows entirely**: rejected; a "+N from other sessions" count keeps the owner aware of the whole profile.

## Sub-tasks (filed 2026-12-11, in build order)

| # | Task | Est | Depends on |
|---|---|---|---|
| 2 | T20261211-226150 Ledger locking: lock all writes, `job next`, `ref next` under lock | 1 | none (ships first) |
| 1 | T20261211-599533 Session registry: `_session/session.sh`, hook entries, bats tests | 2 | none |
| 3 | T20261211-186336 Ledger scoping (schema 5) and reconcile safety; Done cap per repo | 2 | 1, 2 |
| 4 | T20261211-246068 `reply` and `thread` filters: `--repo`, `--all`, footer, `thread default` in scope | 1 | 3 |
| 5 | T20261211-135660 Bus on the registry: per-session address, bare name = oldest live session, `info` lists sessions | 3 | 1 |
| 6 | T20261211-369114 HUD session view: label chip, per-session jobs cell, `+N other sessions` | 1 | 1, 3 |
| 7 | T20261211-777743 Migration: `scope-migrate`, `scope` command, backup, rollback test | 1 | 3 |
| 8 | T20261211-336874 Small scoping fixes: idle wake, rule-book stamp, alerts duty owner, persona and terms locks | 1 | 1 |

- Rough total: 11 points across 8 tasks; 2 alone removes the data-loss risk and can ship before anything else.
- Backward compatibility: no registry file or one live session means unscoped output identical to today, and an old plugin copy reading a new ledger ignores unknown fields (assumed, test in 3).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/scripts/ledger.sh` | 202-300, 1206-1286, 1322-1334, 1360-1373 | read, unlocked update, start, reconcile, reply, ref next |
| `hud/scripts/ledger-threads.sh` | 285-292 | `thread default` |
| `_bus/bus.sh` | 172-217, 463-486 | session pid, claim, hook start |
| `dev/docs/cross-account-bus-spec.md` | 74-83 | one live session per name |
| `agent-pairing/assets/ccxp-agent.md` | 25, 153-154 | job start line, per-turn reconcile |
| `agent-pairing/scripts/idle-wake.sh`, `alerts-due.sh` | 26-94, 62-82 | profile-wide wake and alert state |
| `hooks/hooks.json` | 3-35, 60-67 | where register and heartbeat attach |
| `hud/scripts/hud-lib.sh` | 397-420 | HUD ledger read |

## Root cause

- The profile directory was treated as the identity of "one session": the ledger, the bus name and the idle-wake record all live at profile level with no session or repo key (`hud/scripts/ledger.sh:59-72` schema has neither; `_bus/bus.sh:195-217` keys on profile name).
- Git archaeology was not run; the one-session assumption is stated in the spec (`dev/docs/cross-account-bus-spec.md:83`) and the unlocked-writer note in the ledger header, so both look deliberate for the one-session case rather than oversights.

## Test plan

- [ ] Registry unit tests (bats): label suffix for two sessions on one repo, pid reuse, `/clear` alias, sweep, whoami fallbacks in order.
- [ ] Ledger bats: two scripted writers racing `job next` and `next add` lose nothing and issue unique numbers.
- [ ] Ledger bats: reconcile with session A's rows and session B's alive list returns nothing for A.
- [ ] Migration bats: schema 4 fixture with invented rows (a shop-api-like repo B item and a ccxp-skills-like repo A item) is filtered per session; unscoped rows show in both.
- [ ] Single-session golden test: `reply`, `render`, `show` output unchanged with no registry.
- [ ] Manual end-to-end after merge: two real sessions on one profile, check the HUD chip, `reply`, and a bus note to each label.

## Done criteria

- [ ] Registry exists and is used by ledger, bus and HUD: `_session/session.sh` and `tests/session_registry.bats` (sub-task 1).
- [ ] Reconcile never reports another live session's job: `tests/ledger.bats` reconcile case (sub-task 3).
- [ ] Concurrent `job next` is collision-free: `tests/ledger.bats` race case (sub-task 2).
- [ ] Default views show only this repo plus the `+N` footer: `hud/scripts/ledger.sh` reply path and `tests/ledger.bats` (sub-tasks 3 and 4).
- [ ] Bus works per session: T20261211-135660 done criteria and `tests/bus.bats` (sub-task 5).
- [ ] Existing ledger migrated without loss: `tests/ledger.bats` migration case plus the `.bak` check (sub-task 7).
- [x] Owner answered the open questions: Decisions section above, 2026-12-11.

## Decisions

Owner, 2026-12-11 (n179): "n179 all recommended". All nine questions resolved as the recommendation; no open questions remain.

- Q1 label for two sessions on one repo: repo name plus `-2`, then `-3` (decided).
- Q2 rows whose owning session died: adopted by the next session on that repo; reconcile then applies to them (decided).
- Q3 legacy rows without repo or session: shown once in every session, then backfilled by repo from the title or context path (decided).
- Q4 default view with several sessions: own repo plus a "+N in other sessions" footer (decided).
- Q5 Done history cap: per repo (decided).
- Q6 cross-repo threads and Next items: allowed, shown in every session whose repo they name (decided).
- Q7 Slack alerts check: run by the oldest live session (decided).
- Q8 per-repo authz override: not now, authz stays profile-wide (decided).
- Q9 bus: a bare profile name (`--to home`) goes to the oldest live session; option A (address `profile/label`) is chosen for T20261211-135660 (decided).

## Closed (2026-12-12)

- All eight sub-tasks are done; shipped in PR #198/#200 (the design and the bus groundwork), #261 (session registry), #263 (ledger scoping), #265 (reply and thread filters), #267 (bus per session), #269 (HUD session view), #271 (scope-migrate) and #273 (small scoping fixes: idle wake, rule-book stamp, alerts duty owner, persona and terms locks).
- Alerts duty: exactly one session owns it, the oldest live one (rule in T20261211-336874's design).
- Not yet in effect: the hooks and new commands take effect after the next plugin release.
- Owner steps still open:
  - Run `ledger.sh scope-migrate --apply` on the real ledger (dry run first).
  - Run the two-session end-to-end check on one real profile: HUD chip, `reply`, a bus note to each label.
- Follow-ups filed: none.

## Skills invoked

- `new-task`, `stage`, `design-score` (this design); `gcpr` and `address-pr` for the PR.
