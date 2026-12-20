---
name: biz-review
description: "Use when the user types /biz-review: deprecated alias for /biz review, use /biz review instead"
argument-hint: "[--section <name>] [--config <file>] [--no-slack]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/biz-review` is a deprecated alias for `/biz review`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/biz review`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh biz-review biz review` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/biz/verbs/review.md` and follow it exactly, with the arguments unchanged.
