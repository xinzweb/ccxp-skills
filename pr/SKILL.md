---
name: pr
description: "Use when the user explicitly asks to address, verify or merge a specific open PR, to land (commit, push and open a PR for) the current uncommitted changes, or to clean up local branches after merged PRs"
argument-hint: "address | land | cleanup [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the pr family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `address [PR number or URL]` | CI, Claude Code review, test plan, tiered merge of a PR | `verbs/address.md` |
| `land [commit-message-or-description] [--no-isolate]` | commit and push the changes, open a PR, hand off to `address` | `verbs/land.md` |
| `cleanup [branch-name \| prune [--dry-run] \| worktrees [--apply]]` | delete local branches after merged PRs | `verbs/cleanup.md` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
5. In a verb file, `$ARGUMENTS` and "the arguments" mean the arguments after the verb word.
