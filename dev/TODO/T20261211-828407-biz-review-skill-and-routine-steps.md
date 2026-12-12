---
status: In Progress
estimation: 1
type: feature
source: Owner request "setup business routines", 2026-12-11
description: Generic /biz-review skill (configured sections, queue-health, needs-reply email-digest) plus cross-plugin routine steps
claimed_by: cc1-50ac6891:561c1ae639182f00
claimed_role: interactive
scheduled: 2026-12-07
---

# T20261211-828407: generic `/biz-review` skill (read-only) and cross-plugin routine steps

## TLDR

- Ship a generic, read-only `/biz-review` that runs whatever sections a profile config names and prints one green/amber/red report with the top 3 actions.
- Let a routine step name a skill of another installed plugin (`<plugin>:<skill>`), validated with a clear error.
- Built-in generic sections: `queue-health` and a needs-reply `email-digest`. Everything company-specific lives in another plugin and the profile config.
- Scope narrowed 2026-12-11 (owner: "build biz-review with the split"); design approved in-conversation 2026-12-11.

## Problem

- **Type**: feature
- A routine step could only be a ccxp-skills skill in practice: `agent-pairing/scripts/routine-config.py` accepted `<plugin>:<skill>` with no validation at all (any prefix passed), and a bare name had to exist here.
- No skill assembles several read-only sections into one report; `business-review` ran `/todo hub` only.
- `/email-triage` has no needs-reply filter, deadline/amount extraction or "waiting more than N days" flag.

## Solution

- `routine-config.py`: `<plugin>:<skill>` must be well-formed (lowercase, digits, hyphens) and the plugin must be in `installed_plugins.json` (skipped when that file is unreadable); `ccxp-skills:<skill>` is checked against this repo. Capabilities and `allow:` are keyed by capability, not skill, so they apply unchanged.
- `biz-review/`: `SKILL.md`, `scripts/biz-review.sh` + `biz_review.py` (config parse, `queue-health`, `email-query`, `email-flag`, `assemble`), `biz-review.example.yml` (example.com style, generic names).
- Config: `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-biz-review.yml`, mode 600, a `sections:` list of `{skill, name, args, note}`.
- Alternatives rejected: vendoring other plugins' reads into this repo (company knowledge in a public repo); a prompt step type in routines (no deterministic check).
- Out of scope here: the company sections (separate private plugin) and the profile config.

## Test plan

- `tests/routine_check.bats`: well-formed, malformed, not-installed, `ccxp-skills:` prefix, unreadable registry.
- `tests/biz_review.bats`: config, queue-health, email-query, email-flag, assemble, example config.

## Done criteria

- [x] A `<plugin>:<skill>` step is validated with a clear error: `tests/routine_check.bats` ("a <plugin>:<skill> step needs a well-formed name and an installed plugin").
- [x] `/biz-review` reads the config, runs sections, assembles one report: `biz-review/SKILL.md` Workflow, `tests/biz_review.bats` ("assemble").
- [x] Built-ins `queue-health` and read-only `email-digest`: `biz-review/scripts/biz_review.py` `cmd_queue_health`, `cmd_email_flag`; SKILL.md forbids Gmail writes.
- [x] Example config with generic names: `biz-review/biz-review.example.yml`.
