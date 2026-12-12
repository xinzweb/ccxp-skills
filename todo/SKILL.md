---
name: todo
description: "Use when the user types /todo: deprecated alias for /task list, /task next, /task sweep and /task hub, use /task <verb> instead"
argument-hint: list | next | sweep | hub
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/todo` is a deprecated alias for `/task list`, `/task next`, `/task sweep` and `/task hub`.

## Argument

Same as the `/task` verb of the same name; the first word is the verb, the rest are its arguments, forwarded unchanged. No arguments means `list`.

## Workflow

1. Take the first word of `$ARGUMENTS` as `<verb>`: one of `list`, `next`, `sweep`, `hub`; empty means `list`. Anything else: print those four verbs and stop; never guess.
2. Run `bash <skills-root>/_task/deprecated.sh todo <verb>` and show its output to the user as the first line of the reply, even when running unattended.
3. Read `<skills-root>/task/verbs/<verb>.md` and follow it exactly.
