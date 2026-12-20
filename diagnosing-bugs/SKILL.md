---
name: diagnosing-bugs
description: "Use when the user types /diagnosing-bugs: deprecated alias for /diagnose, use /diagnose instead"
argument-hint: show
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/diagnosing-bugs` is a deprecated alias for `/diagnose`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/diagnose`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh diagnosing-bugs diagnose` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/diagnose/SKILL.md` and follow it exactly, with the arguments unchanged.
