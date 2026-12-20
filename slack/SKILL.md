---
name: slack
description: "Use when the user explicitly asks to send a Slack notification to the configured channel, or to check for replies on the Slack escalation threads /drive opened or the daily standup thread"
argument-hint: "[send] [--channel <name>] <message> | replies [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the slack family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`, or `[--channel <name>] <message>` (the 10.0.0 form, same as `send`); no arguments print the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `send [--channel <name>] <message>` | post a message to a configured channel | `verbs/send.md` |
| `replies <task-id> \| all \| standup` | check for replies on escalation or standup threads | `verbs/replies.md` |

## Workflow

1. No arguments: print the table above and stop.
2. First word is `send` or `replies`: it is the verb; the rest are its arguments.
3. Any other first word (a message, or `--channel`): the verb is `send` and the whole argument is its argument (the 10.0.0 form, kept). Never print the table for it.
4. Read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the arguments unchanged.
5. In a verb file, `$ARGUMENTS` and "the arguments" mean the arguments after the verb word (the whole argument for the bare form).
