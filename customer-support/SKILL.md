---
name: customer-support
description: "Use when the user types /customer-support: deprecated alias for /support <verb>, use /support <verb> instead"
argument-hint: "<run|triage|start|deliver|request-confirm|accept|reject|block|unblock|needs-upstream|audit|links|sweep|autoclose> <issue-ref>"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/customer-support` is a deprecated alias for `/support <verb>`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/support <verb>`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh customer-support support <verb>` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/support/verbs/<verb>.md`, where `<verb>` is the first word of the arguments, and follow it exactly, with the arguments unchanged. With no verb, read `<skills-root>/support/SKILL.md` instead (it prints the verb table).
