---
name: memory-to-skill
description: "Use when the user types /memory-to-skill: deprecated alias for /memory distill, use /memory distill instead"
argument-hint: "[dry-run]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/memory-to-skill` is a deprecated alias for `/memory distill`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/memory distill`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh memory-to-skill memory distill` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/memory/verbs/distill.md` and follow it exactly, with the arguments unchanged.
