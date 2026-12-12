---
name: stage
description: "Use when the user types /stage: deprecated alias for /task stage, use /task stage instead"
argument-hint: "T<id> [T<id> ...] [--no-isolate]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/stage` is a deprecated alias for `/task stage`.

## Argument

Same as `/task stage`; forward `$ARGUMENTS` unchanged.

## Workflow

1. Run `bash <skills-root>/_task/deprecated.sh stage stage` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/task/verbs/stage.md` and follow it exactly.

The script `scripts/stage.sh` stays in this directory; `task/verbs/stage.md` runs it.
