---
status: In Progress
estimation: 1
source: owner correction in chat, 2026-12-11 (decision d99)
related: T20261028-392844
description: restore the default triage --task tracking comment; synxdb-support is internal-only
type: bug
claimed_by: cc1-9f320372:f59fc7be457357f7
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-734931: customer-support: triage --task posts the tracking comment again (internal-only support repo, d99)

## Problem

- **Type**: bug
- PR #135 (T20261028-392844, shipped in 7.0.0) made `triage --task <ref>` post NO tracking comment by default (opt-in `--task-comment`).
  - Its premise was that synxdb-support issues are customer-readable. That premise is wrong.
- Owner: "I believe the PR 135 is a wrong behavior. The context is that /customer-support only deal with internal customer support team, not external customer facing issues, hence we need to let internal customer support team knows about the developer updates."
- Owner decision d99 (repo:ccxp-skills): "/customer-support serves the internal customer-support team only (synxdb-support issues are internal, not customer-facing); developer updates such as the triage --task tracking comment should be posted there."
- This supersedes the premise of T20261028-392844 / PR #135.

## Design

- `transition.sh triage --task <ref>` posts `Tracked internally as [<ref>](<url>) — <title>` by default again.
  - `--no-task-comment` still opts out (wins over everything).
  - `--task-comment` stays accepted as an explicit opt-in no-op, so 7.0.0-era scripts keep working.
- `/customer-support run` (run.md line 15, design doc, T20261020-131330) passed `--no-task-comment` only for the customer-visibility reason that d99 overturns.
  - Decision: `run` triages with `--task <repo>#T<id>` and posts the comment too.
- Update `customer-support/SKILL.md` "Tracking comment", run.md, `dev/docs/customer-support-run-design.md` and the bats (stubbed `gh`: default posts, `--no-task-comment` suppresses, `--task-comment` accepted).
- Dry-run only; no release or version bump.

## Done criteria

- Bats green; docs no longer state the customer-readable premise for the support repo.
