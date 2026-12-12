---
name: task
description: "Use when the user explicitly asks to file a new task, move a task file to another repo's dev/TODO/ (not the data migrations after a plugin update: that is /migrate), or track a URL as a task"
argument-hint: "new | migrate | track [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the task family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `new [description]` | file a task and stage it | `verbs/new.md` |
| `migrate T<id> <repo> [--dry-run]` | move a task file to another repo's `dev/TODO/` | `verbs/migrate.md` |
| `track <url\|owner/repo#N>` | turn a URL into a staged task; posts nothing | `verbs/track.md` |

- The other family verbs (`list`, `next`, `sweep`, `hub`, `top`, `bottom`, `stage`, `claim`, `release`) are still the old skills `/todo`, `/top`, `/bottom`, `/stage`, `/claim` until they move here.

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
