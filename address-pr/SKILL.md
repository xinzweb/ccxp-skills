---
name: address-pr
description: "Use when the user types /address-pr: deprecated alias for /pr address, use /pr address instead"
argument-hint: "[PR number or URL]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/address-pr` is a deprecated alias for `/pr address`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/pr address`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh address-pr pr address` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/pr/verbs/address.md` and follow it exactly, with the arguments unchanged.
