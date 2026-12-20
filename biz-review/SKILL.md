---
name: biz-review
description: Use when the user explicitly asks for the business review, or a routine step calls it — one read-only report from the sections named in the profile config
argument-hint: "[--section <name>] [--config <file>] [--no-slack]"
---

# /biz-review

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Runs each section named in a profile config and assembles one report: a headline, a status per section (green, amber, red) with one line of evidence, and the top 3 actions. **Read-only**: writes nothing to repos, Gmail or any vendor. The only output besides the terminal is one Slack message through `/slack send` (skipped with `--no-slack`).

- `BR=<skills-root>/biz-review/scripts/biz-review.sh` (keep cwd on the working repo).
- A section is a skill to invoke. The sections themselves live in whatever plugin owns them (`<plugin>:<skill>`); this skill has no company knowledge.

## Argument

- `/biz-review`: every section in the config, in order.
- `/biz-review --section <name> [section args]`: only that section (its `name:`, default the skill name without the plugin). Used by routines, for example `--section email-digest`. A built-in (`queue-health`, `email-digest`) that the config does not list still runs, with the remaining arguments (`--label`, `--days`, `--stale-days`, `--old-days`, `--hub`) as its args, so a routine can carry them itself; a name that is neither listed nor built in is an error.
- `--config <file>`: default `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-biz-review.yml` (mode 600; a looser mode only warns). Example: `biz-review/biz-review.example.yml`.
- `--no-slack`: print only.

## Workflow

1. **Sections**: with `--section` naming an unlisted built-in, skip the config and use that built-in with the given args. Otherwise `bash $BR config [--config F]` prints `idx<TAB>name<TAB>kind<TAB>skill<TAB>args<TAB>note` per section. Exit 1 prints every config problem: stop and show them. Exit 2 means no config: stop and say where it goes.
2. **Run each section** in order (a fresh sub-agent per section where available; the sections are independent). Make a scratch dir `D=$(mktemp -d)` and write each section's result to `$D/<idx 2-digit>-<name>.txt` in the **section format** below:
   - `kind=skill`: call the skill through the Skill tool with its `args` plus `--no-slack`, adding "Threshold note: <note>" and "Print only the section format" when a note exists. Take its section block as the result.
   - `queue-health` (built-in): `bash $BR queue-health <args>` prints the block (wraps `/task hub`'s `todo-hub.sh --json`; counts claimed and unclaimed open tasks older than `--stale-days`/`--old-days`, by task-id date).
   - `email-digest` (built-in): see "email-digest" below.
   - A skill that is missing, errors or prints no block gets `STATUS: unknown` and `EVIDENCE: <why, one line>`; never stop the review for one section.
3. **Assemble**: `bash $BR assemble --dir "$D"` prints the report. Show it verbatim.
4. **Slack**: unless `--no-slack`, send the report through `/slack send` (the notification channel, never a section's raw output). The record of a routine run is the routine's own.

## Section format

Every section prints exactly:

```text
STATUS: green|amber|red|unknown
EVIDENCE: one line, at most 200 characters, numbers not adjectives
ACTION: one line, what to do (zero to three of these)
```

`assemble` ranks actions red first, then amber, then unknown, then green, and drops repeats. No secrets and no mail body text in a block; a sender and subject line is fine (the report goes to the owner's own Slack).

## email-digest (built-in, Gmail read-only)

A needs-reply digest. Args: `--label <gmail label>` (required) and `--days N` (default 3).

1. Query: `Q=$(bash $BR email-query --label <label>)`, then Gmail `search_threads` with `$Q`.
2. Per thread read `get_thread` (cap 15): sender, subject, date of the last message, whether it is from the owner (`last_from_me`), and any deadline or amount the text states (`deadline` as YYYY-MM-DD, `amount` as written).
3. Write the threads as a JSON array of `{subject, from, last_date, last_from_me, deadline, amount}` to `$D/threads.json`, then `bash $BR email-flag --days N --input $D/threads.json` prints the block (threads waiting more than N days for a reply flag amber; three or more, or one waiting over 2N days, red).
4. **Never write to Gmail**: only `search_threads`, `get_thread`, `list_labels`, `get_message`. No send, reply, forward, draft, label, archive, trash or spam, and no `allow:` capability beyond the Slack post.
5. If Gmail is not connected, the block is `STATUS: unknown`.

## Important Notes

- Routine step: `{skill: "/biz-review", args: "--no-slack"}` with `report: slack` gives one message. Capabilities and `allow:` apply to this skill as to any other; it needs none.
- Thresholds belong in the config (`note`, `args`), never in a plugin or this file. Do not put company names, orgs or amounts here.
- Ages come from the task id date (claim time and last touch are not in the hub's origin data), so they are a lower bound.
