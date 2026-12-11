---
status: Done
estimation: 2
depends_on: [T20261211-267410]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Private draft file, deny-list lint, sha256 approval hash check
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-367967: customer-support run: draft_reply.sh + deny-list lint (sub-task 3 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## Problem

- `customer-support/scripts/draft_reply.sh`: writes the customer reply to a private draft file (chmod 600), prints the path, never posts.
- Lint fails on task IDs (`T\d{8}-\d{6}`), customer org/person names, internal repo names/paths, long tokens outside evidence download URLs.
- Approval = `.sha256` sidecar; a post is allowed only when the file hash matches the approved hash.
- Done: BATS with fixtures only; nothing posted anywhere.

## Done criteria

- [x] Private draft, chmod 600, path printed, never posts: `tests/customer_support_draft_reply.bats` ("clean text drafts", "script never invokes gh or posts").
- [x] Lint on task ids, paths, long tokens, deny-list: same file, the lint tests.
- [x] Deny-list configurable, no real names in the repo (`CS_DENYLIST_FILE` / `CS_DENY_TERMS`, placeholder fixtures only): `customer-support/scripts/draft_reply.sh:20-27`.
- [x] sha256 approval hash check: the approval tests.

## Closed (2026-12-11)

- Shipped in the PR titled "feat(customer-support): draft_reply.sh + deny-list lint (T20261211-367967)"; BATS with fixtures only, nothing posted anywhere.
- Quality probe skipped for the line-count budget; code is one script with a BATS file (fixtures only).
- No follow-ups filed; the `run` orchestration wiring stays with sibling sub-tasks of T20261020-131330.

## Skills invoked

- TDD (`superpowers:test-driven-development`): no, tests written alongside the script
- Verification (`superpowers:verification-before-completion`): yes, test run before the PR
- Systematic debugging (`superpowers:systematic-debugging`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see PR review comment
