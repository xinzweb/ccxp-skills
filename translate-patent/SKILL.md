---
name: translate-patent
description: "Use when the user types /translate-patent: deprecated alias for /translate patent, use /translate patent instead"
argument-hint: <path-to-docx> [--target-lang en] [--cn-only|--en-only] [--no-proofread] [--no-pdf]
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/translate-patent` is a deprecated alias for `/translate patent`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/translate patent`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh translate-patent translate patent` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/translate/verbs/patent.md` and follow it exactly, with the arguments unchanged.
