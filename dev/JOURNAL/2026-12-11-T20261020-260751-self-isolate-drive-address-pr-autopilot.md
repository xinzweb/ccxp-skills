---
status: Done
estimation: 1
source: this conversation, 2026-10-20 (maintainer direct instruction — "file it and start driving", design PR still required, not skipped, per explicit instruction below)
related: [T20261019-554821, T20261019-174788]
claimed_by:
claimed_role:
scheduled: 2026-10-19
---

# T20261020-260751: Self-isolate ccxp-skills write-operations (worktree) inside `/drive`, `/address-pr`, `/autopilot` — not just at dispatcher level

## TLDR

- **Type**: feature (architecture / safety hardening)
- **Problem**: the dispatcher-level `isolation: "worktree"` mandate
  (T20261019-554821) only protects jobs routed through a `ccxp-agent`
  dispatch. `/drive` and `/address-pr` have zero internal self-isolation
  for the common same-repo case; `/autopilot` self-isolates, but only via
  its own separate convention. Two real incidents this session happened
  because safety depended on the caller remembering to isolate externally.
- **Solution**: move default worktree self-isolation for write-mutating
  phases INSIDE the skills themselves — one worktree per task/PR
  lifetime, with already-isolated detection, an explicit interactive
  opt-out, and self-cleanup — scoped to `/drive`, `/address-pr`,
  `/autopilot` in this pass.

## Problem

- **Incident 1 (unrecoverable data loss)**: a `ccxp-agent`-dispatched
  background job ran a repo-changing `git checkout` directly in the
  shared/ambient clone instead of an isolated worktree, overwriting the
  user's own pre-existing staged, uncommitted change — unrecoverable.
  This is the documented rationale for T20261019-554821
  (`dev/JOURNAL/2026-10-19-T20261019-554821-rename-dispatcher-to-ccxp-agent.md:20-31`).
- **Incident 2 (cross-job PR pollution)**: a job working its own task
  committed an unrelated `queue.md` line onto a concurrently-running
  job's already-open PR
  [#355](https://github.com/Synx-Data-Labs/ccxp-skills/pull/355)
  ("docs(queue): stage T20261016-393753") because it operated directly
  in the shared clone before reaching its own isolated worktree.
  *(Reported by the maintainer this session; the final merged [PR #355](https://github.com/Synx-Data-Labs/ccxp-skills/pull/355)
  diff is a single clean commit with no stray line — consistent with
  the pollution being caught and fixed before merge; not independently
  re-derivable from git history beyond that — labeled assumed, not
  verified, on that detail only.)*
- The dispatcher-level fix (T20261019-554821, [PR #368](https://github.com/Synx-Data-Labs/ccxp-skills/pull/368), merged) made the
  `ccxp-agent` persona hard-mandate `isolation: "worktree"` for every job
  **it dispatches** (`agent-pairing/assets/ccxp-agent.md`, hard-mandate bullet). This closes
  the gap only for jobs that go *through* a `ccxp-agent` dispatch.
- That same line carries a carve-out: *"skill-driven jobs (`/drive`,
  `/autopilot`, `/land`, `/address-pr`) manage their own clone or
  worktree isolation internally... so give them no isolation at the
  dispatch level."* Verified false for the common same-repo case:
  - `/drive` (`drive/SKILL.md`) only creates its own clone/worktree in
    Phase 1.5 (`drive/SKILL.md:146-208`, cross-repo mode — `Target
    repo` set) and in the Phase 6 `--dispatch-blockers` sub-case
    (`drive/SKILL.md:483-485`, one-off, opt-in). Phase 1's claim PR,
    Phase 2's design-PR branch, and Phase 3's implementation branch for
    the ordinary same-repo task (no `Target repo:`) all operate
    directly on whatever clone the session is already in — no
    worktree, no clone (`drive/SKILL.md:106-145`, `210-241`).
  - `/address-pr` (`address-pr/SKILL.md`) has a "Clone-locality note"
    (`address-pr/SKILL.md:78-86`) that is explicitly **informational
    only** — it never isolates; it operates directly in whichever
    clone/cwd it's invoked from for the same-repo case.
  - `/autopilot` (`autopilot/SKILL.md`) genuinely self-isolates, but via
    its OWN mechanism — a single dedicated full clone
    (`autopilot/SKILL.md:95-107`), reused across cycles, deliberately
    never a worktree (`autopilot/SKILL.md:106`) — and it dispatches
    `/drive T<id> --auto-selected` with **no isolation** at the
    Agent-tool level (`autopilot/SKILL.md:111`), relying entirely on its
    own clone convention, not on anything `/drive` itself does.
- Net effect: real safety this session came entirely from `ccxp-agent`
  manually supplying `isolation: "worktree"` externally, or from
  `/autopilot`'s own separate clone convention — never from `/drive` or
  `/address-pr` protecting themselves. Any caller that invokes these
  skills without going through `ccxp-agent` (an interactive human, a
  bare `/ccxp` cron session, a hand-run `/drive`) gets zero protection
  against incident-1/2-style collisions.

## Context

- This suite already runs multiple ccxp sessions as parallel peers by
  default (`CCXP_PEER_MODE`, `drive/SKILL.md:122`,
  `_session/task_claim.sh`) — concurrent write access to the same clone
  is the normal operating mode, not an edge case.
- Existing isolation precedent to **extend, not invent**: `/drive`
  Phase 1.5 (`drive/SKILL.md:146-208`) already does exactly this for
  cross-repo tasks — one ephemeral clone per task, reused across the
  task's phases, explicit `rm -rf` cleanup at Phase 7
  (Phase 7), with an orphan-sweep backstop (Phase 1.5).
- Stale-worktree accumulation is an existing, already-known problem
  this change must not worsen: 8 worktrees found live in this one
  workspace at authoring time (`git worktree list`, verified
  2026-10-20: 4 under `ccxp-skills/.claude/worktrees/`, 2 sibling
  `ccxp-skills-wt-*` dirs, 1 scratchpad clone, 1 primary checkout); the
  maintainer separately reports ~30 accumulated in this session's
  conversation (not independently re-verified beyond this snapshot —
  labeled assumed). `T20261019-174788` (open, related) already flags
  "no shared convention" for sibling worktrees as an open design
  question.
- Path-resolution is **not a new risk**: this very task is being driven
  by an agent whose own primary working directory is a git worktree of
  a *different* sibling repo
  (`synxdb-build-pipeline/.claude/worktrees/agent-ad5c405625297af13`),
  created by the exact `ccxp-agent` `isolation: "worktree"` mechanism
  this task extends — confirmed first-hand, live, that skill content,
  relative script paths, and `<skills-root>` resolution all work
  correctly from inside a worktree with no special-casing. Worktrees
  share the parent repo's `.git` object store/history by design, so a
  worktree of `ccxp-skills` itself (the self-referential case here,
  since the target repo IS `ccxp-skills`) resolves identically.
- `T20261019-554821` (merged, [PR #368](https://github.com/Synx-Data-Labs/ccxp-skills/pull/368)) is the dispatcher-level sibling
  fix — it stays as defense-in-depth; this task does not touch its hard
  mandate, only the carve-out's accuracy.

## Solution

- **Scope: write operations only** (*alternative rejected*: force
  worktree isolation on every skill invocation uniformly, for
  simplicity — rejected because it penalizes the majority read-only
  call pattern, `/todo status`, `/eta`, `claim status`, `audit`, for no
  safety benefit, and the maintainer explicitly ruled this out in the
  pre-task discussion).
- **Granularity: one worktree per task/unit-of-work, not per call.**
  Mirror `/drive` Phase 1.5's own cross-repo pattern — create once,
  reuse across claim → design → implement → close, remove once at
  close. (*Alternative rejected*: a fresh worktree per skill call within
  one task, e.g. a separate one for the claim PR vs. the design PR —
  rejected as needless create/destroy churn, worsening the exact
  staleness problem this task must not make worse.)
- **Detection: skip self-isolation when already isolated**, instead of
  blindly nesting a worktree inside a worktree every time. Checked in
  order:
  1. **Explicit opt-out** — `--no-isolate` (passed to the helper as an argument), or `WS_NO_ISOLATE=1` / `DRIVE_NO_ISOLATE=1` for a whole session. `/autopilot` uses the flag (see Design revision).
  2. **cwd is a linked worktree** (absolute `--git-dir` != absolute `--git-common-dir`; supersedes the earlier `.claude/worktrees/` path check). Covers platform `isolation: "worktree"` dispatches and `/drive` Phase 6 `--dispatch-blockers`.
  3. **Cross-repo mode is structural, not detected** — when the task's
     `Target repo` is set, Phase 1.5 already owns isolation via its own
     `$TARGET` ephemeral clone; the new same-repo logic below is gated on
     `Target repo` being *unset* and never runs at all in cross-repo mode,
     so there is nothing to sniff for it.
  - (*Alternative rejected, revised after design review*: the original
    draft of this check also pattern-matched `$PWD`'s bare basename
    against `autopilot-clone-*` / `T*-target` as a passive fallback for
    `/autopilot`'s dispatched `/drive` runs. Dropped: `/autopilot`'s own
    dedicated-clone identity (`_session/claimant-id.sh` hashes the
    clone's toplevel path, and `autopilot/SKILL.md:106-107` is explicit
    that *reusing one clone across cycles* is what keeps that identity
    stable) means a *missed* detection here would not just cost a
    harmless redundant worktree — it would silently create a *new*
    worktree with a *different* toplevel path, hence a different
    `claimant_id`, breaking peer-mode task-claim continuity across
    cycles. `$PWD` basename is also strictly weaker than the toplevel
    check used by #2 above — fragile to the exact cwd-drift failure mode
    `autopilot/SKILL.md:116-117` already documents and defends against
    by convention ("a dispatched sub-agent's Bash tool does not keep a
    `cd` across separate calls... every bash command... must begin with
    `cd "$CLONE_PATH" &&`"). Silent, passive detection is the wrong tool
    for a case this consequential — `/autopilot` instead asserts #1
    explicitly, below, the same way it already asserts `cd
    "$CLONE_PATH"` explicitly on every command; nothing is left to
    inference.)
  - **`/autopilot`'s explicit signal** (superseded text struck; see Design revision): the dispatch passes `--no-isolate` to `/drive`, and nested `/address-pr` calls made from `/drive` never acquire (the caller owns the checkout). No env-prefix, no path sniffing.
- **Same-repo self-isolation mechanism (new)**, for `/drive` and
  `/address-pr`: a new shared helper, `_worktree/self-isolate.sh`
  (mirrors the `_session/`, `_gh/` sourceable-helper convention) with:
  - `acquire <task-id-or-pr> <slug>` — creates (or, idempotently,
    returns the path of an already-existing worktree for the same id —
    needed across a park/resume cycle) a worktree at
    `<repo-root>/.claude/worktrees/t<id>-<slug>` on a fresh branch off
    `origin/main`; prints the absolute path.
  - `release <path>` — `git worktree remove <path> --force` + `git
    worktree prune`; safe/no-op on an already-removed path.
  - `/drive` Phase 1 (same-repo branch only — `Target repo` unset):
    call `acquire` right after the clone-locality guard, before the
    claim PR; do all subsequent same-repo phases (claim PR, design PR,
    implementation, PR) from that worktree path exactly as Phase 1.5
    does for `$TARGET` — tracked here as a new `$WORK` path. Phase 7
    same-repo close calls `release $WORK` as its last step, mirroring
    the existing Phase 1.5 cross-repo cleanup pattern.
  - `/address-pr`, invoked **standalone** (not nested inside an
    already-isolated `/drive` run): `acquire` keyed by the PR's
    branch/number before checking it out, work there, `release` on
    exit (merge or defer). Invoked **nested** from `/drive` (the common
    case — Phase 0/2/4/5 call `/address-pr` on a specific PR from
    within `/drive`'s own already-isolated `$WORK`): the
    already-isolated detection recognizes the cwd and skips
    re-isolating — `/address-pr` just operates in the `$WORK` it was
    handed.
- **Interactive opt-out** (not forced isolation for a human at their
  own terminal): new `/drive --no-isolate` flag (combinable with
  existing flags, same pattern as `--dispatch-blockers`/
  `--auto-selected`) and `DRIVE_NO_ISOLATE=1` env var for a whole
  session. Defaults to isolate-on. Distinct from `/drive`'s existing
  "Solo-repo mode" (`drive/SKILL.md:137-139`, about no-CI repos going
  direct-to-`main`) — `--no-isolate` is about *where the work happens*
  (worktree vs. current directory), independent of CI/merge policy.
  (*Alternative rejected*: no opt-out, force isolation unconditionally —
  rejected per the maintainer's explicit UX concern: a human can't
  see/edit files in an invisible worktree elsewhere, and neither
  incident originated from the single-threaded interactive case.)
- **Cleanup ships in this PR**, not a follow-up: `release` above, wired
  into every new self-isolation call site (Phase 7 for `/drive`,
  on-exit for `/address-pr`).
  The orphan sweep and location convention are owned by
  T20261211-255564, not built here.
- **Out of scope, follow-up task filed at close**: `/land` (`/gcpr`),
  `/stage`, `/claim`, `/ipm` get the same self-isolation treatment as a
  documented follow-up — not blocking this pass. The
  `ccxp-agent.md` carve-out wording is corrected in this PR to name
  only the skills that actually self-isolate after this change lands.
  The **external** dispatcher-level `isolation: "worktree"` hard
  mandate in that same file (the "Repo-changing jobs MUST be dispatched
  with isolation: worktree" rule) is explicitly **not** removed or
  weakened — it remains defense-in-depth even after skills self-isolate.

## Design revision 2026-12-11 (against main at 6.20.0; supersedes conflicting text above)

Re-verified against main before any code. Where this section and an earlier one disagree, this one wins.

- **Line numbers moved.** The carve-out now lives in `agent-pairing/assets/ccxp-agent.md` at the "Skill-driven jobs" item (`:126`) and the hard mandate bullet (`:173`, its last sentence is the carve-out). Both are corrected; the "MUST be dispatched with `isolation: worktree`" sentence stays untouched. Call sites in `drive`, `address-pr`, `autopilot` are located by section name, not line number.
- **Scope split with T20261211-255564.** That task owns the location/name convention doc and the stale-worktree sweep. This task therefore drops `ws_sweep` and the Phase 1.5 orphan-sweep glob; it only adopts the name `<repo-root>/.claude/worktrees/t<id>-<slug>` that task also proposes, so the two cannot diverge. No duplication.
- **Detection (`ws_already_isolated`) is widened, never narrowed.**
  - Opt-out: `WS_NO_ISOLATE=1` or `DRIVE_NO_ISOLATE=1`.
  - Any linked worktree: `git rev-parse --git-dir` differs from `--git-common-dir`. This covers `.claude/worktrees/*`, sibling `ccxp-skills-wt-*` and scratch worktrees, not only one path pattern.
  - Still no path sniffing of `/tmp/autopilot-clone-*` or `/tmp/T*-target` (claimant-identity reasoning above stands).
- **`/autopilot` signal is a flag, not an env prefix (correction).** The earlier text proposed `WS_NO_ISOLATE=1 cd "$CLONE_PATH" &&`. In bash a `VAR=x cd dir && cmd` assignment scopes only to `cd`, so `cmd` would never see it; the signal would silently not work. The dispatch instead passes `/drive T<id> --auto-selected --no-isolate` (deterministic, readable by the skill, no shell scoping) and keeps the existing `cd "$CLONE_PATH" &&` prefix unchanged. Backward compatible: an already-isolated caller that predates the flag simply keeps today's behavior because acquire is only called when not isolated and not opted out, and `/autopilot` is updated in the same release.
- **Acquire is based on fresh `origin/main`**: `git fetch origin main` then `git worktree add <path> -b t<id>-<slug> origin/main`; a stale local `main` must not seed the worktree. It never falls back to the ambient clone on failure.
- **Skill-text budget.** The skill-score ratchet (`dev/quality/skill-scores.json`) and the skill-concision work forbid growing SKILL.md; each skill gets a short paragraph that points to the helper, the logic lives in `_worktree/self-isolate.sh`. The ratchet is run locally before the PR.
- **Compat scope, stated precisely.** Callers that are linked worktrees keep working unchanged. Callers in a plain full clone (`/tmp/autopilot-clone-*`, a user's clone) are isolated unless they pass the opt-out; `/autopilot` is the only unattended one and passes `--no-isolate` in the same release; `/address-pr` invoked as a step of `/drive` never acquires, so no second dispatch point needs the flag. Cross-repo `/tmp/T*-target` clones never reach the helper (structural gate on `Target repo`).
- **Absolute paths in detection.** `--git-dir` and `--git-common-dir` must both use `--path-format=absolute`; compared raw they differ for a plain clone in a subdirectory (`.git` vs `../.git`). Bats cover subdirectory and symlinked tmp.
- **Flag reaches the helper as an argument.** `self-isolate.sh isolated [--no-isolate]` returns 0 for the flag as well as for the env vars; `/drive` forwards its own `--no-isolate` this way (separate bash calls share no env). Bats covers the argument; a grep-style bats assertion checks that `autopilot/SKILL.md` Phase 3 dispatch contains `--no-isolate`, so the helper cannot ship without the signal.
- **Claim identity.** `_session/claimant-id.sh` hashes the toplevel, so inside `$WORK` the claimant is the worktree and stays constant for every `/drive` phase (all run from `$WORK`). `/drive` therefore runs `acquire` first (idempotent, deterministic path), `cd`s into `$WORK`, then runs `preflight.sh` and the claim from there; a Phase 6 resume re-enters through the same path and so keeps the same claimant. A non-`go` verdict (`held`, `closed`, `refused`) releases the just-acquired worktree. A claim left by a dead worktree is the existing orphan-reclaim problem (T20261019-187676), not new.
- **No `origin`, other default branch, solo mode.** `acquire` resolves the base from `origin/HEAD` (fallback `origin/main`); with no `origin` remote it exits 3 saying "use --no-isolate" and never silently works in the ambient clone. Solo-repo mode (direct-to-`main`, branch merged `--ff-only`) cannot run in a worktree because `main` stays checked out in the primary clone, so it implies `--no-isolate`; the skill text says so in one clause.
- **Review round 3 fixes.** (a) `--no-isolate` goes on BOTH `/autopilot` dispatch forms, the id form and the bare drift form `/drive --auto-selected`; the bats assertion checks the whole dispatch sentence. (b) `ws_already_isolated [--no-isolate]` (not "no args"). (c) Base is `origin/HEAD` with `origin/main` as fallback everywhere `origin/main` is written above. (d) A non-`go` verdict releases the worktree only when THIS invocation created it (acquire reports created vs reused: stdout path, and `self-isolate.sh acquire` exits 0 for both; created is signalled by a `created` marker on stderr); a reused worktree that may hold parked work is never released by a verdict.
- **`/address-pr` standalone**: acquires only for a PR whose head branch it must check out; the nested case (cwd already a linked worktree) is detected by the same helper. Review-only and merge-only runs do not need a checkout and stay as they are.

## Root cause

- The carve-out line (`agent-pairing/assets/ccxp-agent.md`, hard-mandate bullet,
  "skill-driven jobs... manage their own clone or worktree isolation
  internally") was introduced verbatim (pre-rename) in the very first
  commit that added this persona, `12efa46` (2026-10-10,
  T20261010-736699) — `agent-pairing/assets/dispatcher.md:38` at that
  commit: *"Exception: skill-driven jobs (`/drive`, `/autopilot`,
  `/land`, `/address-pr`) manage their own clones and PRs, so give them
  no isolation."*
- At that time `/drive` Phase 1.5's cross-repo ephemeral-clone mechanism
  already existed (present since `5afe835`, "Initial public release",
  2026-09-28 — verified via `git log -S"Phase 1.5" -- drive/SKILL.md`),
  so the claim was true for cross-repo tasks. The author generalized
  "true for cross-repo" to "true for all of `/drive`'s operation"
  without checking the same-repo path, which has never had its own
  isolation — not a deliberate decision, an unverified assumption that
  happened to be half-right and was never revisited.
- T20261019-554821 (2026-10-19, [PR #368](https://github.com/Synx-Data-Labs/ccxp-skills/pull/368)) rewrote the surrounding
  "Repo-changing jobs" bullet into today's hard dispatcher-level mandate
  and *reworded* the carve-out ("so it reads as one specific carve-out,
  not a precedent for skipping isolation elsewhere" —
  `dev/JOURNAL/2026-10-19-T20261019-554821-rename-dispatcher-to-ccxp-agent.md:59-71`)
  but explicitly kept the carve-out's list and substance unchanged — the
  investigation that would have caught the same-repo gap (reading
  `/drive`'s and `/address-pr`'s own SKILL.md phase-by-phase, as this
  task's Problem section above does) was out of scope for that task,
  which was itself scoped to the rename plus the dispatcher-level hard
  rule.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `drive/SKILL.md` | 64-145 (Phase 1), 146-208 (Phase 1.5), 210-241 (Phase 2), 514-591 (Phase 7) | add same-repo `$WORK` self-isolation (`acquire` in Phase 1, `release` in Phase 7), `--no-isolate` flag |
| `address-pr/SKILL.md` | 78-86 (clone-locality note), entry point | add standalone self-isolation + nested-detection |
| `autopilot/SKILL.md` | Phase 3 dispatch | pass `--no-isolate` to `/drive` (explicit, not inferred; clone-identity risk) |
| `agent-pairing/assets/ccxp-agent.md` | "Skill-driven jobs" item and the hard-mandate bullet |  correct wording to match actual post-change state; external hard mandate unchanged |
| `_worktree/self-isolate.sh` (new) | — | `acquire`/`release` helper, BATS-tested |
| `tests/self_isolate.bats` (new) | — | acquire/release/idempotency/already-isolated-detection coverage |

## Appendix

`_worktree/self-isolate.sh` contract (mirrors the `_session/`,
`_taskid/` sourceable/function-wrapped convention — `guidelines.md`
Script Standards):

- **`ws_already_isolated [--no-isolate]`**. Returns 0 (already isolated —
  caller should skip `acquire`) when either, checked in order:
  1. `WS_NO_ISOLATE=1` or `DRIVE_NO_ISOLATE=1` is set (interactive opt-out; `/drive --no-isolate` sets the same decision for the run).
  2. The caller is in a linked worktree: `git rev-parse --path-format=absolute --git-dir` differs from `--path-format=absolute --git-common-dir`. Both MUST be requested absolute: a plain clone run from a subdirectory otherwise prints `.git` absolute vs `../.git` relative and would read as isolated (found in review of the design PR; bats covers a subdirectory and a symlinked tmp path).
  Returns 1 otherwise. Does *not* path-sniff `/tmp/autopilot-clone-*` or `/tmp/T*-target`; cross-repo mode never calls it (gated on `Target repo` unset).
- **`ws_acquire <id> <slug>`** — `<id>` is a task id (`/drive`) or PR
  number (`/address-pr`); `<slug>` a short filesystem-safe label.
  - Path is deterministic: `<repo-root>/.claude/worktrees/t<id>-<slug>`
    (`<repo-root>` from `git rev-parse --show-toplevel`, run from
    *outside* any existing worktree the caller might already be in —
    same reasoning as Phase 1.5's always-fresh-path rule).
  - **Idempotent**: if that path already exists AND is a registered
    worktree of this repo (`git worktree list --porcelain` lists it),
    print the existing path and return 0 — no error, no second
    creation (needed across a Phase 6 park/resume cycle).
  - Otherwise: `git fetch origin main` then `git worktree add <path> -b t<id>-<slug> origin/main` (fails
    loudly if the branch `t<id>-<slug>` already exists un-merged
    elsewhere — same "claim-PR conflict = lost the race" philosophy as
    `task_claim.sh`, not silently force-reset).
  - Prints the absolute path on stdout on success; nothing else on
    stdout (callers capture it directly, `WORK=$(ws_acquire ...)`).
  - Exit non-zero + stderr message on any git failure (dirty submodule
    state, path collision with a non-worktree file, etc.) — never
    silently falls back to operating in the ambient clone, which would
    defeat the whole point.
- **`ws_release <path>`** — `git worktree remove <path> --force` (force
  needed because the caller's own uncommitted-but-pushed-and-merged
  state can otherwise block a clean worktree; the branch itself is
  already merged/deleted upstream by this point in every call site)
  then `git worktree prune`. No-op, exit 0, if `<path>` is already not
  a registered worktree (idempotent close, mirrors `task_claim.sh
  release`'s tolerance of an already-cleared field).
- **Orphan sweep**: struck here; owned by T20261211-255564 (see Design revision).

## Test plan

- [x] `bats tests/self_isolate.bats` (new): `acquire` creates a worktree
      at the deterministic path; `acquire` is idempotent (second call on
      the same id returns the same path, no duplicate/failure);
      `release` removes it and is idempotent on an already-missing
      path; already-isolated detection skips inside any linked
      worktree and with either opt-out env var set, and does NOT skip in a
      plain full clone (including one under `/tmp`), so an unflagged caller
      is isolated rather than silently unprotected.
- [x] Related bats files green (`tests/self_isolate.bats`, `tests/drive.bats`, `tests/autopilot_state.bats`, `tests/agent_pairing.bats`); the full local suite can hang on gh-go/bus, so CI runs it.
- [x] Helper dry run in a scratch repo (inside bats): acquire from a plain
      clone returns `.claude/worktrees/t<id>-<slug>` on a fresh branch off
      `origin/main`; release removes it.
- [x] Detection from a subdirectory of a plain clone, and via a symlinked tmp path, returns 1 (not isolated) (bats, review finding).
- [x] Nested detection: `ws_already_isolated` from inside an acquired worktree returns 0 (bats), which is the nested `/address-pr` case.
- [x] `--no-isolate` / `DRIVE_NO_ISOLATE=1` / `WS_NO_ISOLATE=1` make `ws_already_isolated` return 0 (bats); skill text names the flag.

## Done criteria

- [x] `_worktree/self-isolate.sh:1` defines `acquire`/`release`,
      satisfied by `tests/self_isolate.bats:1` (all green, test names
      `acquire creates worktree` / `acquire is idempotent` /
      `release removes worktree` / `release is idempotent` /
      `already-isolated detection skips`).
- [x] `drive/SKILL.md:93` (new call, same-repo Phase 1, right after the
      clone-locality guard ends at `drive/SKILL.md:92`) invokes
      `acquire`; `drive/SKILL.md:549-563` (same-repo Phase 7 close) gets
      a new step invoking `release $WORK`, ordered before step 6 (Exit).
- [x] `drive/SKILL.md:19` (the Argument section, alongside the existing
      `--dispatch-blockers`/`--auto-selected` bullets at
      `drive/SKILL.md:25-33`) documents the new `--no-isolate` flag and
      `DRIVE_NO_ISOLATE=1` env var, defaulting to isolate-on.
- [x] `address-pr/SKILL.md:78-86` (replacing the "informational only"
      clone-locality note) calls `acquire`/already-isolated-detection
      for the standalone case, and reuses the caller's `$WORK` for the
      nested case.
- [x] `autopilot/SKILL.md` Phase 3 dispatch passes `--no-isolate` to `/drive`
      (replaces the env-prefix idea, see Design revision); checked by a
      `tests/self_isolate.bats` grep assertion that both dispatch forms carry
      `--no-isolate`, a test that `ws_already_isolated` honours the argument,
      and `tests/autopilot_state.bats` staying green.
- [x] `agent-pairing/assets/ccxp-agent.md:126,173` carve-out wording corrected
      to describe the actual post-change state; `git diff` on that file
      shows the hard `isolation: "worktree"` mandate sentence
      unchanged/not removed.
- [x] The orphan sweep and location convention are NOT built here; they stay with
      T20261211-255564, referenced from `## Closed`.
- [x] A new follow-up `T<id>` task file exists under `dev/TODO/` (filed
      via `_taskid/new.sh`, staged via `/stage`) scoping `/land`/`/gcpr`,
      `/stage`, `/claim`, `/ipm` self-isolation, and is referenced from
      this task's `## Closed` section below.
- [x] `bats tests/self_isolate.bats tests/drive.bats` exits 0; full suite in CI.

## Closed (2026-12-11)

- Shipped in PR #108 (design revision in PR #106, claim in PR #105).
- Met: helper `_worktree/self-isolate.sh` with `tests/self_isolate.bats` (14 tests); `/drive` Phase 1 acquires and the same-repo close releases; `--no-isolate` / `DRIVE_NO_ISOLATE=1` documented in the Argument section; `/address-pr` standalone isolates and a nested run does not; `/autopilot` dispatch passes `--no-isolate` on both forms; persona carve-out corrected with the hard mandate untouched.
- Deviations from the original design (recorded in its Design revision section): flag instead of env prefix (bash scopes `VAR=x cd` to `cd` only), detection by absolute git-dir vs common-dir, orphan sweep left to T20261211-255564.
- Not run: manual end-to-end `/drive` and `/address-pr` dry runs; covered by helper bats and skill-text review instead.
- Follow-up filed: T20261211-270773 (`/land`, `/stage`, `/claim`, `/ipm`).

## Skills invoked

- TDD (`superpowers:test-driven-development`): yes, helper bats written with the script
- Verification (`superpowers:verification-before-completion`): yes, ratchets and related bats before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no, didn't get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review comments
