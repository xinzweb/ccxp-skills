---
status: Done
estimation: 1
type: feature
source: Owner answer n179 2026-12-11 (all recommended); sub-task 8 of T20261211-307689
related: T20261211-307689, T20261211-135660
depends_on: [T20261211-599533]
description: Small scoping fixes: idle wake, rule-book stamp, alerts duty owner, persona and terms locks
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-336874: Small scoping fixes: idle wake, rule-book stamp, alerts duty owner, persona and terms locks

## Problem

- **Type**: feature (sub-task 8 of T20261211-307689; design in that file)
- The minor shared-state items of the umbrella inventory (section 5).

## Design

- **Alerts duty owner rule** (owner decision d115, decided Q7): the dispatcher checks #slack-automation-alerts and starts one `labrun-rca` job per unanswered failure alert; with several sessions exactly one owns that duty.
  - Owner = the oldest live session in the registry (`started_at`, ties by session id), computed on demand by `session.sh is-primary` (`_session/session.sh`); nothing is stored, so ownership follows liveness.
  - Never zero: when the owner dies the next oldest live session becomes the owner at its next check; an unresolved caller or an absent registry counts as owner (fail open, today's behavior).
  - Never two: every resolved session computes the same oldest live session, so only one passes; the others print nothing and exit 1 ("not due") before touching `last-check`.
  - Test: `tests/session_scoping_fixes.bats` (alerts cases).
- **Idle wake**: `next-at` per session label (`iw-next-file`, `agent-pairing/scripts/idle-wake.sh`); an unregistered session keeps the profile-wide file.
- **Rule-book stamp**: `.surfaced.<session id>` (`rulebook-pending-stamp-file`); `clear` removes all stamps.
- **Locks**: terms write under `wtf.json.lock` (`terms-update`), persona refresh under `ccxp-persona-check.lock` with a re-check inside the lock; both fail open to today's unlocked behavior when the lock cannot be taken.
- **Persona unchanged**: the persona already calls these scripts and reads their output, so no persona edit is needed.
- **Authz** stays profile-wide (decided Q8): no change.

## Scope

- Idle wake `next-at` per session: `ccxp-idle/<label>/next-at`.
- Rule-book surfaced stamp per session id.
- Alerts check runs only in the oldest live session (decided Q7); others return not due.
- One lock file each around the persona refresh write and the terms write.
- Authz stays profile-wide, no per-repo override (decided Q8).

## Test plan

- [x] Bats: two registered sessions, only the oldest passes `alerts-due.sh check`; idle wake files separate; concurrent terms writes lose nothing (`tests/session_scoping_fixes.bats`).

## Done criteria

- [x] Each item above covered by a test (`tests/session_scoping_fixes.bats`: alerts owner, idle wake, rule-book stamp, terms lock, persona lock); no profile-wide state left that two sessions overwrite.

## Closed (2026-12-12)

- Shipped in PR #273: alerts duty owner (`session.sh is-primary`, `alerts-due.sh check`), per-session idle-wake `next-at`, per-session rule-book surfaced stamp, one lock file each around the terms write and the persona refresh.
- Evidence: `tests/session_scoping_fixes.bats` (10 cases) plus the related existing files (`alerts_due`, `idle_wake`, `rulebook_pending`, `terms`, `terms_hook`, `persona_check`, `session_registry`, `lock`) all green locally; full `bats tests/` not run (can hang on gh-go/bus/terms tests).
- Persona file unchanged: no edit was needed, so no consent or authorization rule was touched.
- Takes effect after the next plugin release; no release, tag or version bump here.
- Quality probe: skipped (not run in this autopilot cycle).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate invocation; tests written with the change.
- Verification (`ccxp-skills:verification-before-completion`): evidence gathered before the PR, see Closed.
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck.
- Receiving code review: see PR.
