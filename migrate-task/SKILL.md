---
name: migrate-task
description: "Use when the user types /migrate-task: deprecated alias for /task migrate, use /task migrate instead"
argument-hint: "T<id> <target-repo> [--dry-run]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/migrate-task` is a deprecated alias for `/task migrate`.

## Argument

Same as `/task migrate`; forward `$ARGUMENTS` unchanged.

## Workflow

1. Run `bash <skills-root>/_task/deprecated.sh migrate-task migrate` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/task/verbs/migrate.md` and follow it exactly.
