---
status: Done
estimation: 1
source: owner conversation 2026-12-20 ("do D")
description: let a repo name a central approver repo whose pr-approve.yml /pr address dispatches
type: feature
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261220-263079: /pr address central approver (`.github/pr-approver`)

## Problem

- **Type**: feature
- A repo without its own `pr-approve.yml` / merge-bot secrets (e.g. synxdb-agent) cannot get the bot approval, because the App secrets live only in a central repo (synxdb-team).
- Owner decision: "do D": the repo names a central approver in a config line; `approve-dispatch.sh` dispatches that repo's workflow.
- Design:
  - Config: `.github/pr-approver`, one `owner/repo` slug (blank and `#` lines ignored), read from the default branch via `gh api`.
  - Present and valid: check `pr-approve.yml` on the approver (`-R`), dispatch `-R <approver> -f repo=<bare repo name> -f pr_number -f commit_sha`, poll this PR's own reviews as today.
  - Absent (404): behaviour unchanged. Malformed or unreadable: fail closed, new exit `15` `bad-approver`, nothing dispatched. Approver workflow missing: exit `10`.
- Done when: bats cover present, absent, malformed, workflow missing; `pr/verbs/address.md` documents the file and exit 15; MINOR, no release or bump.

## Closed (2026-12-20)

- Shipped in the PR of branch `t20261220-263079-central-approver`: `address-pr/scripts/approve-dispatch.sh` reads `.github/pr-approver` (default branch) and dispatches the approver's `pr-approve.yml` with `-R`; new exit `15` (`bad-approver`).
- Met: present, absent, malformed, unreadable and approver-workflow-missing cases covered in `tests/address_pr_approve_merge.bats`; docs in `pr/verbs/address.md`.
- No release, bump or tag (MINOR, rides the next release).

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, stubs and tests written together with the script change
- Verification (`/check done`): yes, bats runs before push
- Diagnosing bugs: no, did not get stuck
- Receiving code review: no, none at write time
