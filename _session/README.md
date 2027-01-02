# `_session/` — cross-session coordination

This lib provides several things, with deliberately different semantics:

1. **Project board mirror** (`status.sh`, `set-pr-ref.sh`) — task-keyed, written to the **Project V2 board**. Pure visualization: best-effort writes, no locking, no `/task next` impact. Documented immediately below.
2. **On-main task-claim lock** (`task_claim.sh`) — the durable cross-session claim, written to the task file's `claimed_by` frontmatter and arbitrated atomically by the merge-to-`main`. This is the authoritative "who owns this task" lock; the `sync-tasks` workflow projects it onto the board. See [Task-claim lock](#task-claim-lock-task_claimsh--on-main-authoritative) below.
3. **PR ownership — DERIVED from the task claim** (`task_claim.sh pr-owner`). A PR is owned by whoever owns the **task it implements**; there is no separate per-PR ownership state. This replaced the old PR-resident `cc-owned` label + marker comment (`pr_owner.sh`), whose stranded markers under dead sessions were the recurring pain (T20260622-404636). See [PR ownership](#pr-ownership-derived-from-the-task-claim) below.
4. **Task attribution by location** (`attribution.sh`) — a read-only *consumer* of the `claimed_by` data (no writes, no locking). It buckets task counts by the claimant identity over a window and labels each location `ccxp` / `interactive` / `unattributed`, for the ccxp Phase 1.3 standup section that measures autonomous-vs-interactive throughput (T20260624-313487). Completed tasks recover their (close-time-cleared) `claimed_by` from git history; classification keys on `ATTRIBUTION_CRONTAB_CCXP_PATHS`. See its script header for the API.
5. **Lint-frozen pick-path probe** (`lint_frozen.sh`) — a read-only probe used by `/task next` (step 4 exclude) and `/drive` (Phase 1 claim guard) to skip tasks whose *current* frontmatter already fails the changed-mode `Lint task frontmatter` check (the [T20260626-353630] schema-fork class), so the picker never recommends — and `/drive` never opens an un-mergeable claim PR for — a task it could only abandon at claim time (T20260629-185057). `lint_frozen_is_frozen <file> [repo]`: return `0` = frozen, `1` = claimable (lint-clean **or** unclassifiable — the inverted fail-safe vs the IPM drain gate, so it never hides pickable work). Reuses the `lint_tasks.py --changed` primitive (override path via `LINT_TASKS_PY`; `LINT_FROZEN_IDS` is the hermetic test hook). Pick-path analogue of the drain-gate exemption `_ipm_drain_is_lint_frozen` (build-pipeline, T20260628-951477); becomes a no-op once T20260626-353630 lands. See its script header for the API.
6. **Session registry** (`session.sh`) — one record per live Claude Code session in `<profile>/ccxp-sessions/<session_id>.json` (T20261211-599533, design in T20261211-307689). `register` (SessionStart hook) and `touch` (UserPromptSubmit and Stop hooks) fail open: silent, exit 0, bounded waits, no network. `whoami` resolves the caller (`CCXP_SESSION`, hook session id, process ancestry, cwd repo when unique, else none); `list` and `sweep` are for people and later consumers (ledger scoping, bus, HUD). Label = repo basename, `-2` and `-3` for further live sessions on one repo; live = pid alive and `pid_start` matches; `/clear` keeps the old id in `aliases`; dead records older than 7 days are swept at register time. Tests: `tests/session_registry.bats`.
   - **Slots** (T20261212-235218, design T20261212-144625): the record carries `slot` (= label). With the flag file `<sessions>/.isolation` on, `register` creates `<sessions>/<label>/` and `slot` / `ledger-file [--hook] [--fail-open]` resolve a caller's folder and ledger (`CCXP_LEDGER_FILE`, then `CCXP_SESSION`, hook session id, ancestry; an unresolvable caller with slots present exits 3, or gets an empty `.none` path with `--fail-open`). Flag absent: legacy path, no folders. Tests: `tests/session_slots.bats`.
   - **Anchors** (T20261212-574891, design T20261212-346166): the label is the session's chosen name, the anchor: `CCXP_ANCHOR=<name>` (or `register --anchor`), else the one already bound to the process, else the start folder's repo name (basename outside a repo), lowercased to the key. Names: lowercase letters, digits, `-`, at most 32 (T20261213-359208): the anchor IS the slot folder name and the bus address slug, one name for all three, so two names can never collide on the bus. An older record may keep a legacy name until it is renamed (`bus.sh whoami` says when the address differs from the slot). One live session per anchor: a second asking for a held anchor is not bound (record `anchor` empty, label `unanchored-<pid>`, `anchor_status: refused`) and `register` prints a warning with the free anchors (stdout of a SessionStart hook reaches the session); a nested `claude` of the holder joins it (`child_of`). The record also has `active_repo` (written by `/repo switch`, sub-task 3). `session.sh anchor [NAME]` prints or renames (slot folder moved under the ledger lock, old name kept in `aliases`); `/session anchor` wraps it. `register` (SessionStart, matcher `startup|resume|clear`, so `/clear` re-binds the same anchor under the new session id) appends `export CCXP_SESSION=<anchor>` to `CLAUDE_ENV_FILE` (T20261212-235846; a refused session appends `unset CCXP_SESSION` instead), so every Bash command the agent runs, `ledger.sh` and `ledger.sh file` included, resolves the anchor first and the job hand-off carries it with no persona change; other hooks and the statusline do not see the variable and keep resolving through the registry. Tests: `tests/session_anchor.bats`, `tests/session_start_hook.bats` (fake `CLAUDE_ENV_FILE`).
   - **Migration** (T20261212-295227, `migrate-isolation.sh`): the owner's one-time move of the profile ledger into slots. `session.sh migrate-isolation --dry-run` classifies every row by content (repo field, then task ids, repo paths, slugs and names in the context file and text; placed only when exactly one registered repo is named), prints the table and writes `<sessions>/migration-review.md` (unplaced rows, each with a `slot:` answer: a label or `skip`); `--apply` backs the ledger up (`.bak-<UTC>-<pid>`), writes each `<sessions>/<label>/ledger.json` (the slot with the most rows keeps its refs and counters, others renumber with the old ref in the row's `aliases`), writes the flag, then renames the old ledger and its `.md` to `*.migrated-<date>`; it refuses while an unplaced row is unanswered and does nothing once the flag exists. `--rollback` restores the renamed files and moves the flag and the slot ledgers aside (`*.rolled-back-<ts>`). Old-plugin stray ledger: `ledger.sh` warns on stderr when `<profile>/ccxp-ledger.json` exists next to the flag (an old plugin copy is writing the legacy file); update or stop that copy, move its rows with `ledger.sh move`, trash the file. Tests (scratch dirs only): `tests/session_migrate_isolation.bats`. Answers (T20261213-256493): `session.sh migrate-isolation --answer <key> <slot|skip>` records one answer verbatim under a lock in the review file and `<sessions>/migration-answers.tsv`; a recorded answer wins over the classifier at apply (also for a row the classifier places), survives every later `--dry-run` and `questions`, and is kept (listed as "no longer in the ledger") when its row leaves the ledger, so answering a hub anchor such as pointer is never replaced by a member repo slot. Parallel answers serialize on `<sessions>/.migration-review.lock`.
   - **Slot merge** (T20261213-256493, `merge-slot.sh`): `session.sh merge-slot <from> <into> [--dry-run]` folds one slot folder into another. It takes both ledger locks, copies both ledgers to `<ledger>.bak-merge-<UTC>-<pid>` first, then moves threads, Next, parked, done and queued rows: Next and parked get new refs after `<into>`'s counters with the old ref kept in `aliases`, a thread slug `<into>` already has becomes `<slug>-merged`, `sN` aliases are renumbered, links to jobs are dropped, done rows are appended unchanged, queued jobs keep their order and take their saved prompts, checks and tries (a job number `<into>` has used becomes the next free one). It refuses when `<from>` has running jobs, a queued job without its saved prompt, is a live session's anchor or this session's `CCXP_SESSION`, is `<into>`, or was already merged (marker `<from>/.merged-into`); it verifies the written ledger, leaves `<from>` in place for the owner to trash (`trash.sh`), and `--dry-run` prints the old -> new ref map and writes nothing. Tests: `tests/session_merge_slot.bats`.

> **Note:** the legacy *soft session-visualization* layer (`claim.sh` / `heartbeat.sh` / `read.sh` / `release.sh` / `prune.sh`, plus the 4 Project fields `machine` / `clone_path` / `cc_session_id` / `last_heartbeat`) was **retired** (T20260616-308030) in favor of the on-main `claimed_by` lock projected by `sync-tasks`. It had no reader and required a token the cron lacks. The Project Status mirror, PR-ref annotation, and identity helpers below survive it.

## Project board mirror (Project V2)

Lets `/drive` and `/pr address` reflect a task's **stage** (Status) and its **task→PR mapping** (issue-title suffix) onto the Project board, for human-visible coordination. Pure visualization — no decision-making, no locking, no `/task next` impact.

The task's **Status** single-select is mirrored from the task file's frontmatter `status:` by `status.sh` (Open/Design/In Progress/Review/Blocked/Parked/Done). Writes are best-effort, failures are logged and ignored — the frontmatter `status:` (and, on `main`, the `sync-tasks` projection) remains the source of truth.

Separately, the task's **issue title** (which the Project item inherits) gets a `(<repo>#<num>)` suffix appended by `set-pr-ref.sh` when a PR opens, e.g. `T20260510-285938: … (ccxp-skills#37)`. The `<task-id>:` prefix is preserved, so the title-prefix lookup keeps working. It is *not* cleared on close — the task→PR mapping stays as a permanent annotation.

## Scripts

| Script | Purpose | Cost |
|--------|---------|------|
| `status.sh <task-id> <value>` | Set the Project `Status` single-select (Open/Design/In Progress/Review/Blocked/Parked/Done). Mirrors the task file's frontmatter `status:` to the board. | 4-5 GraphQL calls |
| `set-pr-ref.sh <task-id> <pr-url-or-shortform>` | Append `(<repo>#<num>)` to the task's issue title (which the board inherits) so the task→PR mapping is visible at a glance. Idempotent. | 1 walk + 1 mutation |
| `pr_task_id.sh <pr-number>` | Echo the task ID for a PR (branch name → body `Task:` link → commit-message fallback) or empty. No mutations. | 1-3 `gh pr view` calls |

All `source` `_lib.sh` for shared GraphQL plumbing and identity helpers.

## Configuration

Env vars consumed by `_lib.sh` (all optional except auth):

| Variable | Default | Purpose |
|----------|---------|---------|
| `PROJECT_OWNER` | *(none — required)* | Org login owning the Project V2 board. No adopting-team default is baked in; set via `~/.claude/.env`. Unset means the Project-board mirror is a no-op — the task file's `status:` frontmatter stays the source of truth. |
| `PROJECT_NUMBER` | *(none — required)* | Project V2 number. Same resolution/degrade as `PROJECT_OWNER` above. |
| `SESSION_TOKEN` / `PROJECT_PAT` / `GH_TOKEN` | (one required) | Token with org-level `Projects: Read and write` |
| `CLAUDE_CODE_SESSION_ID` | (runtime-provided) | Falls back to `~/.claude/state/session-id` if unset |

## Failure mode

Every Project-mirror operation is best-effort:

- Token missing → log + continue (caller doesn't see an error)
- Network failure → log + continue
- Project item not found for the task ID → log + continue

This is **soft visualization**, not hard coordination. A Status mirror that didn't get written is a visualization gap, not a correctness gap.

The actual coordination invariant is the on-main **task-claim lock** (`task_claim.sh`, below) — durable, projected onto the board by `sync-tasks`.

## PR ownership: derived from the task claim

PR ownership is **not tracked separately** (T20260622-404636). A PR is owned by whoever owns the **task it implements** — that task's `claimed_by: cc1-<machine-id>:<path-hash>` on `main` (the lock below). There is no PR-resident marker. `task_claim.sh pr-owner <pr>` resolves PR → task → `claimed_by` and answers "may I drive this PR?":

| Output | Meaning |
|--------|---------|
| `mine` | this (machine, clone) agent holds the PR's task — proceed |
| `free` | the task is unclaimed — proceed |
| `untracked` | the PR maps to no task (`fix/*` branch, no `Task:` link) — no cross-session task to coordinate on, proceed |
| `owned:<by>` | a **different** agent holds the task — defer; do not drive or merge |
| `unknown` | the task file couldn't be resolved (network / not found) — **fail-safe: defer**, never a silent merge |

Resolution reads the **authoritative `main` value** over the GitHub API (`contents?ref=main`), so it works cross-repo (the task lives in the hub repo; the PR may be in a target repo, located via the PR body's `Task:` link) and never trusts a possibly-edited branch copy.

**Why this replaced the old `cc-owned` marker.** The retired `pr_owner.sh` kept a PR-resident `cc-owned` label + hidden marker comment per *session*. When the owning session died holding it (crash / kill / reboot), the marker stranded a green, merge-ready PR and blocked every other session until a human cleared it by hand — recurring on #1361/#1326/#1386/#1524. The "obvious" fix (detect the dead owner and take over) needs a reliable per-session liveness probe, which **is not feasible on stable signals** (an idle session keeps its `CLAUDE_CODE_SESSION_ID` in no persistent process; see the T20260622-404636 JOURNAL). Deriving ownership from the task removes the second ownership state entirely, so there is nothing to strand:

- **One ownership concept, on `main`.** The task claim is durable, GitHub-persisted, and atomically arbitrated by the merge — the same lock `/drive` Phase 1 already takes.
- **A dead owner's claim self-clears.** Same (machine, clone) agent: its next pickup runs `release-others` (release-on-pickup) and frees the stale claim. Foreign dead agent: the [reclaim sweep](#reclaiming-dead-claims) frees it once the claim is stale (open PRs are reclaimed by **PR-activity** staleness, not main-branch commits — T20260622-404636).
- **No heartbeat, no explicit PR release.** Ownership is set at task-claim time and released at task close (`task_claim.sh release`); `/pr address` only *reads* it.

**Caveat (load-bearing):** because the agent identity is the (machine, clone) pair, two sessions sharing a clone are indistinguishable. The cron-vs-human anti-steal (the failure mode the old per-session marker guarded) now rests on the **one-session-per-clone** convention — cron, interactive, and `/tmp` cross-repo clones are distinct paths. Keep them distinct.

## Integration points

| Skill | Phase | Call |
|-------|-------|------|
| `/drive` | Phase 1 (after picking task) | `status.sh <task_id> Design` |
| `/drive` | Phase 7 (close) | `status.sh <task_id> Done` |
| `/pr land` | Step 6.6 (after `gh pr create`) | `pr_task_id.sh` → `set-pr-ref.sh <task_id> <pr-url>` |
| `/pr address` | Start (after PR identified via `pr_task_id.sh`) | `status.sh <task_id> Review` + `set-pr-ref.sh <task_id> <pr-url>` |
| `/pr address` | End (post-merge) | `status.sh <task_id> Done` |
| `/ipm` | Step 3 (design pass produces Design section) | `status.sh <task_id> Design` |
| `/pr address` | §1.6 (start, before any PR work) | `task_claim.sh pr-owner <pr>` → `mine`/`free`/`untracked` proceed; `owned:*`/`unknown` defer |
| `/drive` | Phase 1 (claim PR, peer mode) | `task_claim.sh read\|reclaimable\|release-others\|acquire <id>` (release-others before acquire = release-on-pickup); Phase 7 `task_claim.sh release <id> <status>` |
| `/ccxp` | Phase 0 tick | `reclaim_sweep.sh --apply` → free foreign dead-agent claims (incl. abandoned open-PR tasks) |

## Task-claim lock (`task_claim.sh`) — on-main, authoritative

The durable "who owns this task" lock. Unlike the Project-board mirror above, it does NOT live on the board: it lives in the task file's `claimed_by: cc1-<machine-id>:<path-hash>` frontmatter, and the **merge-to-`main` arbitrates it atomically** — two sessions racing for the same task collide on the `claimed_by:` line, and the loser's claim PR fails to merge. The `sync-tasks` workflow projects this on-main state onto the Project board (an opaque TEXT field — format-agnostic), so the board reflects the real claim without any board-side write.

**Claimant identity = `cc1-<machine-id>:<path-hash>`** (e.g. `cc1-a1b2c3d4:9f8e7d6c5b4a3210`), still the (machine, clone-path) pair semantically — **not** a per-invocation session id (`T20260615-169917` retired the old `<sid>@<machine>`). It is stable across CC invocations in the same clone (one clone = one session), so a new `/drive`/ccxp run is the *same* claimant and supersedes its own prior claim instead of stacking. Legacy `<sid>@<machine>` claims still parse and defer (never stolen); they age out via the reclaim sweep / `release`. This same identity now also defines **PR ownership** (a PR is owned by the agent holding its task — T20260622-404636); `session_cc_session_id` survives in `_lib.sh` only as a generic per-host helper, used by neither lock.

**Why it is opaque (T20260911-698434).** The identity used to be the plaintext `<hostname>:<clone-path>`. That broke twice over. `hostname` is not stable on one machine — mDNS, a mesh network's own DNS and `ComputerName` all answer differently, and the answer changes when networking software is installed — so a claim stamped under one name later read as *foreign* and produced false "owned by another agent" verdicts against a task's own live owner. And because `claimed_by` lands on `main`, every claim published a machine name, an OS username and a filesystem path into the repo. The current form fixes both: `<machine-id>` is random and cached in `~/.claude/state/machine-id` (never derived from `hostname`, so drift cannot reach it), and `<path-hash>` is `sha256(secret ‖ clone-path)` salted with a separate local secret — not with `<machine-id>`, which is published inside the claim and would leave the path brute-forceable. `_session/claimant-id.sh` is the single definition; `hud/scripts/hud-lib.sh` sources it rather than reimplementing the format, which is how the two silently drifted apart before.

The `cc1-` marker rides *inside* the host field rather than being its own `:`-separated field, so splitting on the first `:` still yields something machine-specific. `_tc_is_own_cross_repo_clone` depends on exactly that: had the format been `cc1:<machine-id>:<path-hash>`, the machine half would read as the literal `cc1` for every claim and its "a foreign machine is never mine" guard would pass for everyone.

Resolving the identity **fails closed**. If `~/.claude/state/` cannot be written, a claim aborts with a message rather than degrading to a hostname (which reintroduces the leak) or minting a per-run secret (which would stop the agent recognising its own prior claim — the very failure this replaced, made permanent).

**`claimed_role: ccxp|interactive`** is written beside `claimed_by` and cleared with it. `attribution.sh` used to recover the clone path from `claimed_by` and test it against `ATTRIBUTION_CRONTAB_CCXP_PATHS`; a hash makes that impossible, and a per-machine secret means another machine could not reproduce the hash at standup time anyway. The role is the only thing attribution ever consumed, carries no PII, and stays comparable across machines. Pre-migration history still classifies by path, so every historical retro keeps attributing correctly.

**Migrating an existing claim** needs no operator step: `_tc_acquire` re-stamps a legacy `<host>:<path>` claim whose path half is this clone, instead of refusing it. See `_tc_is_legacy_self_claim` for how narrow that carve-out is and the residual risk it knowingly accepts.

**Two identities on one machine (T20261109-274750).** Plugin <= 6.2.0 kept `machine-id` and `claimant-secret` in `$HOME/.claude/state` whatever the profile; 6.2.1 moved them to `<profile>/state` and adopts the legacy pair only when the profile has none. A profile that already held its own pair keeps it, so the same clone then has two ids and a claim stamped under the old one read as foreign. `claimant_legacy_id` (read-only, never creates state) derives the old id from the legacy pair; `_tc_decide`, `release-others` and the reclaim sweep treat it as mine, and `acquire` re-stamps such a claim to the current id. Residual: two profiles on one machine with the same clone path share the legacy-stamped identity (as they did before 6.2.1), so `release-others` in either frees the other's not-yet-re-stamped claims.

**Who owns what on this box (`whois`, T20261012-342180).** `claimed_by` is opaque by design, so `_session/claimant-cache.sh` keeps a machine-local reverse lookup:

- **Where**: `<profile>/ccxp/claimants.tsv` (`CCXP_PROFILE_DIR`, so the active `CLAUDE_CONFIG_DIR` profile), mode 600, never in a repo. Columns: id, clone path, repo slug (from `origin`, no network), branch, last seen. When `CLAIMANT_STATE_DIR` is overridden (tests) the cache sits in that dir instead.
- **Written** (best-effort, a failure never blocks a claim) by `acquire` and the `claimant-id` verb: idempotent upsert under `lock.sh`, temp file plus `mv`. It never holds the claimant secret.
- **Read** by `task_claim.sh whois <id|owned:<id>>` (also prints `hub_task=T<id>` for an ephemeral `<task-id>-*-target` clone and `path=missing` when the clone is gone) and `claimants [--prune]`. An id from another machine prints `unknown (other host)`.
- **Informational only**: a missing path does not feed `reclaimable` or any merge decision. Only the active profile's cache is consulted.

**Taking over a stale claim (plain `acquire`, T20261230-324379).** When `reclaimable <id>` (same function, default windows) says `reclaimable`, plain `acquire <id>` takes the claim: `taken-over:<previous>` (exit 0), `claimed_takeover_from:` recorded, `status: In Progress`. The holder and the judgment are read again inside a per-file write lock (in the git directory); a holder that changed while `acquire` ran, a `live` or failed judgment, a person's name as holder, or a task file in another repo than the current directory (run it from that repo) gives `claimed:<by>`, exit 3. `claim-takeover.sh` (`/pr address`) admits the resulting claim PR as before.

**Forced takeover (`acquire <id> --force`, T20261109-745828).** A manual override for the case where a task is held by another claimant and nobody can release it: a claim whose id matches no clone, a dead session `reclaimable` still reads as live, a human-assigned claim. The owner asked for it explicitly; it is **never implied**: `/drive`, `/autopilot`, `preflight.sh` and `entry-gate.sh` never pass it (`tests/task_claim.bats` greps for that). The one added caller is `address-pr/scripts/force-claim.sh`, behind the owner-typed `/pr address <n> --force-claim=<holder>` (`pr/verbs/address.md` §1.7, T20261215-137322): the gate must confirm the holder the owner typed back, the takeover is written into one task file, and it lands only through a claim PR that passes the usual review and checks. Behavior:

- Held by another claimant, live or not: re-stamps `claimed_by` / `claimed_role` / `claimed_session`, sets `status: In Progress`, prints `taken-over:<previous>` (exit 0) and a loud `FORCED TAKEOVER` warning on stderr naming the previous claimant, with a suggested commit message (`docs(claim): claim T<id> (FORCED takeover from <previous>)`).
- Record that survives the merge: the task's `claimed_takeover_from: <previous claimed_by>` frontmatter key (allowlisted in `lint_tasks.py`, cleared by `release` and `release-others`). The previous id is already public on `main`.
- Still local-only and still arbitrated by the merge: the forced claim rewrites the same `claimed_by:` line, so a concurrent claim conflicts and the race rule applies unchanged.
- Free or already-mine task: `--force` is ignored (`acquired` / `mine`, nothing recorded). Unknown flag: exit 64. Without the flag a live claim stays refused (`claimed:<by>`, exit 3).

**Convention: claim before flipping status.** Any path that moves a task's `status:` out of `Open` — `/drive`'s Phase 1, `/ipm`'s step 3 design pass, or a session acting on a direct maintainer prompt outside either — should call `task_claim.sh acquire` (with `release-others` first, for release-on-pickup) before or alongside the status change. `status.sh` alone is visualization-only and takes no lock (T20260610-248248); a status flip with no claim is invisible to a peer session's `/task next` and can race. `_session/claim_gap.sh` (below) detects the gap when this convention is missed. `acquire` itself is local-only; run `verify-landed` after the claim PR merges to confirm the lock is on `main`.

Verbs (`task_claim.sh <verb> <id> [...]`): `read` (echo current `claimed_by`), `desk` (the clone's claim desk for `/task claim` and `claim release`, at `origin/<default>`), `held` (the claims of every working tree of this clone and its claim desk, on `origin/<default>`), `claimant-id` (this session's id; also records it in the claimant cache), `whois <id|owned:<id>>` (resolve a claimant id to clone path / repo / branch on this box; exit 0 hit, 1 not cached, 2 other host), `claimants [--prune]` (list the cache; `--prune` drops entries whose clone path is gone), `pr-owner <pr>` (derive PR ownership from the PR's task — see [PR ownership](#pr-ownership-derived-from-the-task-claim)), `reclaimable <id> [--exclude-pr <n>]` (is the claim stale — see below; `--exclude-pr` is `/pr address`'s claim takeover check: every fact read from the default branch over the API, PR `<n>` left out, any failed read says `live`), `acquire <id> [--force]` (write `claimed_by` / `status: In Progress` in the **working tree only**: it warns `local-only` on stderr, and the lock exists once the claim PR merges to `main`), `verify-landed <id> [--repo <hub>]` (read the claim on `main` via the API: stdout `landed` / `not-landed` / `claimed:<by>` / `unknown`, exit 0/1/3/4; T20260826-280188), `release <id> <final-status>` (clear the lock on close), `release-others [except-id]` (**release-on-pickup** — clear *every* task held by this identity so a session holds ≤1 active claim; the pick step calls this before `acquire`, keeping the optional about-to-be-acquired `except-id`). Pure logic is unit-tested in `tests/task_claim.bats`. See `/drive` Phase 1 ("Peer mode — cross-session claim lock") for the full claim-PR flow.

### Clone lock (`clone-lock.sh`, T20261019-187676)

- One host-local lock per clone under `$LOCK_STATE_DIR` (default `$CLAIMANT_STATE_DIR/locks`), keyed by the path-hash half of the claimant id; `holder` records pid, start time, boot id and session. Never committed, nothing on `main` changes.
- `task_claim.sh acquire` takes it (`CCXP_PEER_MODE=0` skips it): a second independent session in the same clone gets rc 4 `seat-held:<pid>:<session>`; a dead or rebooted previous holder is taken over silently; no identifiable agent (no `CLAUDE_PID`, no `claude` ancestor) fails closed.
- `_tc_host_state` consults it for a same-host claim: a live holder reads `alive`, a dead or rebooted one reads `orphan`, which `_tc_reclaim_decide` reclaims at once when the status is `In Progress` and no PR is active (Review or an active PR keeps the base window). No lock (a pre-lock claim) falls through to the session-registry logic.
- Human override for a frozen live holder: `task_claim.sh unlock <T<id>|key>` shows the holder, `--force` removes it. Unsupported on a home directory shared by several hosts.
- Functions are `clone_lock_*` (`lock_*` is taken by `lock.sh`); test overrides `LOCK_STATE_DIR`, `LOCK_SELF_PID`, `LOCK_SELF_SESSION`, `LOCK_BOOT_ID`, `LOCK_NOW`, `LOCK_NO_ANCESTOR`.

### Reclaiming dead claims

A claim whose owning agent died (crash / kill / reboot) is freed two ways. **Same (machine, clone) agent:** its next pickup runs `release-others` and drops the stale claim (instant; the common case — the cron/clone restarts regularly). **Foreign dead agent:** `reclaim_sweep.sh --apply` (a `/ccxp` Phase-0 tick) frees it once `reclaimable` reports the claim stale. `reclaimable` is **git/PR-activity** liveness (a process probe alone isn't feasible on stable signals — T20260622-404636), shortened or lengthened by what this machine knows of the holder (below):

- a **no-PR** task is stale when the last commit mentioning it on `main` is older than the window;
- an **open-PR** task is stale when the PR's last activity (`updatedAt` — push / comment / review) is older than the window. Open PRs are **no longer** auto-excluded from reclaim (the old rule leaked dead-owner open-PR tasks forever — T20260622-404636), but an actively-driven PR still reads `live`;
- **the taker's own PRs are not activity** (T20261215-363036): the claim branch `t<id>-claim` and the branch checked out in the calling worktree are left out of the PR signal and of the live-run check. A GitHub login cannot tell the taker from the holder (one account serves every session), so ownership is by branch.

**The window is in hours, and what this machine knows about the holder changes it (T20261215-363036).**

| Holder state (`_tc_host_state`) | Window | Variable |
|---|---|---|
| `gone`: the claimant clone no longer exists (its parent directory is there and not empty) | none, reclaimable at once in any status | |
| `dead`: only a dead session record carries the claim's `claimed_session`, and its heartbeat stopped at least an hour ago (a dead pid that still heartbeats was registered under the wrong pid) | 1 hour | `TASK_CLAIM_DEAD_HOURS` |
| `unknown`: another machine or profile, no cache row, no registry record, a registry that does not know the caller | 12 hours | `TASK_CLAIM_STALE_HOURS` |
| `alive`: a live session record carries the suffix as its id or alias, or works in the clone (`cwd`, `active_repo_path`) | 48 hours | `TASK_CLAIM_ALIVE_HOURS` |

- The legacy `TASK_CLAIM_STALE_DAYS` (times 24) and the positional `reclaimable <id> [days]` still work; `--hours <n>` is the new form. The dead window is never longer, and the alive window never shorter, than the base one.
- **`claimed_session`** is a frontmatter line beside `claimed_by`: the last 8 characters of `CLAUDE_CODE_SESSION_ID` when they are lowercase hex (no key otherwise), written by `acquire` (refreshed when the claim is already mine, so a resumed session follows), cleared with the claim, absent when there is no session id. `claimed_by` itself stays the clone identity: the machine half `cc1-<machine-id>` is already the encoded host (the hostname is never published), and a session id in it would break "same clone is the same claimant".
- **Runtime keys and the target repo's lint** (T20261216-857937): `claimed_role`, `claimed_session` and `claimed_takeover_from` are written through `_tc_fm_set_runtime`, which asks `lint_probe.sh` (`lint_probe_allows <task-file> <key>`) first. The lint is the vendored `lint_tasks.py` of the task file's repo, else the `<owner>/<repo>/actions/lint-tasks@<ref>` in `.github/workflows/`, read at that ref (`gh api`; `LINT_PROBE_GIT_DIR` reads a local git repo instead, for tests) and its `ALLOWED` set read with `ast`, never run. Allowed or no lint found: written. Rejected, or a lint that is named but cannot be read or loaded: the key is skipped with one stderr line, so a pinned consumer's claim PR stays green; readers already treat an absent key as before. `claimed_by` is never probed.
- **Where the answer comes from**: the claimant cache (`claimants.tsv`, id to clone path) and the plugin's session registry (`session.sh list --all --json`: live pid with its start time, aliases from `/clear`). The registry is trusted only when it knows the calling session; every doubt reads `unknown`, and so does an unreadable PR list, or one that is not a JSON array, in a repo with a hosted origin (it counts as activity right now, so an offline sweep frees nothing). Nothing here is a lock, and a live holder is never stolen early: it keeps 48 hours, the previous behaviour.
- `gone` wins over a live record: the id is a hash of the clone path, so with the clone removed no session can act under it.

The sweep never frees this session's own claim (self-guard), and a reclaim is never silent (each freed task is logged + Slacked).

### Detecting a missed Friday retro (`retro_gap.sh`)

`_session/retro_gap.sh [journal-dir]` (T20260813-392025) prints one line
when the newest `YYYY-MM-DD-retro-weekly.md` in `./dev/JOURNAL` is more than 7
days old (or none exists), measured in `America/Chicago`, and is silent
otherwise. Detector only: it never runs `/retro` and never mutates anything.
`/ccxp` Phase 1.3 passes the line into the standup as `retro_gap`. See
`tests/retro_gap.bats`.

### Detecting never-claimed active tasks (`claim_gap.sh`)

The complementary gap (T20260610-248248): a task whose `status:` is `In
Progress` but whose `claimed_by` was never set — the failure mode when some
path flips status via
`status.sh` alone, without ever calling `task_claim.sh acquire`.
`_session/claim_gap.sh` enumerates such task files and flags any with an
empty `claimed_by`, one line per gap. Detector only — it never mutates a task
file, unlike `reclaim_sweep.sh --apply`.

**`Design`/`Review` + empty `claimed_by` is deliberately NOT flagged**
(corrected T20260809-310724, 2026-08-09): that's the normal resting state of
an unclaimed backlog design/review — `/task next`'s peer-claim filter only
skips a task on a *non-empty* `claimed_by`, so nothing is invisible to
claim-based coordination there. Verified live: most of a previously-flagged
`Design`-status set had simply never been claimed at all.

`claim_gap_changed` (the entry point `_session/claim_gap.sh` dispatches to
directly) additionally dedups: it remembers the last-posted gap list's hash
in a durable per-user, per-repo file (`~/.claude/state/claim-gap/<origin-hash>.json`, shared by every clone of the repo; `CLAIM_GAP_STATE_FILE` overrides) and stays silent on a repeat call with
an unchanged list, so a caller that Slacks non-empty stdout won't re-post the
same finding every tick. Run once per `/ccxp` Phase-0 tick alongside the
reclaim sweep; see `ccxp/SKILL.md`'s Phase-0 tick section.

## Unified state query (`task-state.sh`)

`task-state.sh <task-id> [--json]` answers "what's the status of T\<id\>" in ONE call — task-file
`status:`/`claimed_by:`, any matching remote branch, referencing PRs (`gh pr list --search`), and
one line of status for each directly-referenced blocker/related id (no recursion beyond that
level — same discipline `/task queue ... top` uses for transitive chains). It is read-only: no
frontmatter writes, no board mutation, no claim interaction. Built to close a concrete gap
(T20260719-204917): repeatedly re-deriving this by hand — separately grepping the task file,
`git branch -r`, and `gh pr view` — while driving a task and its blocker chain.

It resolves the task file via `_taskid/url.sh`'s `taskid-path` (TODO > PARKING > JOURNAL glob) and
falls back to `_taskid/in-this-repo.sh`'s cross-repo/closed-here banner when the id isn't in this
clone at all — the same primitives `/task queue`/`/drive` already use, not a parallel resolver.
Its frontmatter reader is a small intentional copy of `task_claim.sh`'s `_tc_fm_get` (which is
underscore-private to that script), following the same precedent as `attribution.sh`'s own copy.

## Profile dir (`profile-dir.sh`)

- Scripts that need the active Claude Code profile dir source `_session/profile-dir.sh` and read `$CCXP_PROFILE_DIR`; none may hardcode `~/.claude`
- Order: `CLAUDE_CONFIG_DIR` when set, else derived from the script's own path under `<profile>/plugins/cache/`, else `~/.claude`
- `ccxp_env_files` / `ccxp_first_env_file` give the `.env` candidates (`<profile>/.env`, then the legacy `~/.claude/.env`)
- Identity state (claimant machine id and secret, session id) created under the legacy `~/.claude/state` is copied once into `<profile>/state` (`ccxp_adopt_legacy_state`), so a named profile keeps its claims
- `lint_profile_dir.sh` (run by `tests/profile_dir_lint.bats`) fails on a bare `~/.claude` in code; a line may carry the marker `profile-dir-ok` when it cannot source the helper (Python)

## What this does NOT do

Explicitly out of scope for the **Project-board mirror** — note these limits are exactly why the on-main `task_claim.sh` lock (which also backs PR ownership) exists:

- **No `/task next` ranking impact** — the board mirror itself doesn't gate task picking; the on-main `task_claim.sh` lock does
- **No hard locking (board mirror)** — the Status / PR-ref writes never block. Both task-level claiming **and** PR ownership (derived from it) live in `task_claim.sh`.
- **No dependency surfacing via the board** — `depends_on` stays frontmatter-only
- **No same-clone race protection** — covered by the existing one-session-per-clone convention, not this lib (and now load-bearing for PR ownership too — see the PR-ownership caveat)

## Cross-references

- ccxp-skills#48 — `_claims/` retirement (the over-engineered ancestor of the retired soft layer)
- T20260616-308030 — retirement of the soft session-visualization layer (claim/heartbeat/read/release/prune + the 4 Project fields)
- hub-repo#91 / build-pipeline-repo#748 — Tasks-as-Issues mirror (the workflow that creates the Project items this lib writes to)
- build-pipeline-repo `T20260611-104067` — peer-mode parallel dev that the on-main `task_claim.sh` lock arbitrates

## Lock files (`lock.sh`)

- Scripts that serialize a read-modify-write (`autopilot-state.sh`, `ledger.sh`) source `_session/lock.sh` and call `lock_acquire` / `lock_release`
- The lock is a file created by bash's noclobber redirection (`O_CREAT|O_EXCL`), never by `mkdir`: uutils `mkdir` (the ubuntu-latest runner's coreutils) can let several concurrent callers win
- A stale lock is broken under a `<lock>.brk` marker with a second age check, so a lock a peer just re-took is left alone (a holder slower than the stale age is treated as crashed); a legacy directory lock is still recognised and removed once stale
- Tests: `tests/ledger.bats` and `tests/autopilot_state.bats` (stale-then-retaken, and mkdir-independence cases)
