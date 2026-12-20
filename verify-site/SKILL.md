---
name: verify-site
description: "Use when the user types /verify-site: deprecated alias for /site verify, use /site verify instead"
argument-hint: "[PR number]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/verify-site` is a deprecated alias for `/site verify`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/site verify`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh verify-site site verify` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/site/verbs/verify.md` and follow it exactly, with the arguments unchanged.
