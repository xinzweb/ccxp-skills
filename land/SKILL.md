---
name: land
description: "Use when the user types /land: deprecated alias for /pr land, use /pr land instead"
argument-hint: "[commit-message-or-description] [--no-isolate]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/land` is a deprecated alias for `/pr land`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/pr land`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh land pr land` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/pr/verbs/land.md` and follow it exactly, with the arguments unchanged.
