---
status: In Progress
estimation: 2
depends_on: [T20261211-267410]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Evidence helper wrapping partner-download-url.sh with URL verification
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-136729: customer-support run: artifact-evidence helper (sub-task 4 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## Problem

- Wraps `partner-download-url.sh` (fallback when the package has no SBOM), HTTP-verifies each URL, checks the `cloudsmith cp` bare-repo form and the artifact platform tag against the issue.
- Never prints or puts a token on a command line; refuses an artifact outside the customer-visible repo.
- Done: BATS with mocked curl/gh/cloudsmith; no real registry call.
