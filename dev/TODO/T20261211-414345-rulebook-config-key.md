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

## TLDR

- One reader script, `agent-pairing/scripts/rulebook-path.sh`, resolves the rule book path from env `CCXP_RULEBOOK_FILE` or `<profile>/ccxp-rulebook.json`.
- Unset means empty output, exit 0, nothing written: generic users are unaffected.
- Documented in `agent-pairing/rulebook.md`; bats in `tests/rulebook_path.bats` with temp files only.

## Context

- Slice 1 of umbrella T20261112-143063 (verified: split PR #142). Slices 2 (hook) and 3 (renderer, persona rule) read the key through this script.
- Profile settings already live as small JSON beside the profile (`hooks/persona-check.sh:13` state file `ccxp-persona-check.json`), with the dir from `_session/profile-dir.sh`; this key follows that pattern.

## Solution

- Key home: `<profile>/ccxp-rulebook.json` holding `{"path": "<file>"}`, with env `CCXP_RULEBOOK_FILE` taking precedence (`agent-pairing/scripts/rulebook-path.sh:12-26`).
- Relative paths resolve against `CCXP_RULEBOOK_BASE`, else the git top level, else the cwd; `~/` expands (`rulebook-path.sh:29-43`).
- Alternatives rejected:
  - A key inside `settings.json`: the plugin must not edit or depend on that file's shape, and `agent-pairing.sh` already guards it.
  - Per-repo key only: the persona runs across repos, so one profile-level key is the simpler default.

## Test plan

- `bats tests/rulebook_path.bats`: unset, env, config file, relative, tilde, malformed JSON, no writes.
- `bats tests/profile_dir_lint.bats` and `bats tests/persona_check.bats` stay green (no bare `~/.claude`, no persona change).

## Done criteria

- [x] Key documented: `agent-pairing/rulebook.md` and the `agent-pairing/SKILL.md` cross-reference.
- [x] Unset means no change: `tests/rulebook_path.bats` tests 1-2 and 9.
- [x] Set resolves absolute, relative and tilde paths: tests 3-8.
- [x] Reader never writes: test 10.

## Closed (2026-12-11)

- Shipped in the T20261211-414345 PR (see the JOURNAL file's PR link in git history); config key and reader only, no release or version bump.
- Met: all Done criteria above. Follow-ups already filed: T20261211-106390, T20261211-419206, T20261211-412627.
- Quality probe: docs and shell only; no regression recorded.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, small helper with tests written alongside
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 evidence below
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no findings
