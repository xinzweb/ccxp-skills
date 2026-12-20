---
name: quality-probe
description: "Use when the user types /quality-probe: deprecated alias for /check probe, use /check probe instead"
argument-hint: "--task <T-id> (--range <git-range> | --files <csv>) [--repo-root <path>] [--date YYYY-MM-DD] [--design-score N] [--json]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/quality-probe` is a deprecated alias for `/check probe`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/check probe`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh quality-probe check probe` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/check/verbs/probe.md` and follow it exactly, with the arguments unchanged.
