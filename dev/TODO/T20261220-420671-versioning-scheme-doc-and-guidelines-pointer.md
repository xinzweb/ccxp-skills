---
status: In Progress
estimation: 1
type: chore
source: owner request via the ccxp-agent, 2026-12-20
related: T20261008-636871
description: write the ccxp-skills versioning scheme as its own doc; guidelines.md points to it; later both point to the published bacver page
claimed_by: cc1-50ac6891:b047e340e95b6733
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-14
---

# T20261220-420671: Versioning scheme as its own doc, guidelines.md refers to it

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Problem

- **Type**: chore
- **Owner ask (2026-12-20)**: "file it, or can we have the guidelines.md refer the ccxp-skills versioning scheme? once we have a published bacver.org, then we can refer to that page."
- **Today**: the rubric lives only inside `dev/guidelines.md` ("Release & Versioning", "SemVer Classification Rubric"); there is no standalone doc a reader or another repo can cite.
- **Gap**: the rubric lacks the rule "taking away a feature is MAJOR".
  - The 9.6.0 removal of solo-repo mode shipped as a MINOR; the owner calls it "a minor oversight".
- **Scheme name**: "bacver"; the domain `bacver.org` is not registered or published yet.

## Scope

- **1. Doc**: write the scheme as a short standalone doc, for example `dev/docs/versioning.md`, with the owner's rules:
  - MAJOR means breaking changes only.
  - Adding a command, or changing the behaviour of an existing skill, is not breaking.
  - Removing information from the UI (HUD, reports) is breaking; adding or changing it is not.
  - Taking away a feature is breaking, so MAJOR (the missing rule).
  - One version per repo, not per skill; the whole plugin takes the most severe level in a batch.
  - Every call is judged from the caller's view: the test is "does something a caller already relies on stop working or disappear".
- **2. Guidelines**: the "Release & Versioning" section of `dev/guidelines.md` refers to that doc instead of duplicating the rubric.
  - Design decides: keep a short table consistent with the doc, or point only.
  - Stay inside the `dev/guidelines.md` caps (200 lines, 8 KB); it is at 112 lines and 8147 bytes, so the move must shrink it or hold it level.
- **3. bacver.org**: record in the doc that once the bacver page is published, the doc and `guidelines.md` refer to that page instead.
  - Do NOT link `bacver.org` now: it is not registered or published.
  - The follow-up is a one-line pointer swap; file it when the page is live.
- **4. Checks**: run the repo's doc lints (`lint-docs.sh`, `lint_links.py`, `lint_paragraphs.py`) on the new and edited files; add a test only if a doc-link check already covers `dev/docs/`.

## Context

- **Duplicate check**: no open or closed task on this (grep of `dev/TODO`, `dev/PARKING`, `dev/JOURNAL` for bacver, versioning scheme, taking away).
- **Related**: T20261008-636871 (auto-bump `plugin.json` version) reads the rubric; keep its classification wording stable.
- **Sequencing**: job 176 is releasing 10.0.0 and may touch release notes and `dev/guidelines.md`.
  - Start this task after the 10.0.0 tag is cut, to avoid conflicting edits.
- **Release**: no version bump or tag in this task; the doc and pointer ship with the next release.
- **Privacy**: the owner's private blog draft stays out of this repo; write the rules from the list above.
