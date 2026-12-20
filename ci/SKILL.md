---
name: ci
description: "Use when the user explicitly asks to RCA a failure notification from Slack (alert), to investigate a red nightly whose cause may be an upstream input (nightly), or to check the last day of nightly runs (check)"
argument-hint: "alert | nightly | check [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the ci family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `alert <slack-message-url> \| <channel_id> <message_ts> \| <run_id>` | RCA the run a Slack failure notification announced, reply in the thread | `verbs/alert.md` |
| `nightly <run-id\|run-url> [--repo owner/repo]` | read-only investigation of a red nightly, fixed-structure briefing | `verbs/nightly.md` |
| `check [--repo owner/repo] [--window-hours 26] [--max 3]` | list failed nightly runs of the last day and RCA each | `verbs/check.md` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
5. In a verb file, `$ARGUMENTS` and "the arguments" mean the arguments after the verb word.
