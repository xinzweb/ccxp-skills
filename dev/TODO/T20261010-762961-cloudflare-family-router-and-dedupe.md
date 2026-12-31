---
status: Open
scheduled: 2026-10-12
estimation: 5
depends_on: [T20261211-286460]
source: split from T20260928-101526
related: [T20260928-101526]
description: Cloudflare family - router description, 'not for' lines, drop duplicated references
claimed_by:
claimed_role:
---

# T20261010-762961: Cloudflare family: router description, 'not for' lines, drop duplicated references

## TLDR

- **Type**: chore
- **Problem**: `cloudflare` claims "any Cloudflare development task" and ships 7 reference dirs (6,254 lines) that duplicate sibling skills; siblings have no routing lines.
- **Solution**: make `cloudflare` a fallback router, add a "Not for X, use Y" line to each sibling, replace the 7 duplicate dirs with pointers to the sibling skills. The vendored-skill policy is an owner decision, filed as T20261211-286460.

## Problem

- **Type**: chore
- `cloudflare/SKILL.md:3` says "Use for any Cloudflare development task", so it competes with its 10 siblings (verified: `head -8` of each SKILL.md).
- 7 dirs under `cloudflare/references/` duplicate a sibling skill (verified, `wc -l`: 6,254 lines total):
  - `agents-sdk` (832) -> `agents-sdk` skill
  - `durable-objects` (949) -> `durable-objects` skill
  - `sandbox` (847) -> `sandbox-sdk` skill
  - `wrangler` (954) -> `wrangler` skill
  - `turnstile` (1,038) -> `cloudflare:turnstile-spin`, a skill of Cloudflare's plugin (our copy was removed, T20261230-296451)
  - `email-routing` (904) and `email-workers` (730) -> `cloudflare-email-service` skill
- `sandbox-sdk` never says Cloudflare (`dev/quality/skill-review-2026-09-28/README.md:34-35`). The Turnstile trigger finding there is moot: that copy was removed (T20261230-296451).
- Impact: two copies drift, and the trigger competition mis-routes tasks.

## Context

- Source of this work: `dev/quality/skill-review-2026-09-28/batch5.md` items 1 and 3, `cloudflare` recommendation 1 (line 52): narrow the description to a router, then replace the duplicated dirs with pointers to the siblings.
- Inbound references to the 7 dirs (verified by grep): in `cloudflare/SKILL.md` only (frontmatter `references:` key line 8, decision trees lines 49, 69, 109 and the bare `<dir>/` forms, Product Index rows 156, 187, 210, 232, 239, 255, 256), plus historical review notes in `dev/quality/`.
- The Product Index and decision trees in `cloudflare/SKILL.md` stay; only rows for removed dirs change.

## Solution

- Router (`cloudflare/SKILL.md:3`): rewrite the description to "Use when a Cloudflare task is not covered by a more specific skill: ..." listing the siblings; keep the product names that still have `references/` dirs.
- "Not for" lines: add one line to each of the 10 siblings, as the last sentence of the description and a one-line body note, naming the sibling to use instead. `sandbox-sdk` gains the word Cloudflare. Turnstile is decided: no copy here, the dependency is `cloudflare:turnstile-spin` (T20261230-296451).
- Dedupe: `git rm -r` the 7 dirs; the decision-tree and Product Index entries for them point at the sibling skill (for example "use the `wrangler` skill").
- Alternatives rejected:
  - Keep both copies: drift, 6k lines of context cost.
  - Keep one-line stub dirs: dangling-link surface for no gain over a pointer in `SKILL.md`.
  - Delete the siblings instead: the siblings are the focused, separately triggerable skills.
- Vendored-skill policy (normalize vs `upstream:` + scorer exemption) is not decided in the task or the review ("Decide once", batch5.md:34). Per the autopilot rule it is not guessed: filed as T20261211-286460 (`needs: owner-decision`), and this task `depends_on` it, so the policy item stays open after the rest lands.

## Test plan

- [x] `python3 skill-conventions/scripts/skill_score.py --check dev/quality/skill-scores.json` passes (scores must not drop; `cloudflare` description is rewritten).
- [x] No dangling links: grep for `(agents-sdk|durable-objects|sandbox|wrangler|turnstile|email-routing|email-workers)/` in `cloudflare/SKILL.md` finds only sibling-skill pointers, and `references/<dir>/` paths appear nowhere outside `dev/quality/`.
- [ ] CI checks (markdown lint, identifier scan, skill quality, tests) are green on the PR.

## Done criteria

- [x] `cloudflare` is a fallback router: `cloudflare/SKILL.md:3` (test: reads "Use when ... not covered by"; scorer check above).
- [x] Each sibling has a "Not for X, use Y" line: `grep -l "Not for" <sibling>/SKILL.md` lists them all (10 then; 9 since T20261230-296451 removed one).
- [x] The 7 duplicate dirs are gone: `ls cloudflare/references` shows none of them; dangling-link grep above is empty.
- [ ] Vendored-skill policy recorded: tracked by T20261211-286460 (owner decision; this task stays open until it closes).

## Closed

- Not closed. Router, "not for" lines and dedupe landed in the implementation PR (see git log); the vendored-skill policy remains, tracked by T20261211-286460.
- Also repointed 23 cross-links in other `cloudflare/references/*` files from the removed dirs to the sibling skills, and trimmed five over-500-char descriptions so the scorer ratchet holds.
- Pre-existing, not fixed here: `cloudflare/references/tunnel/README.md` links to `../access/` and `../warp/`, which do not exist.

## Skills invoked

- Verification: pending at close.
