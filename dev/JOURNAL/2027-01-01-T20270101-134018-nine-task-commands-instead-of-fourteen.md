---
status: Done
estimation: 3
source: owner, 2027-01-01
description: The fourteen /task verbs become nine; every old name keeps working until the next major release
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20270101-134018: Nine /task commands instead of fourteen

## Problem

- **Type**: chore
- `/task` has fourteen verbs and several overlap: `stage`, `top` and `bottom` all place a task in the queue; `track` is `new` from a link; `release` undoes `claim`; `hub` is `list` over many repos.
- `/task migrate` (move a task to another repo) is read as `/migrate` (data steps after a plugin update).
- The owner's words: "let's review the features of all the /task commands, and see if anything overlapping, and what we can do simplify it."

## Solution

- Nine verbs: `new`, `queue`, `claim`, `send`, `list`, `next`, `one`, `hands`, `sweep`.
  - `stage`, `top`, `bottom` become `queue` with a place word (`top`, `bottom`, `before T<id>`); no place word makes sure the task is queued.
  - `track` goes into `new` (a link instead of a description), `release` into `claim` (`claim release`), `hub` into `list --hub`.
  - `migrate` is named `send`.
- The old names stay as aliases with the same arguments and effect until the next major release.
- The `/task` scripts keep their names, flags and behaviour.

## What went where

| Old verb file | Now | What it carried |
|---|---|---|
| `stage.md` | `queue.md`, no place word | self-isolation, moving untracked task files, `stage.sh` steps and exit codes, "never reorders", no `scheduled:` |
| `top.md` | `queue.md`, `top` and `before` | branch off `origin/main`, blocker expansion, exit codes, hub pin `--hub`, P0 note |
| `bottom.md` | `queue.md`, `bottom` | reverse order, exit codes, "does not park or close" |
| `track.md` | `new.md`, "From a link" | classify, dedup (also the legacy support issue), fetch, due date, file, queue and hand off; posts nothing |
| `release.md` | `claim.md`, argument and §3 | active repo and self-isolation (now one text with `claim`), release commit, final status |
| `hub.md` | `list.md`, "`list --hub`" | `todo-hub.sh` flags and output rules; `task/hub.md` stays the reference |
| `migrate.md` | `send.md` | renamed; `migrate.sh`, its branch names and the `migrate` work root keep the word |

Where behaviour differs from before:

- The active-repo and wrong-repo rules of `new` now also hold for filing from a link.
- Every place now commits the task files the script reports as untracked; `bottom` committed only `queue.md`.
- A dispatched `/task claim release` gets no worktree from the dispatcher: the verb isolates itself, as `claim` does.
- A model run of `/task new <link>` asks the owner first, as `track` did; `new` with a description does not.
- New usage errors: an old place word with another place, `queue` with no id, a second word after a claim id.

## Typed lines read by a fresh reader

A sub-agent that saw only the router and verb files said what each line does (2027-01-01).

| Typed | Led to |
|---|---|
| `new fix the login page timeout` | `new`, description |
| `new acme/widgets#45` | `new`, from a link |
| `track <url>` | notice, `new`, from a link |
| `queue T1` | `stage.sh` |
| `queue T1 top` | `top.sh` |
| `stage T1 T2` | notice, `stage.sh T1 T2` |
| `top T1 --before T2` | notice, `top.sh --before`; read two ways, wording mended |
| `bottom T1` | notice, `bottom.sh` |
| `queue T1 before T2` | `top.sh --before` |
| `claim release T1` | `claim` §3 |
| `release T1 Done` | notice, `claim` §3; where the status goes is now said |
| `claim status` | `claim` §2 |
| `list --hub` | `todo-hub.sh` |
| `hub --limit 5` | notice, `todo-hub.sh --limit 5` |
| `migrate T1 acme/other --dry-run` | notice, `send`, dry run |
| `qeue T1` | verbs table, nearest `queue`, stop |
| `sned T1 acme/other` | verbs table, nearest `send`, stop |
| `top T1 bottom` | notice, usage error |
| `queue top` | unclear at first; "no id is a usage error" added |
| `claim T1 release` | unclear at first; usage error added |

## Release notes

What changed for you: `/task` has nine commands instead of fourteen. Putting a task in the queue and moving it is now one command, `queue`, with the place as a word. A link can be given to `new`, `release` is part of `claim`, the hub view is `list --hub`, and `migrate` is now called `send`, so it no longer reads like `/migrate`. Your old commands still work with the same arguments and print one line with the new form; they are removed in the next major release. The `/task` scripts and their flags did not change. When Claude itself wants to file a task from a link, it asks you first.

| Old | New |
|---|---|
| `/task stage T<id>` | `/task queue T<id>` |
| `/task top T<id>` | `/task queue T<id> top` |
| `/task top T<id> --before T<other>` | `/task queue T<id> before T<other>` |
| `/task bottom T<id>` | `/task queue T<id> bottom` |
| `/task track <url>` | `/task new <url>` |
| `/task release T<id>` | `/task claim release T<id>` |
| `/task hub` | `/task list --hub` |
| `/task migrate T<id> <repo>` | `/task send T<id> <repo>` |

## Done criteria

- [x] The router shows nine verbs and one old-to-new table.
- [x] No rule of an old verb file is lost: this file says where each one went.
- [x] Every place in the plugin that names an old form names the new one, unless the old name is meant.
- [x] Release notes are written above; nothing is released or tagged.

## Test results

- `tests/task_router.bats` and `tests/skill_ask_hook.bats`: nine verbs, each old word to its verb, unknown verbs, the ask on `new <link>`.
- All bats files one at a time, then the files touched by the review mends again, and the Python lint tests; `tests/hud_issues.bats` needs `GH_CONFIG_DIR` unset in the shell that runs it.
- A second fresh sub-agent reviewed the diff; its findings were mended before the merge.

## Closed (2027-01-01)

Shipped: nine `/task` verbs with the seven old words as aliases until the next major release (removal task T20270101-158870). Nothing is released or tagged; the notes above are for 11.3.0.

## Skills invoked

- `/task new`, `/pr address`
