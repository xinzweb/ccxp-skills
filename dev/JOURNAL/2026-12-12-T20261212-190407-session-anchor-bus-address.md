---
status: Done
estimation: 1
depends_on: [T20261212-574891]
source: sub-task of T20261212-346166 (design PR #360, owner approved 2026-12-12), job #1088
related: T20261212-346166
type: feature
description: bus address is profile/anchor built from the registry; anchors that slugify alike are refused
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-190407: Session anchor: bus address from the anchor, slug-clash refusal

## Problem

- **Type**: feature
- Sub-task of the session-anchor design (`dev/TODO/T20261212-346166-session-anchor-named-session-identity.md`, sections cited below).
- Bus address `<profile>/<anchor>` from the registry; unknown anchor rejected with nothing written; two anchors with the same bus slug refused (design section 6). T20261211-135660 stays as the base. Test: `tests/bus.bats` address case.

## Closed (2026-12-12)

- Shipped in the PR that moves this file (claim PR #364). Done: the bus address `<profile>/<anchor>` is built from the registry label (the anchor); `bus_resolve_session` now registers a session the registry only matched by its cwd fallback, so a second session on a held anchor is registered `unanchored-<pid>` instead of sharing the holder's address; `bus_claim_session` no longer allocates `-2`, it refuses a slug held by another live session (warning, nothing written); unknown anchor still exits 3 with nothing written.
- Tests: `tests/bus.bats` address case (anchor address, unknown anchor, same-slug anchors refused), `tests/bus_sessions.bats` and `tests/bus_slots.bats` former "-2" cases adjusted. bus, bus_sessions, bus_slots all green.
- Quality probe: not run (sub-agent job).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, tests adjusted alongside the change
- Verification (`ccxp-skills:verification-before-completion`): yes, test runs above
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no
- Receiving code review: see PR
