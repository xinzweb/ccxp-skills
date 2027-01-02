# /ci check

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One step of the `nightly-check` routine (`agent-pairing/routines.examples.yml`) and the single path for failed nightly runs (the persona's inline "CI failure response" keeps every other failed run). The detection is a script; the investigation is `/rca` or `/ci alert`.

## Argument

- `--repo owner/repo`: default the working repo (`gh repo view --json nameWithOwner`).
- `--window-hours N`: default 26 (a daily routine with slack; the handled set in step 3 keeps a run from being investigated twice). `--max N`: default 3 investigations per call; the rest (the newest failures, since the plan is oldest first) are reported as `next`.

## Workflow

1. **List failed runs** (read-only; `RUNS`, `ALERTS` and `HANDLED` are `mktemp` files, removed at the end with `trash.sh`). `gh` takes one `--status` at a time, and a run that timed out or never started is as failed as one that ran and failed:

   ```bash
   set -o pipefail
   for s in failure timed_out startup_failure; do
     gh run list --repo <repo> --status "$s" --limit 100 --json databaseId,workflowName,event,headBranch,conclusion,createdAt,url || exit 1
   done | jq -s 'add' > "$RUNS"
   ```

   A listing that exits non-zero is not a green night: report it (outcome `failed`) and stop.
2. **Alerts** (only when `$SLACK_AUTOMATION_ALERTS_CHANNEL_ID` is set): `slack_read_channel` on that channel only, newest 20 messages; write one line per message `<message_ts><TAB><text and flattened blocks, newlines removed>`, each ending in a newline, to `$ALERTS`. A failed read is not fatal: skip `--alerts` and say so.
3. **Handled set**: `$HANDLED` = the concatenated text of `dev/TODO/*.md` and `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-context/*` (a run id in any of them means it already has a task or job; skip it). Build it with `cat <repo-dir>/dev/TODO/*.md "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/ccxp-context/* 2>/dev/null > "$HANDLED"` (unmatched globs are harmless); with `--repo` naming another repo, use that repo's task directory when it is checked out, else the context files only. The script dedupes by run id only; the persona's workflow-plus-date and ledger-title checks stay with the persona's inline path.
4. **Plan**: `bash <skills-root>/nightly-check/scripts/nightly-check.sh plan --window-hours N --max M --alerts "$ALERTS" --handled "$HANDLED" < $RUNS` prints `run|next<TAB>rca|labrun-rca<TAB>id<TAB>workflow<TAB>url<TAB>alert ts`.
   - Nothing printed: report `all nightly runs green or handled` (outcome `nothing-to-do` under `/routine`) and stop.
5. **Per `run` line, in order**:
   - `rca`: `/rca <id> --repo <repo> --post --no-rerun --report-only`.
   - `labrun-rca`: `/ci alert <channel> <alert ts> --no-rerun --report-only` (it posts the report in the alert's thread). If it stays silent (`not a failure alert`, repo guard) or reports an `*RCA` already there, fall back to `/rca <id> --repo <repo> --no-post --no-rerun --report-only` unless the thread already carries the RCA; never leave a run with neither.
   - Nothing is filed, whatever a run turns out to be: its report names the command the person may type (`/task new`, `/task queue <id> top`, `/drive <id>`).
6. **Report**: one line per run (`<id> <workflow>: <classification>, <open task id, or the command to type>`), then the `next` lines under "left for the next check". Append each investigated run id, one per line, to `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-context/nightly-check-handled.txt` (the step 3 glob reads it, so a reported run is not investigated again). Outcome `ok` when every run was investigated, `needs-human` if a skill stopped for credentials, `failed` on an error.

## Safety

Read-only apart from the reports and posts of `/rca` and `/ci alert`: no task file, queue change, commit, push, merge or `/drive`, and no re-run, publish, promotion, tag or release. Both get `--no-rerun --report-only` here. Acting on a failure at once is the persona's CI rule ([`ci-failure.md`](../../agent-pairing/ci-failure.md)), which calls them without these flags.

## Important Notes

- Tests: `bats tests/nightly_check.bats` (filter, window, dedupe, cap, alert routing, green).
- Task: T20261116-179192 (routines part 3b); the persona side: `agent-pairing/assets/ccxp-agent.md` "CI failure response".
