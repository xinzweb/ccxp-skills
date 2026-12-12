---
name: inbox-clean
description: Use when the user explicitly asks to clean the Gmail inbox — archive, label and draft replies for review, never send
argument-hint: "[--window all|7d|24h] [--dry-run] [--routine <name>] | rules add|list|remove|validate|export-gmail"
---

# /inbox-clean

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Cleans the inbox after `/email-triage` has read it: archives noise, labels what stays, drafts replies for the owner to review. It never sends.

- `IC=<skills-root>/inbox-clean/scripts/inbox-clean.sh`.
- The script never calls Gmail; it validates the plan, names the allowed calls, keeps the undo note and prints the next search window (`window`).
- Undo notes go to `<profile>/ccxp-inbox-clean/` (`$CLAUDE_CONFIG_DIR`, else the plugin's profile dir), created mode 700, notes mode 600; no env var is needed. Notes hold thread ids and labels only, never mail content. Older notes elsewhere (`ccxp-context/inbox-clean-undo/`) still work: `bash $IC undo <file>` takes any path.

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
| `create_label`, `label_thread` | `gmail.label` | tag a thread (`create_label` only for a label the plan prints; skip it when `list_labels` already shows it) |
| `unlabel_thread` (label `INBOX` only) | `gmail.archive` | archive = remove `INBOX` |
| `create_draft` | `gmail.draft` | a draft for the owner to review, never sent |

- Never called, never grantable: `send_message`, `reply`, `forward`, trash, spam, delete, `update_draft`, any `*_message_labels` call. `bash $IC check-tool <tool>` exits 4 for these.
- `gmail.*` capabilities come from the profile file's `allow:` only (`bash <skills-root>/routine/scripts/run-routine.sh allowed <routine> <cap>`). An interactive run has the owner present and checks none; an unattended run (the job prompt says unattended or `CCXP_CRON_MODE=1`, any routine step; the script can only see the env var) must pass `--routine` to `plan`.

## Workflow

1. **Read**: `search_threads` over the `bash $IC query --window <w>` string, covering the whole window (see "Whole-inbox runs"); classify as `/email-triage` does (notification vs actionable). Read bodies only for a thread that may need a draft; bodies never go to repo files, the journal, Slack or the plan.
1a. **Owner rules first**: with a rules file, pipe the thread headers (TSV `thread_id, from, to, subject, list_id`; `to` holds To, Cc and Delivered-To) to `bash $IC rules match`; it prints `thread_id<TAB>rule<TAB>name` hits. Keep those lines at the top of the plan TSV; classify only the threads without a hit (see "Owner rules").
2. **Decide**, one line per thread, TSV `thread_id<TAB>archive|label|draft[<TAB>label]` (or a rule line `thread_id<TAB>rule<TAB>name` from 1a):
   - `archive`: notifications and newsletters. The script adds the `ccxp/archived` label first so the mail stays findable.
   - `label`: actionable threads that stay in the inbox, with a label in the `ccxp/` namespace such as `ccxp/needs-reply` (the script refuses any other label).
   - `draft`: only a thread that is a plain human question you can answer from the thread itself. Anything involving money, commitments, legal or a customer is `label`, not `draft`.
   - When unsure, leave the thread alone.
3. **Plan**: pipe the TSV to `bash $IC plan [--dry-run] [--routine <name>]`. Exit 4 means a refused action, 5 a missing capability: fix the plan, never work around it. Without `--dry-run` it prints `undo=<file>`; no Gmail call before that line.
4. **Apply**: make the printed calls in order, exactly as printed. The draft gets the `ccxp/draft-for-review` label right after `create_draft`.
5. **Report** (Slack through `/slack` unless `--no-slack`): counts per action, the draft threads as Gmail links, the undo file path, and **whether coverage was complete** (`coverage=complete|incomplete reason=...` from `plan --windows`, or "paged to the end" when `nextPageToken` was used). Never report a partial read as the whole inbox. No subjects of sensitive mail, no body text.
6. **Undo**: `bash $IC undo <file>` prints the reverse calls; drafts are listed for removal by hand.

## Owner rules

Details: [`rules.md`](rules.md); example (example.com only): `rules.example.yml`.

- Private YAML list at `<profile>/ccxp-inbox-rules.yml` (mode 600; `--file` or `$CCXP_INBOX_RULES_FILE` override); never in a repo, test, journal or report. Reports name a rule, not an address.
- Run `bash $IC rules match` on the thread headers first and keep its `thread_id<TAB>rule<TAB>name` hits at the top of the plan TSV; classify only the rest. A rule never drafts, sends, trashes or deletes; system labels are refused.
- "Put mail to X under label Y": `rules add` (interactive only; exit 5 when unattended). After a run propose at most 3 rules in the report, saved only on the owner's yes.

## Whole-inbox runs

- Expected size: the default sweep can be thousands of threads (a long-lived inbox is 1,000-10,000+). Expect minutes of read time and, with an unattended run, a long one; use `--window 7d` for a quick pass.
- Coverage by date windows (the Gmail connector may return no `nextPageToken`, so one query returns only a page, about 100 threads, and the rest is silently missed):
  - The Gmail connector ignores epoch-second `after:`/`before:` values, so windows are calendar dates (`YYYY/MM/DD`, whole days); never hand-build an epoch query.
  - Ask for the first window: `bash $IC window` prints `window<TAB>A<TAB>B<TAB>in:inbox after:YYYY/MM/DD before:YYYY/MM/DD` (newest first, `before:` exclusive, so each window ends where the next one starts). Search that query.
  - Count the threads returned. Pass the window and its count back: `bash $IC window --last A B <count>` prints the next window. A count at the page cap (`--cap`, default 100; set it to the page size the connector really returns, a count below it is taken as complete) makes it retry the newest half of the same window; an accepted window moves to the older neighbour; an empty one doubles the span. Halving stops at 1 day.
  - `done` means the walk reached the oldest possible date (`--floor YYYY/MM/DD` when the oldest inbox thread is known; pass the same `--floor` to `plan`). `stuck` (exit 3) means one day still hits the cap: page that day with `nextPageToken` if it exists, else log the window as `capped`.
  - Log each accepted window as a line `A<TAB>B<TAB>count<TAB>ok` (dates as printed) (or `capped`) in a scratch file outside the repo, and pass it to the single `plan --windows <file>`: it keeps a copy next to the undo note and prints `coverage=complete|incomplete reason=...`.
  - If a search does return `nextPageToken`, use it inside a window (`pageToken` until none) and count all pages as that window's count; a window is then never halved for the cap.
  - A thread that falls in two windows is planned once; `plan` drops the repeat.
  - Count the threads seen and report the total with the coverage line.
- Classify page by page, keep one growing TSV, and do not call `plan` per page: pipe the whole TSV to a single `plan` so a run keeps exactly one undo note (`undo-<epoch>-<pid>.tsv`).
- No per-run cap exists in the script and none is added; the plan is validated line by line. Apply the printed calls in order; with thousands of calls, work in the printed order and report any call that failed rather than skipping it silently.
- Read bodies only for the few threads that may need a draft; a notification is classified from sender, subject and snippet.

## Notes

- Archive is the `INBOX` label removal; verified on a throwaway thread by T20261116-211561, until then the first live run starts with a single archived thread.
- Under a routine, a step that needs a capability it lacks is `needs-human`.
- Do not embed user-specific data here (names, senders, subjects); rules for senders live in the owner's profile, not in the shared skill.
