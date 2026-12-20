---
name: help-net
description: "Use when the user types /help-net: deprecated alias for /net help, use /net help instead"
argument-hint: "[pre-trip | post-trip]  (no args = live diagnostic)"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/help-net` is a deprecated alias for `/net help`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/net help`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh help-net net help` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/net/verbs/help.md` and follow it exactly, with the arguments unchanged.
