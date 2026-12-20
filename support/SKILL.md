---
name: support
description: "Use when the user explicitly asks to move a synxdb-support GitHub issue through its lifecycle: triage, start work, mark delivered with evidence, request confirmation, accept, reject or close, auto-close timed-out deliveries, block or unblock, flag needs-upstream, or audit the label invariant"
argument-hint: "run | triage | start | deliver | links | request-confirm | accept | sweep | autoclose | reject | block | unblock | needs-upstream | audit [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the support family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `run <issue-ref> [--plan] [--until <step>]` | plan-execute loop over the verbs, stops at delivered | `verbs/run.md` |
| `triage <issue-ref> [--task <repo>#T<id>]` | status:new to triaged | `verbs/triage.md` |
| `start <issue-ref>` | triaged or delivered to in-progress | `verbs/start.md` |
| `deliver <issue-ref> --urls <url>...` | in-progress to delivered, evidence-gated | `verbs/deliver.md` |
| `links <issue-ref>` | resolve and HTTP-verify partner download links | `verbs/links.md` |
| `request-confirm <issue-ref>` | nudge comment on a delivered issue | `verbs/request-confirm.md` |
| `accept <issue-ref>` | close a delivery, support team only | `verbs/accept.md` |
| `sweep <repo> [--days 14] [--apply]` | auto-close timed-out deliveries | `verbs/sweep.md` |
| `autoclose <issue-ref> [--days N]` | per-issue timeout close | `verbs/autoclose.md` |
| `reject <issue-ref> --reason wontfix\|duplicate` | close as wontfix or duplicate | `verbs/reject.md` |
| `block <issue-ref>` | mark an issue blocked | `verbs/block.md` |
| `unblock <issue-ref>` | restore the previous status | `verbs/unblock.md` |
| `needs-upstream <issue-ref> on\|off` | flag or clear needs-upstream | `verbs/needs-upstream.md` |
| `audit <repo>` | read-only label invariant check | `verbs/audit.md` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
5. In a verb file, `$ARGUMENTS` and "the arguments" mean the arguments after the verb word.
