---
name: labrun-rca
description: "Use when the user types /labrun-rca: deprecated alias for /ci alert, use /ci alert instead"
argument-hint: "<slack-message-url> | <channel_id> <message_ts> | <run_id>"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/labrun-rca` is a deprecated alias for `/ci alert`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/ci alert`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh labrun-rca ci alert` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/ci/verbs/alert.md` and follow it exactly, with the arguments unchanged.
