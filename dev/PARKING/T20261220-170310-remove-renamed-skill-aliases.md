---
status: Parked
estimation: 1
source: owner request, job 1388, 2026-12-20
type: chore
description: Remove the deprecated alias skills left by the two-tier rename (next MAJOR)
related: T20261220-277266
---

# T20261220-170310: Remove the deprecated alias skills left by the two-tier rename (next MAJOR)

## Problem

- **Type**: chore
- Delete the 23 forwarder `SKILL.md` files (the old skill directories keep their scripts until moved) (address-pr, gcpr, land, cleanup-branch, labrun-rca, nightly-rca, nightly-check, email-triage, inbox-clean, slack-check-reply, design-score, quality-probe, secrets-check, proof-read, verification-before-completion, customer-support, verify-site, memory-to-skill, translate-patent, 1password-env-setup, help-net, biz-review, diagnosing-bugs), the shared notice helper rows, lint exemptions with `remove_by` this task, and the README Renamed table.
- Deleting the aliases is the next MAJOR release; parked until the owner plans one.
- Part of T20261220-277266. Versioning: adds routers and aliases (MINOR); no version bump, tag or release.
