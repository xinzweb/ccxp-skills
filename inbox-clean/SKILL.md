---
name: inbox-clean
description: "Use when the user types /inbox-clean: deprecated alias for /mail clean, use /mail clean instead"
argument-hint: "[--window all|7d|24h] [--dry-run] [--routine <name>] | rules add|list|remove|validate|export-gmail"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/inbox-clean` is a deprecated alias for `/mail clean`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/mail clean`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh inbox-clean mail clean` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/mail/verbs/clean.md` and follow it exactly, with the arguments unchanged.
