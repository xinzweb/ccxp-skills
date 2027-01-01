---
name: task
description: "Use when the user explicitly asks to file a new task (or track a URL as one), queue or reorder tasks, claim or release a task, send a task file to another repo's dev/TODO/ (not the data migrations after a plugin update: that is /migrate), list open tasks (also across a hub's repos), pick the next task, find the one thing that makes the rest easier or unnecessary, see what waits for them (raised hands), or clean up the backlog"
argument-hint: "new | queue | claim | send | list | next | one | hands | sweep [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the task family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `new [description\|link]` | file a task and queue it; a link is only tracked | `verbs/new.md` |
| `queue T<id>... [top\|bottom\|before T<id>]` | queue tasks, or move them | `verbs/queue.md` |
| `claim T<id>`, `claim release T<id>`, `claim status` | hold a task, drop it, show what is held | `verbs/claim.md` |
| `send T<id> <repo> [--dry-run]` | move a task file to another repo's `dev/TODO/` | `verbs/send.md` |
| `list [flags]`, `list --hub` | open tasks in queue order, here or across a hub | `verbs/list.md` |
| `next [flags]` | the top 3 tasks worth looking at | `verbs/next.md` |
| `one [goal]` | the ONE thing that makes everything else easier or unnecessary | `verbs/one.md` |
| `hands [--all]` | what waits for you, and which to answer first | `verbs/hands.md` |
| `sweep` | sync `queue.md` with `dev/TODO/`, fix blockers, prune | `verbs/sweep.md` |

## Old names

Aliases until the next major release. For one, first print `/task <old> is deprecated, use /task <new> instead; it will be removed in the next major release.`, then follow the new verb with the arguments unchanged, plus what its row adds.

| Old | New |
|---|---|
| `stage` | `queue` |
| `top` | `queue`, place `top` |
| `bottom` | `queue`, place `bottom` |
| `track` | `new` |
| `release` | `claim release` |
| `hub` | `list --hub` |
| `migrate` | `send` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the verbs table and stop. Never default to a verb.
3. An old name: as under "Old names".
4. Unknown verb: print the verbs table and the nearest verb, and stop. Never guess.
5. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
