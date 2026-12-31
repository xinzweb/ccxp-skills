---
status: Open
estimation: 1
source: split from T20261010-762961 (owner decision left open by the task)
related: [T20261010-762961, T20260928-101526]
description: Decide the vendored-skill policy for the Cloudflare family - normalize to the Use-when convention, or mark upstream with a scorer exemption
depends_on: [owner-decision]
---

# T20261211-286460: Cloudflare vendored-skill policy: normalize or mark `upstream:`

## Problem

- **Type**: chore
- The 9 Cloudflare-family skills still here (a tenth, `turnstile-spin`, is decided: removed for `cloudflare:turnstile-spin`, T20261230-296451) are vendored from `cloudflare/skills` and do not follow `skill-conventions` sections 1 and 2 (`dev/quality/skill-review-2026-09-28/batch5.md:29-34`).
- The review says "Decide once": either exempt vendored skills in skill-conventions, or normalize them.
- The parent task T20261010-762961 lists both options without choosing, so it is an open owner decision.

## Options

- Normalize: rewrite each description to the `Use when ...` form, drop the non-standard `references:` key, accept drift from upstream on re-sync.
- Mark `upstream:` in frontmatter plus a scorer exemption: keeps re-syncs diffable; record the upstream commit SHA for provenance.

## Done criteria

- [ ] Owner picks an option; the policy is recorded in `skill-conventions/SKILL.md` and applied (scorer exemption or normalized descriptions).
- [ ] Parent T20261010-762961 can then close.
