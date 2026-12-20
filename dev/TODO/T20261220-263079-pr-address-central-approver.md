---
status: In Progress
estimation: 1
source: owner conversation 2026-12-20 ("do D")
description: let a repo name a central approver repo whose pr-approve.yml /pr address dispatches
type: feature
claimed_by: cc1-50ac6891:631e2993beaee92c
claimed_role: interactive
claimed_session: 2bcc17df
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
