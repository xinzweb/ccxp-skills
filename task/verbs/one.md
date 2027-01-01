# `/task one` — the ONE thing

> `<skills-root>` = the `task` skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Answers one question for the repo this session acts on: "What's the ONE thing I can do, such that by doing it, everything else will be easier or unnecessary?" (Keller and Papasan, *The ONE Thing*). Queue format and metadata: [`../backlog.md`](../backlog.md).

## Argument

`[goal text]` — optional free text that narrows the question to a goal, e.g. `/task one cut the registry bill`. No flags.

- Read-only: no claim, no queue change, no write of any kind.
- Differs from `next`: `next` shows the first three of the queue; `one` judges leverage across the whole open backlog and what waits for the owner in the ledger (`hands`).
- "I" is the human: a task that waits on the owner is a candidate, never dropped.

## Active repo

- Same as `list` and `next`: the repo this session acts on (`/repo switch`), read as its `origin/<default>` snapshot; stderr names it.

## Workflow

1. Run `bash <skills-root>/task/scripts/todo-one.sh` and read its output: one row per open task, deadlines, waits, and a `Read first:` list. No model call is spent on collecting.
   - Also run `bash <skills-root>/task/scripts/todo-hands.sh --no-net`: the threads and Next items that wait for the owner are candidates too (one without a task is a plain action).
2. Read the files of the `Read first:` ids (at most five) from the `Task files:` directory the script printed (never the working tree of another clone), plus any task whose title plainly covers the goal text.
3. Choose exactly one thing:
   - The count in `deps` is evidence, not the answer: a task that makes others unnecessary may have no `depends_on` links, so judge from titles and files too.
   - With goal text, only things that serve that goal qualify.
   - It may be a task (id and title), or a plain action when no task covers it (say so).
   - Never answer with a list or a tie. If the backlog gives no clear answer, say that in one line and name what is missing; never invent leverage.
4. Print, on one short screen:
   - **The ONE thing**: id and title, or the plain action.
   - **Who acts**: say plainly when it is the owner's action (a decision, a reply, an approval) and when an agent can start it now (`/drive T<id>`).
   - **Why**: one or two bullets from the facts.
   - **Easier**: the tasks that get easier; **Unnecessary**: the tasks that would no longer be needed (ids).
   - **First step**: the one thing to do now.
   - A hard deadline that cannot wait gets one extra line (from `Deadlines`), even when it is not the ONE thing.
5. Stop. Do not claim, stage, reorder or start anything; that is the caller's next move.
