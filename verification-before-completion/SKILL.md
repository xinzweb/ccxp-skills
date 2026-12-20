---
name: verification-before-completion
description: "Use when the user types /verification-before-completion: deprecated alias for /check done, use /check done instead"
argument-hint: pre-pr | pr-loop | post-merge
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/verification-before-completion` is a deprecated alias for `/check done`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/check done`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh verification-before-completion check done` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/check/verbs/done.md` and follow it exactly, with the arguments unchanged.
