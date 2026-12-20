---
name: 1password-env-setup
description: "Use when the user types /1password-env-setup: deprecated alias for /env setup, use /env setup instead"
argument-hint: "[path]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/1password-env-setup` is a deprecated alias for `/env setup`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/env setup`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh 1password-env-setup env setup` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/env/verbs/setup.md` and follow it exactly, with the arguments unchanged.
