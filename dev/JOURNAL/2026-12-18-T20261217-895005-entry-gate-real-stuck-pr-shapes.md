---
status: Done
estimation: 2
source: 'owner "gate bug, fix it." (issue #647), job #112, read-only check of 9.4.0 against five real stuck PRs'
related: T20261217-307599
description: Entry gate admits the real shapes of five stuck PRs, written by removed clones, without opening a steal path
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261217-895005: entry gate admits the real shapes of the stuck PRs

## Problem

- **Type**: bug
- 9.4.0 admits 1 of 5 real stuck PRs (synxdb-build-pipeline #5848, #5849, #5851, #5853; synxdb-team #854 passes). Each fails for a reason the fixtures of T20261217-307599 did not model.
- #5848 (claim-only) and #5849 (claim plus `.gitignore`): the head claim is by a removed worktree of this machine, not the clone running the gate; #5849's base task file also has no `claimed_by` line (`pr-head-claim` demanded one).
- #5851 (close): the diff is the move plus a `dev/TODO/queue.md` strike line, so `--close` (move alone) refused.
- #5853 (docs on a task held by a removed clone): task body plus `dev/docs/*.md`; no admit existed for an `owned:` verdict.

## Rules added (threat analysis)

- **Dead-clone claim** (`claim-only:dead-clone`, `claim-in-pr:dead-clone`): the head claim may be another clone of this machine (`cc1-<this machine>:<hash>`) whose `task_claim.sh host-state` is `gone` or `dead` (not `orphan`: a stale lock outranks the registry there). Main holds no claim, so nobody is displaced; a live clone, another machine, a human name, a doubt (`unknown`) stay refused. Author is never the identity: the claimant id is.
- **Base without a `claimed_by` line**: two racing claim PRs of one base insert different claim lines at the same place, so the second conflicts; the line is no longer required.
- **Close bookkeeping**: `--close` also admits `dev/TODO/queue.md` (removed lines only, each naming the task) and `dev/EPICS/*.md` (every changed line names the task): exactly what the strike and `epic-links.sh sync` write. Any other file refuses.
- **Docs on a dead holder's task** (`docs-dead-holder`, `--docs`): holder on main is a clone of this machine that reads reclaimable and no other open PR names the task; the task file keeps its whole frontmatter byte for byte; every other file is a doc by `is-doc-path`, never under `dev/TODO` or `dev/PARKING`. The claim is never changed, so nothing is stolen; a holder on another machine or a live one still exits 21.

## Not done

- A docs PR that does not touch the task file; a close PR with an epic edit beyond the task's own line; a claim by a clone of another machine; an implementation PR on an owned task.
- SemVer: MINOR (changed behaviour of an existing skill, new `admitted` values).

## Closed (2026-12-18)

- Shipped in PR #659 (merged): `claim-only:dead-clone`, `claim-in-pr:dead-clone`, `--close` with the queue strike and epic link lines, `docs-dead-holder`, merge-base comparison, `merge.sh` pins for every new value.
- Independent review of #659 found 3 majors (orphan outranks the registry, docs lacked the open-PR check, a second `claimed_by` line could slip in) and several minors; all fixed before merge.
- Real PRs: build-pipeline #5848 and #5851 admitted; #5849 and #5853 defer while their holders' clones still exist and read `alive`.
- SemVer: MINOR. Not released.
