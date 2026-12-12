---
name: bottom
description: "Use when the user types /bottom: deprecated alias for /task bottom, use /task bottom instead"
argument-hint: "T<id> [T<id> ...]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/bottom` is a deprecated alias for `/task bottom`.

## Argument

Same as `/task bottom`; forward `$ARGUMENTS` unchanged.

## Workflow

1. Run `bash <skills-root>/_task/deprecated.sh bottom bottom` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/task/verbs/bottom.md` and follow it exactly.

The script `scripts/bottom.sh` stays in this directory; `task/verbs/bottom.md` runs it.
