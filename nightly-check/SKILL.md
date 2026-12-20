---
name: nightly-check
description: "Use when the user types /nightly-check: deprecated alias for /ci check, use /ci check instead"
argument-hint: "[--repo owner/repo] [--window-hours 26] [--max 3]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/nightly-check` is a deprecated alias for `/ci check`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/ci check`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh nightly-check ci check` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/ci/verbs/check.md` and follow it exactly, with the arguments unchanged.
