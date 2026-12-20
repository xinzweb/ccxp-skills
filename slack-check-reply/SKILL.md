---
name: slack-check-reply
description: "Use when the user types /slack-check-reply: deprecated alias for /slack replies, use /slack replies instead"
argument-hint: "<task-id> | all | standup"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

`/slack-check-reply` is a deprecated alias for `/slack replies`. Any scripts it runs stay in their existing directories, so every path to them keeps working.

## Argument

Same as `/slack replies`. Forward the arguments unchanged.

## Workflow

1. Run `bash <skills-root>/_alias/notice.sh slack-check-reply slack replies` and show its output to the user as the first line of the reply, even when running unattended.
2. Read `<skills-root>/slack/verbs/replies.md` and follow it exactly, with the arguments unchanged.
