---
name: cleanup-branch
description: "Use when the user types /cleanup-branch: deprecated alias for /pr cleanup, use /pr cleanup instead"
argument-hint: "[branch-name | prune [--dry-run]]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/cleanup-branch` is a deprecated alias for `/pr cleanup`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/pr cleanup`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh cleanup-branch pr cleanup` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/pr/verbs/cleanup.md` and follow it exactly, with the arguments unchanged.
