---
name: secrets-check
description: "Use when the user types /secrets-check: deprecated alias for /check secrets, use /check secrets instead"
argument-hint: "[base-ref]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/secrets-check` is a deprecated alias for `/check secrets`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/check secrets`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh secrets-check check secrets` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/check/verbs/secrets.md` and follow it exactly, with the arguments unchanged.
