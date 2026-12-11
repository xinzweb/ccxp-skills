---
status: Done
estimation: 2
depends_on: [T20261211-267410]
source: split of T20261020-131330 (autopilot big-task split, 2026-12-11)
related: [T20261020-131330]
type: feature
description: Evidence helper wrapping partner-download-url.sh with URL verification
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-136729: customer-support run: artifact-evidence helper (sub-task 4 of T20261020-131330)

Design: [customer-support-run-design.md](../docs/customer-support-run-design.md)

## Problem

- Wraps `partner-download-url.sh` (fallback when the package has no SBOM), HTTP-verifies each URL, checks the `cloudsmith cp` bare-repo form and the artifact platform tag against the issue.
- Never prints or puts a token on a command line; refuses an artifact outside the customer-visible repo.
- Done: BATS with mocked curl/gh/cloudsmith; no real registry call.

## Closed (2026-12-11)

- Shipped in PR #121: `customer-support/scripts/artifact_evidence.sh` and `tests/customer_support_artifact_evidence.bats` (17 tests, mocked curl, cloudsmith and `partner-download-url.sh`; no real registry call).
- Met: URL HTTP verification (URL via curl stdin config, tokens masked), customer-visible-repo refusal, bare-repo `cloudsmith cp` check (dry run by default), platform-tag check, no `--token*` argument.
- Unverified: `partner-download-url.sh` lives only in synxdb-build-pipeline; its call form `<artifact-file> <label>` is assumed and must be confirmed when `run` wires it in.
- Quality probe: shellcheck 0 findings; other scanners not installed (skipped).

## Skills invoked

- TDD (`superpowers:test-driven-development`): no — not invoked; tests written alongside the helper
- Verification (`superpowers:verification-before-completion`): no — verified by running the BATS file and shellcheck directly
- Systematic debugging (`superpowers:systematic-debugging`): no — regex bug fixed on first diagnosis
- Receiving code review (`superpowers:receiving-code-review`): no — no findings
