---
status: Done
estimation: 1
source: conversation 2026-10-14 (user: "i like /epic, we can add command like drive|status|refresh")
related: [T20261012-333879]
description: New /epic skill — status, refresh, and a sequential epic-driven /drive loop
claimed_by:
claimed_role:
scheduled: 2026-12-07
claimed_takeover_from:
---

# T20261014-144630: /epic skill (status | refresh | drive)

## Problem

- **Type**: feature
- Epics (`dev/EPICS/E<n>-*.md`) are read-only to the tooling; nothing drives an epic's member tasks, and `queue.md` order ignores epic membership.
- Done looks like: `/epic status|refresh|drive` ships with a tested script, passes the skill-quality gate, and is indexed in `README.md`.

## Design

- `drive <E<n>>`: members in epic-file order; skip-and-record done / peer-claimed / `Blocked by` open / SUPERVISED; plain (other-repo) members listed as not driveable.
- One fresh sub-agent per task runs `/drive <TID>`; failures are summarized and the loop moves on; final report orders leftovers by deadline, then `queue.md` position.
- `refresh`: `epic-links.sh sync` + `lint`, report moved/plain members, propose (never auto-add) related `dev/TODO` candidates.
- `status`: read-only member table plus `epic-status.sh render`.
- Deterministic parts in `epic/scripts/epic.sh` (`tests/epic.bats`); loop and judgment stay in `epic/SKILL.md`.
- Model-invocable like every skill; the description wording ("explicitly asks") restricts it.

## Done criteria

- [x] `epic/SKILL.md`, `epic/scripts/epic.sh`, `tests/epic.bats`, baseline score recorded.
- [x] README index, `_taskid/README.md`, `/ccxp` pointer updated.
- [x] PR merged; one real `/epic drive` dry run on a small epic observed (the dry run is `epic.sh plan`; see Closed).

## Closed (2026-12-14)

- Shipped in commit `029408c` (`feat(epic): /epic status|refresh|drive skill`), with follow-ups `c12c125` and `e02eee4`, all on `main`; claim taken over in PR #412 (stale claimant `cc1-50ac6891:e68b46eab14758b1`, owner's words "n174, just claim it").
- Verified on `main` at close: `epic/SKILL.md`, `epic/scripts/epic.sh`, `tests/epic.bats` present; `bats tests/epic.bats` 16/16 ok; README index row at `README.md:120`; `_taskid/README.md:81-85` points at the epic-links tooling.
- Dry run: `epic.sh plan` run read-only on E1, E2, E3 and E4, all print verdict lines without error (E3 lists its In Progress member with its claimant). No live `/epic drive` loop was run, because it would drive and merge member tasks of other claimants.
- Design-score gate (Phase 2) not applied: this close PR changes no code, the implementation predates the claim; the task file scores 53/100 under the code-design rubric.
- Follow-up tasks filed: none.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, docs-class close, no code changed in this PR
- Verification (`ccxp-skills:verification-before-completion`): yes, bats and `epic.sh plan` run fresh before the close
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review: pending, /address-pr review on this PR
