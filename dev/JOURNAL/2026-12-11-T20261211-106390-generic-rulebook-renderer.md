---
status: Done
estimation: 2
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: Generic rule book renderer: ccxp-decisions.json to markdown grouped by tier codes (slice 3a of T20261112-143063)
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261211-106390: Generic rule book renderer: ccxp-decisions.json to markdown grouped by tier codes (slice 3a of T20261112-143063)

## Problem

- Slice 3a of umbrella T20261112-143063: ship a generic renderer in the plugin.
  - Input: the decisions log (`ccxp-decisions.json`, format in `agent-pairing/decisions.md`). Output: a markdown rule book grouped by tier codes.
  - Tier codes and titles come from an optional config file passed in; no company or customer names baked in.
- Scope
  - Deterministic output (stable order, no timestamps); only active decisions are rendered.
  - Designed from this repo's decisions-log schema alone; bats tests with a synthetic fixture (no company or customer data).
- Done looks like
  - Same input yields byte-identical output; superseded and retired entries are excluded; bats green.

## TLDR

- **Type**: feature (slice 3a of T20261112-143063)
- **Problem**: no generic way to turn `ccxp-decisions.json` into a tier-grouped markdown rule book; the only renderer is company-specific.
- **Solution**: `agent-pairing/scripts/render-rulebook.sh` (jq only): active decisions grouped by tier code, titles from an optional config file, deterministic output.

## Context

- Input schema: `agent-pairing/decisions.md` "Schema (version 1)"; entries have `ref`, `text`, `quote`, `scope`, `enforced_by`, `status` (verified, read from that file).
- The log has **no tier field**, so the tier code must come from the entry itself (decision below).
- Path of the rule book comes from `agent-pairing/scripts/rulebook-path.sh` (slice 1); the renderer does not read that key, the caller passes `--out` (slices 3b and 2 wire it).
- Reader normalisation reference: `decisions-read` in `hud/scripts/ledger.sh` (drops entries without a `d<n>` ref or text; unknown status reads as active).

## Solution

- Usage: `render-rulebook.sh [--decisions <file>] [--config <file>] [--scope <s>] [--out <file>]`.
  - Decisions file: `--decisions`, else `CCXP_DECISIONS_FILE`, else `${CLAUDE_CONFIG_DIR:-~/.claude}/ccxp-decisions.json`. Read-only.
  - Output: stdout, or `--out` written atomically (temp file + `mv`). Missing or invalid-JSON input exits non-zero and writes nothing.
- Tier code of a decision: a leading `[CODE]` in `text` (code = `[A-Za-z0-9._-]+`, then optional spaces); the marker is stripped from the rendered text unless nothing would remain.
  - No `tier` field: the writer (`decisions-read` in `hud/scripts/ledger.sh`) rebuilds each entry from a fixed key list, so an extra key would be dropped on the next write.
  - The convention is documented in `agent-pairing/decisions.md` and `agent-pairing/rulebook.md`; an entry without a marker is untiered.
- Config (optional JSON): `{"title": "...", "intro": "...", "untiered_title": "...", "tiers": [{"code": "...", "title": "...", "description": "..."}]}`.
  - Order of `tiers` is the section order; titles come only from here, nothing baked in. Duplicate codes: the first wins. An entry without a string `code` is ignored.
  - With a config, only configured codes are tiers: a `[WIP]`-style prefix that is not configured stays in the text and the entry is untiered. Without a config, every code found is a tier, sorted in byte order (`LC_ALL=C` semantics, jq codepoint sort).
  - Untiered entries go last under `untiered_title` (default `Other`). Configured tiers with no active decision are omitted.
  - A missing or invalid-JSON config exits non-zero and writes nothing.
- Rendering: all scopes by default, `--scope <s>` keeps exact matches only (same as `decision list --scope`). Entries read like `decisions-read`: dropped without a `d<n>` ref or text, and rendered unless `status` is `superseded` or `retired` (an unknown status reads as active, as in the writer). A duplicate ref is rendered each time (`ledger.sh check` reports it). The archive file is never read: active entries never move there.
  - Within a tier sorted by ref number ascending. Entry line `- **d3**: text`, then nested `Scope:` (only when not `global`), `Quote:` and `Enforced by:` bullets, each omitted when empty; `context`, `source` and timestamps are left out. Free text is passed through unescaped (one line, newlines folded).
  - No timestamps, counters or dates, so identical input gives byte-identical output.
  - A `schema` newer than 1 is refused (non-zero exit), like the writer.
- Alternatives rejected:
  - An optional `tier` field on the entry: the writer drops unknown keys, so it could not survive a write.
  - Tier from `scope`: scope already means global or repo, mixing it would break `decision list --scope`.
  - A new `--tier` option on `ledger.sh decision add`: widens the writer and the schema for a renderer-only need; the text prefix needs no writer change.
  - Python or a sourced `ledger.sh`: jq is already the plugin's JSON tool, and `ledger.sh` is a CLI without a sourceable reader.

## Test plan

- [ ] `tests/render_rulebook.bats` with a synthetic fixture (`tests/fixtures/rulebook-decisions.json`, generic tier codes and text only):
  - superseded and retired entries are excluded; active ones render
  - tier grouping, config order and titles, unknown code after configured, untiered last, empty tier omitted
  - `[CODE]` prefix stripped; with a config an unconfigured prefix stays in the text; `--scope` filter; unknown status renders; schema 2 refused; invalid config exits non-zero
  - same input twice is byte-identical; no date or timestamp in the output
  - no config works; missing input and invalid JSON exit non-zero without creating `--out`
  - `--out` writes the file; the real profile dir is never touched (temp files only)
- [ ] `shellcheck` on the script; `bats tests/render_rulebook.bats tests/rulebook_path.bats`; CI green.

## Done criteria

- [ ] Same input yields byte-identical output: `tests/render_rulebook.bats` (determinism test).
- [ ] Superseded and retired entries are excluded: `tests/render_rulebook.bats` (status test).
- [ ] Tier codes and titles come from the optional config; no company or customer names in the plugin: config test plus `agent-pairing/scripts/render-rulebook.sh`.
- [ ] Documented in `agent-pairing/rulebook.md` (slice list points at the script and the tier rule).

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `agent-pairing/decisions.md` | Schema section | input format |
| `agent-pairing/rulebook.md` | Slices section | doc to extend |
| `agent-pairing/scripts/rulebook-path.sh` | whole | sibling reader (not called) |
| `hud/scripts/ledger.sh` | `decisions-read` | normalisation rules mirrored |

## Closed (2026-12-11)

- Shipped in PR #149 (design in PR #148, claim in PR #147): `agent-pairing/scripts/render-rulebook.sh`, `tests/render_rulebook.bats` (19 cases), fixtures `tests/fixtures/rulebook-decisions.json` and `rulebook-tiers.json`, docs in `agent-pairing/rulebook.md` and `agent-pairing/decisions.md`.
- Done criteria met: determinism, status exclusion and config-driven titles are covered by `tests/render_rulebook.bats`; related suites (`rulebook_path`, `skill_script_contract`, `profile_dir_lint`, `agent_pairing`, `single_skill_rules`, `lint_refs`) pass, 145 tests; the full `bats tests/` was not run (can hang on gh-go/bus tests).
- Design-review one-liners pinned in tests: lenient config shape, header-only output for an empty result, duplicate tier codes.
- Code review fixes: whitespace-only text after a prefix, empty scope, trailing-newline refs, output mode 644, missing option values (tests added). Byte-order tier sorting kept and documented (deterministic; a config gives any order).
- Quality probe: shellcheck clean (no findings); kcov and code-scanning not available.
- Quality regression (max_fn_lines,file_loc): a new script and its tests add lines by construction; the jq program is one long heredoc function (render-rulebook-jq) kept whole so the filter reads top to bottom.
- Unchanged by this task: wiring `--out` to the configured rule book path (slices T20261211-419206 and T20261211-412627); the release stays with the owner.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no separate invocation; tests written alongside the script, red/green loop run by hand (code-class)
- Verification (`ccxp-skills:verification-before-completion`): yes, fresh test and shellcheck runs before the PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, two test failures were a test-string clash and a profile-dir lint, fixed directly
- Receiving code review (`superpowers:receiving-code-review`): no, design reviews raised gaps that were folded into the design
