---
name: email-triage
description: "Use when the user types /email-triage: deprecated alias for /mail triage, use /mail triage instead"
argument-hint: "[--window 7d] [--no-slack]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/email-triage` is a deprecated alias for `/mail triage`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/mail triage`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh email-triage mail triage` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/mail/verbs/triage.md` and follow it exactly, with the arguments unchanged.
