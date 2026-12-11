---
name: inbox-clean
description: Use when the user explicitly asks to clean the Gmail inbox — archive, label and draft replies for review, never send
argument-hint: "[--window all|7d|24h] [--dry-run] [--routine <name>]"
---

# /inbox-clean

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Cleans the inbox after `/email-triage` has read it: archives noise, labels what stays, drafts replies for the owner to review. It never sends.

- `IC=<skills-root>/inbox-clean/scripts/inbox-clean.sh`.
- The script never calls Gmail; it validates the plan, names the allowed calls and keeps the undo note.

## Argument

- `/inbox-clean`: default `--window all`, the whole inbox (no date filter).
- `--window all`: same as the default; searches `in:inbox` only.
- `--window 24h`, `--window 7d`: narrower sweep, `<N>h|d|m|y`; searches `in:inbox newer_than:<window>`.
- `--dry-run`: print the planned calls (`bash $IC plan --dry-run`); no mutating call, no undo note.
- `--routine <name>`: unattended run for that routine; capabilities are checked (below).
- Every caller, unattended routines included, uses the default (`all`); no routine or profile pins a narrower window (owner decision 2026-12-10).
- `bash $IC query [--window <w>]` prints the exact search string for a window; use it, never hand-build the query.

## Allowed calls

`bash $IC tools` is the whole list. Anything else is refused.

| Tool | Capability | Use |
|------|-----------|-----|
| `search_threads`, `get_thread`, `get_message`, `list_labels` | none | read |
| `create_label`, `label_thread` | `gmail.label` | tag a thread |
| `unlabel_thread` (label `INBOX` only) | `gmail.archive` | archive = remove `INBOX` |
| `create_draft` | `gmail.draft` | a draft for the owner to review, never sent |

- Never called, never grantable: `send_message`, `reply`, `forward`, trash, spam, delete, `update_draft`, any `*_message_labels` call. `bash $IC check-tool <tool>` exits 4 for these.
- `gmail.*` capabilities come from the profile file's `allow:` only (`bash <skills-root>/routine/scripts/run-routine.sh allowed <routine> <cap>`). An interactive run has the owner present and checks none; an unattended run (the job prompt says unattended or `CCXP_CRON_MODE=1`, any routine step; the script can only see the env var) must pass `--routine` to `plan`.

## Workflow

1. **Read**: `search_threads` for the `bash $IC query --window <w>` string, paging until done (see "Whole-inbox runs"); classify as `/email-triage` does (notification vs actionable). Read bodies only for a thread that may need a draft; bodies never go to repo files, the journal, Slack or the plan.
2. **Decide**, one line per thread, TSV `thread_id<TAB>archive|label|draft[<TAB>label]`:
   - `archive`: notifications and newsletters. The script adds the `ccxp/archived` label first so the mail stays findable.
   - `label`: actionable threads that stay in the inbox, with a label in the `ccxp/` namespace such as `ccxp/needs-reply` (the script refuses any other label).
   - `draft`: only a thread that is a plain human question you can answer from the thread itself. Anything involving money, commitments, legal or a customer is `label`, not `draft`.
   - When unsure, leave the thread alone.
3. **Plan**: pipe the TSV to `bash $IC plan [--dry-run] [--routine <name>]`. Exit 4 means a refused action, 5 a missing capability: fix the plan, never work around it. Without `--dry-run` it prints `undo=<file>`; no Gmail call before that line.
4. **Apply**: make the printed calls in order, exactly as printed. The draft gets the `ccxp/draft-for-review` label right after `create_draft`.
5. **Report** (Slack through `/slack` unless `--no-slack`): counts per action, the draft threads as Gmail links, and the undo file path. No subjects of sensitive mail, no body text.
6. **Undo**: `bash $IC undo <file>` prints the reverse calls; drafts are listed for removal by hand.

## Whole-inbox runs

- Expected size: the default sweep can be thousands of threads (a long-lived inbox is 1,000-10,000+). Expect minutes of read time and, with an unattended run, a long one; use `--window 7d` for a quick pass.
- Paging: call `search_threads` with the query, then repeat with the returned `nextPageToken` as `pageToken` until none comes back. Never stop at the first page; count the threads seen and report the total.
- Classify page by page, keep one growing TSV, and do not call `plan` per page: pipe the whole TSV to a single `plan` so a run keeps exactly one undo note (`undo-<epoch>-<pid>.tsv`).
- No per-run cap exists in the script and none is added; the plan is validated line by line. Apply the printed calls in order; with thousands of calls, work in the printed order and report any call that failed rather than skipping it silently.
- Read bodies only for the few threads that may need a draft; a notification is classified from sender, subject and snippet.

## Notes

- Archive is the `INBOX` label removal; verified on a throwaway thread by T20261116-211561, until then the first live run starts with a single archived thread.
- Under a routine, a step that needs a capability it lacks is `needs-human`.
- Do not embed user-specific data here (names, senders, subjects); rules for senders live in the owner's profile, not in the shared skill.
