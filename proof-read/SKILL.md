---
name: proof-read
description: "Use when the user types /proof-read: deprecated alias for /check docs, use /check docs instead"
argument-hint: <md-file> [<parallel-md-file>] [--glossary <tsv>] [--glossary-md <glossary.md>] [--report <path>]
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/proof-read` is a deprecated alias for `/check docs`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/check docs`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh proof-read check docs` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/check/verbs/docs.md` and follow it exactly, with the arguments unchanged.
