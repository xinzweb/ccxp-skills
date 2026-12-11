---
status: In Progress
estimation: 2
depends_on: [T20261211-267410]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Private draft file, deny-list lint, sha256 approval hash check
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-367967: customer-support run: draft_reply.sh + deny-list lint (sub-task 3 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## Problem

- `customer-support/scripts/draft_reply.sh`: writes the customer reply to a private draft file (chmod 600), prints the path, never posts.
- Lint fails on task IDs (`T\d{8}-\d{6}`), customer org/person names, internal repo names/paths, long tokens outside evidence download URLs.
- Approval = `.sha256` sidecar; a post is allowed only when the file hash matches the approved hash.
- Done: BATS with fixtures only; nothing posted anywhere.
