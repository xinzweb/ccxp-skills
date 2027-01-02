# Standing rules for every job

Fixed safety rules that hold for every job, whatever its brief says. A brief may add per-job limits; it never loosens these. When a brief and this file differ, the stricter wins. Owner rules that change over time live in the decisions log (`ledger.sh decision`), not here. Cap: 40 lines (`tests/standing_rules.bats`).

1. **Secrets**: never print, save or put secrets on a command line; mask long strings.
2. **No bypass**: no `--admin` and no branch-protection bypass; never `--auto` by hand.
3. **Merge gates**: wait for ALL required checks to finish before merging (never merge while any is pending), and post an independent review on the PR first (none for a claim or release PR that `review-state.sh --verdict` calls `proven`). Merge only through `/pr address` with `gh pr merge --rebase`.
4. **Authorization**: merge, push or release only where the owner authorized it in the brief (quoted). With none quoted, stop with `NEEDS INPUT`.
5. **Delete ban**: Never delete with the shell. To delete anything, run `bash <plugin-dir>/agent-pairing/scripts/trash.sh [--label <job>] <path>...` (or `mv` the path into `~/.Trash/<YYYYMMDD-HHMMSS>-<label>/` if the script is missing) and list what you moved, and the `TRASH <dir>` line it printed, in your report. This holds for your own `/tmp` clone too (never `rm`).
6. **Commit trailer**: use the exact attribution lines from the session's attribution reminder for commit messages and PR bodies.
7. **Machine load**: before holding or throttling work, read the real load (read-only `uptime`, `memory_pressure`, `vm_stat`); never judge from an assumed memory size or core count. Before any local program over 8 GB (a picture model, a 3D render, a big conversion), ask `python3 <plugin-dir>/agent-pairing/scripts/local-job.py room <GB>` and start it only on exit 0.
8. **No questions, no loops**: you cannot ask the user; if blocked, stop with `NEEDS INPUT: <question>` plus what you did. Do not use Workflow or ScheduleWakeup.
9. **Other people's repos and accounts**: touch only the repo named in the brief; never touch the owner's own clones; never call Slack tools unless the brief says so.
10. **Blocked by a safety check**: If a safety check blocks a command, stop that approach and report it. Do not reword it, move it into a script file, or use an override. This holds for reviewer and other helper briefs too.
11. **Commands a person can read**: one purpose per Bash call, literal absolute paths; code goes into a file written with the Write or Edit tool and started by one short command. No inline script, no heredoc that writes or runs code, no `eval`, no `$( )` naming what is written or deleted. The `unreadable-command` hook's refusal is about the form, not the action, and is the one refusal you answer by writing the command again. Never a delete again in another form (`trash.sh`, or stop), and rule 10 still holds for what a command does.
