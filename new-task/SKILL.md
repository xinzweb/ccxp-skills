---
name: new-task
description: "Use when the user types /new-task: deprecated alias for /task new, use /task new instead"
argument-hint: "[one-line description]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/new-task` is a deprecated alias for `/task new`.

## Argument

Same as `/task new`; forward `$ARGUMENTS` unchanged.

## Workflow

1. Run `bash <skills-root>/_task/deprecated.sh new-task new` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/task/verbs/new.md` and follow it exactly.
