---
name: top
description: "Use when the user types /top: deprecated alias for /task top, use /task top instead"
argument-hint: "T<id> [T<id> ...] | T<id> [T<id> ...] --before T<id>"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/top` is a deprecated alias for `/task top`.

## Argument

Same as `/task top`; forward `$ARGUMENTS` unchanged.

## Workflow

1. Run `bash <skills-root>/_task/deprecated.sh top top` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/task/verbs/top.md` and follow it exactly.

The script `scripts/top.sh` stays in this directory; `task/verbs/top.md` runs it.
