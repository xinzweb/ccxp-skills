---
status: In Progress
estimation: 1
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: Rule book config key: path setting plus resolver (slice 1 of T20261112-143063)
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-414345: Rule book config key: path setting plus resolver (slice 1 of T20261112-143063)

## Problem

- Slice 1 of umbrella T20261112-143063: a plugin config key holds the customer rule book path (repo-relative or absolute file).
  - One resolver script returns the effective path (or empty), so the persona and hooks share one reading of the key.
  - Default none: with the key unset, nothing changes for generic users (tested).
- Scope
  - Pick the key's home following existing profile-dir settings (e.g. a `<profile>/` JSON or env var), documented in `agent-pairing/` docs.
  - Bats tests use temp config files only; never the owner's real profile files.
- Done looks like
  - Key documented; resolver prints the path when set and nothing when unset; bats covers set, unset, relative and absolute.
