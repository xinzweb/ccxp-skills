---
name: task
description: "Use when the user explicitly asks to file a new task, move a task file to another repo's dev/TODO/ (not the data migrations after a plugin update: that is /migrate), track a URL as a task, list open tasks, pick the next task, find the one thing that makes the rest easier or unnecessary, see what waits for them (raised hands), clean up the backlog, see a hub's cross-repo view, reorder or queue a task, or claim or release a task"
argument-hint: "new | migrate | track | list | next | one | hands | sweep | hub | top | bottom | stage | claim | release [args]"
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
| `list [flags]` | open tasks in queue order, with drift and stale-blocker report | `verbs/list.md` |
| `next [flags]` | the top 3 tasks worth looking at | `verbs/next.md` |
| `one [goal]` | the ONE thing that makes everything else easier or unnecessary | `verbs/one.md` |
| `hands [--all]` | what waits for you, and which to answer first | `verbs/hands.md` |
| `sweep` | sync `queue.md` with `dev/TODO/`, fix blockers, prune | `verbs/sweep.md` |
| `hub [flags]` | read-only cross-repo view of a hub's member repos | `verbs/hub.md` |
| `top T<id>... [--before T<id>]` | move tasks to the front of the queue | `verbs/top.md` |
| `bottom T<id>...` | move tasks to the back of the queue | `verbs/bottom.md` |
| `stage T<id>... [--no-isolate]` | make sure tasks are in `queue.md` | `verbs/stage.md` |
| `claim T<id> [--no-isolate]`, `claim status` | hold a task for this clone, or show what it holds | `verbs/claim.md` |
| `release T<id> [<final-status>] [--no-isolate]` | drop one claim without acquiring another | `verbs/release.md` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
