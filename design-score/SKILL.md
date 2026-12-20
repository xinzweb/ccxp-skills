---
name: design-score
description: "Use when the user types /design-score: deprecated alias for /check design, use /check design instead"
argument-hint: "<task-file> [--kind code|docs] [--threshold N] [--json]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/design-score` is a deprecated alias for `/check design`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/check design`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh design-score check design` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/check/verbs/design.md` and follow it exactly, with the arguments unchanged.
