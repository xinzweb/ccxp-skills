---
name: slack
description: "Use when the user explicitly asks to send a Slack notification to the configured channel, or to check for replies on the Slack escalation threads /drive opened or the daily standup thread"
argument-hint: "send | replies [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the slack family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `send --channel <name> <message>` | post a message to a configured channel | `verbs/send.md` |
| `replies <task-id> \| all \| standup` | check for replies on escalation or standup threads | `verbs/replies.md` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
5. In a verb file, `$ARGUMENTS` and "the arguments" mean the arguments after the verb word.
