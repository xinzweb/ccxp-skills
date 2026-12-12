---
name: claim
description: "Use when the user types /claim: deprecated alias for /task claim and /task release, use /task claim or /task release instead"
argument-hint: "T<id> [--force] [--no-isolate] | release T<id> | status"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/claim` is a deprecated alias for `/task claim` and `/task release`.

## Argument

Same as `/task claim`; `/claim release T<id>` is `/task release T<id>`. Forward the arguments unchanged, except that the leading word `release` is dropped.

## Workflow

1. Take the first word of `$ARGUMENTS`: `release` means `<verb>` is `release` (drop that word from the arguments); anything else (a task id, `status`, empty) means `<verb>` is `claim`.
2. Run `bash <skills-root>/_task/deprecated.sh claim <verb>` and show its output to the user as the first line of the reply, even when running unattended.
3. Read `<skills-root>/task/verbs/<verb>.md` and follow it exactly.
