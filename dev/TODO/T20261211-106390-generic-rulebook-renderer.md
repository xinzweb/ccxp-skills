---
status: In Progress
estimation: 2
source: Split from T20261112-143063 (umbrella), autopilot 2026-12-11
related: T20261112-143063
description: Generic rule book renderer: ccxp-decisions.json to markdown grouped by tier codes (slice 3a of T20261112-143063)
claimed_by: cc1-9f320372:cfee2880697ef807
claimed_role: interactive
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

- Usage: `render-rulebook.sh [--decisions <file>] [--config <file>] [--out <file>]`.
  - Decisions file: `--decisions`, else `CCXP_DECISIONS_FILE`, else `${CLAUDE_CONFIG_DIR:-~/.claude}/ccxp-decisions.json`. Read-only.
  - Output: stdout, or `--out` written atomically (temp file + `mv`). Missing or invalid-JSON input exits non-zero and writes nothing.
- Tier code of a decision (first match wins):
  - an optional string field `tier` on the entry (forward compatible; absent today);
  - a leading `[CODE]` in `text` (code = `[A-Za-z0-9._-]+`); the marker is stripped from the rendered text;
  - otherwise untiered.
- Config (optional JSON): `{"title": "...", "intro": "...", "untiered_title": "...", "tiers": [{"code": "...", "title": "...", "description": "..."}]}`.
  - Order of `tiers` is the section order; titles come only from here, nothing baked in.
  - A code found in decisions but not in config renders after the configured tiers, sorted by code, titled with the bare code.
  - Untiered entries go last under `untiered_title` (default `Other`).
  - Configured tiers with no active decision are omitted. No config: all sections derive from the codes found.
- Rendering: only `status == active`; within a tier sorted by ref number ascending. Entry line `- **d3**: text`, then optional nested `Scope:` (only when not `global`), `Quote:` and `Enforced by:` bullets. No timestamps, counters or dates, so identical input gives byte-identical output.
- Alternatives rejected:
  - Tier from `scope`: scope already means global or repo, mixing it would break `decision list --scope`.
  - A new `--tier` option on `ledger.sh decision add`: widens the writer and the schema for a renderer-only need; the `tier` field is read if someone adds it later.
  - Python or a sourced `ledger.sh`: jq is already the plugin's JSON tool, and `ledger.sh` is a CLI without a sourceable reader.

## Test plan

- [ ] `tests/render_rulebook.bats` with a synthetic fixture (`tests/fixtures/rulebook-decisions.json`, generic tier codes and text only):
  - superseded and retired entries are excluded; active ones render
  - tier grouping, config order and titles, unknown code after configured, untiered last, empty tier omitted
  - `[CODE]` prefix stripped; `tier` field wins over the prefix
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
