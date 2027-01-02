# Glossary — coined terms & acronyms

Canonical definitions for terms coined across this workflow suite — skills
and the IPM cadence. If a term drifts between docs, or a newcomer can't
look it up, it belongs here.

This file lives in `ccxp-skills` (peer to [`lifecycle.md`](lifecycle.md));
each consumer repo's `dev/guidelines.md` references it rather than keeping
its own copy.

**Format:** one entry per term — `**term** — definition (source).` Sorted within
each section; keep definitions to one sentence and cite the authoritative
source skill / phase / doc.

## Lifecycle & IPM

- **Candidates staging** — appending tasks to the upcoming Monday's `## Candidates` section throughout the week via `/task queue`, accumulating rationale before the IPM decides (`/ipm` step 2).
- **ccxp** — Claude Code Extreme Programming: the orchestrator skill that runs the daily standup, focused-work loops, and Friday retro (`/ccxp`). The Monday IPM is a separate, opt-in skill it no longer auto-invokes — see `/ipm`.
- **claim takeover PR** — a PR of ours whose whole diff is one task file's claim fields, written by a forced takeover of a reclaimable claimant, or of the holder the owner typed back with `--force-claim=<holder>`; `/pr address` admits it although it reads `owned:` (§1.4, §1.7).
- **claimant** — who holds a task: the `claimed_by:` value on `main`, `cc1-<machine-id>:<path-hash>` for a session, any other text for a human.
- **reclaimable** — a session claimant whose task has had no commit on `main`, no open-PR activity (the taker's own PRs do not count) and no running workflow for the stale window, which is 12 hours, 1 hour once the holder's session has ended, 48 hours while it is alive, and none once its clone is gone (`task_claim.sh reclaimable`; a failed read counts as live in `--exclude-pr` mode).
- **claim PR** — a pure-status-change PR (merged without a review agent when a script proves from its diff that it only claims or releases one task) that flips a task `Open → In Progress`/`Design` and lands the ownership marker on `main` *before* design or implementation, so "someone is working on this" is durable and board-visible (`/drive` Phase 1).
- **IPM** — Iteration Planning Meeting: the Monday commit that picks the week's work from candidates and cuts, revises estimates, and commits the picks in queue order (no hour budget) (`/ipm`, optional/ad-hoc — no longer auto-invoked by `/ccxp`).
- **IPM commit** — the moment the (optional, ad-hoc) IPM writes `dev/JOURNAL/<Mon>-ipm-weekly.md` with the committed list, cuts, and execution order, and stamps `scheduled:` on every picked task (`/ipm` step 5).
- **kind-scaled** — documentation whose required depth and sections scale to the change kind: docs-class tasks omit the code-only sections, code-class tasks include them (`/drive` Phase 3.0).
- **peer mode** — the default mode (disable with `CCXP_PEER_MODE=0`) where parallel sessions (cron + interactive) coordinate via a durable `claimed_by:` lock on `main`, replacing the older one-session-per-clone assumption (`/drive` Phase 1).
- **scheduled** — a task-frontmatter date (always a Monday) recording when the task was last scheduled; set softly by `/task queue` (next Monday) and firmly at IPM commit (this Monday); update-forward-only, never removed (`lifecycle.md`).

## Quality & process

- **cc-owned** — *(retired)* the old per-session PR label + marker comment for anti-steal; replaced by **PR ownership derived from the task claim** — a stranded marker under a dead session was the recurring pain, and a PR is now owned by whoever holds its task (`task_claim.sh pr-owner`, `/pr address` §1.6).
- **PR ownership (derived)** — a PR is owned by whoever owns the **task it implements** (that task's `claimed_by: cc1-<machine-id>:<path-hash>` on `main`); there is no separate PR-resident ownership state. Resolved by `task_claim.sh pr-owner <pr>` → `mine`/`free`/`untracked`/`owned:<by>`/`unknown`; a dead owner's claim self-clears via release-on-pickup or the reclaim sweep.
- **code-class / docs-class** — the change classification that routes `/drive`: code-class invokes TDD before implementing; docs-class skips TDD and uses lighter verification (`/drive` Phase 3.0).
- **decide-don't-wait** — the maintainer policy to make and record a defensible call rather than escalate-and-wait, reserving blocking escalation for genuinely un-decidable forks, irreversible actions, or missing access (`/drive`).
- **design-score** — a deterministic 0–100 scorer for a design doc's structural quality, gating `/drive` Phase 2 → 3 before any code is written.
- **trusted author** — a PR author besides the gh user that a repo lists in `dev/address-pr-trusted-authors.txt` on its default branch; `/pr address` may review and merge their PRs, without writing to the PR head (§1.4).
- **hard gate** — the pre-merge check that must pass before merge: CI green, review comments resolved, test-plan boxes ticked, pipeline verified (`/pr address` §2.a).
- **P0 escape hatch** — the Slack escalation that preempts the normal queue for production-down / customer-blocked / security incidents, bypassing normal queue/IPM discipline (`/task`).
- **quality-probe** — a record-and-warn skill that measures per-task code metrics (shellcheck, coverage, complexity, duplication, code-scanning alerts) on touched files into an append-only scoreboard.
- **ratchet** — a discipline where a metric may only hold or improve, never regress; considered as the quality-probe's name but rejected because its posture is record+warn, not a hard gate.
- **record + warn** — a non-blocking posture: record the metric and emit a loud warning on regression, but let the merge proceed (contrast with a hard gate).
- **thread (owner handle)** — a named topic in the ccxp-agent ledger (slug such as `kind-arm64`) with a state, at most one open question, links to tasks, PRs and jobs, and a briefing file; with the task id (`T<id>`) it replaces the old n/r/k refs, and the owner answers per thread with `<handle>: <answer>` (`agent-pairing/threads.md`, `hud/scripts/ledger.md`).
- **Slack escalation protocol** — the configured-channel-based gate where `/drive` posts design questions, blockers, and scope checks, tracking replies in `.claude/state/drive-threads.json` (`/drive`, `DRIVE_ESCALATION_CHANNEL_ID`).

## Repos & sessions

In force (T20261213-371253): the soft switch rule (T20261214-664125), the autopilot binding (T20261214-213302), the data keyed by repo slug (T20261214-220182), `/task` reading and writing the session's repo (T20261214-100864) and `/drive` working it from a fresh clone (T20261214-565295).

- **active repo** — the repo this session's `/autopilot`, `/drive` and `/task` act on: the session record's `active_repo` set by a soft switch, else the cwd repo (`/repo`, `_session/session.sh active-repo`).
- **autopilot binding** — the target repo's slug and clone path stored in the session record from `/autopilot on` until `/autopilot off`, which keeps every autopilot call and wake on that repo and makes `/repo switch` refuse (`/autopilot`, `/repo`).
- **hard switch** — *(deferred)* opening another repo in a new ccx session (`cd <path> && ccx --anchor <anchor>` in a new tmux window) instead of re-pointing this one; today only printed by a refused soft switch (`/repo`).
- **soft switch** — `/repo switch`: re-pointing this session's active repo without a directory change, allowed only when the target resolves to the same `CLAUDE_CONFIG_DIR` and GitHub account and refused while an autopilot binding exists (`/repo`).
- **target repo** — the repo one autopilot cycle or one `/task` or `/drive` run acts on (the active repo, or the clone an autopilot binding holds), not a task's `target-repo:` field, which names where a cross-repo change lands (`/autopilot`, `/repo`).
