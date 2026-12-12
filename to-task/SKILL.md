---
name: to-task
description: "Use when the user types /to-task: deprecated alias for /task track, use /task track instead"
argument-hint: "<url | owner/repo#N>"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/to-task` is a deprecated alias for `/task track`.

## Argument

Same as `/task track`; forward `$ARGUMENTS` unchanged.

## Workflow

1. Run `bash <skills-root>/_task/deprecated.sh to-task track` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/task/verbs/track.md` and follow it exactly.
