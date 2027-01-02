# CI failure response (persona section "CI failure response")

Owner's standing rule: "if you detect the CI failure, ... immediately started investigation and create new task, top it, and drive it right away." No question first. The persona keeps a short summary; this page holds the procedure.

## Script

- `bash <plugin-dir>/agent-pairing/scripts/ci-failures.sh plan [--default-branch <b>] [--todo-dir dev/TODO] < runs.json` filters the run list (below), drops handled run ids and applies the cap: lines `dispatch<TAB>id<TAB>workflow<TAB>url` (start a job) and `next<TAB>...` (list under Next).
- `prompt <run-id> [workflow] [url]` prints the job prompt (owner rule, steps, stops); `record <run-id>` marks the id handled right after dispatch (marker file `<profile dir>/ccxp-ci-handled.txt`). Tests: `tests/ci_failures.bats`.

## Detection

- The dispatcher checks CI at the start of each user turn and on each autopilot wake. While it is idle the watcher of `idle-wake.md` runs this check by script and wakes it only for an unhandled failure.
- A run that failed, timed out or never started went wrong, and gh takes one `--status` at a time. So per repo in scope (the session repo by default) run these read-only listings into `plan`; this is the command, also where the persona's summary names `--status failure` alone. A listing that exits non-zero is not a green repo: say so.

  ```bash
  set -o pipefail
  for s in failure timed_out startup_failure; do
    gh run list --status "$s" --limit 20 --json databaseId,workflowName,event,headBranch,createdAt,url || exit 1
  done | jq -s 'add' | bash <plugin-dir>/agent-pairing/scripts/ci-failures.sh plan --default-branch <b> --todo-dir dev/TODO
  ```

  `<b>` is the repo's default branch (`gh repo view --json defaultBranchRef`); without it `plan` assumes `main`.

- Red is red (owner, 2026-11-20): keep any run on the repo's default branch (`defaultBranchRef` from `gh repo view --json`), any `schedule` run and release runs from a tag push, whatever the workflow; ignore PR-branch runs.

## New means not yet handled

- The run id appears in no open `dev/TODO` task, no running or finished job's context file (`${CLAUDE_CONFIG_DIR:-$HOME/.claude}/ccxp-context/`) and no ledger title, and the workflow plus date match none either. The list and briefings of `/ci check` and `/ci nightly` do not count.
- Every dispatch puts the run id in the job title and its context file, so this is the dedupe record.

## Action

- Per new failure, dispatch a background job at once (ledger job, repo context block as usual, isolation per the persona's "Jobs that could collide").
- Its prompt: run `/rca <run>`; file a task with `/task new` (title names workflow and root cause); `/task queue <id> top` it; then `/drive` it to completion (merges only through `/pr address`, plain `--rebase`, never `--admin`).
- Final step (T20261218-839823; owner: "we don't wait for the next nightly"): after the fix PR merges, the job first judges the workflow (`bash <plugin-dir>/rca/scripts/rerun-gate.sh file <workflow.yml>` on the default branch's file) and only on `rerun=ok` (exit 0) dispatches it on the default branch (`gh workflow run`, same inputs as the failed run where readable), polls with a bounded wait (30 minutes at most) and reports the green run URL. Red means one more RCA round, bounded by `CCXP_CI_RUN_FIX_CAP` (default 2 fix PRs per run). The task closes only on a green manual run or `NEEDS INPUT` (unreadable inputs, secrets, expired credentials, timeout: name the run URL). Any other answer: it starts nothing and names the workflow and the reason to the owner (`NEEDS INPUT`). Only nightly-style test workflows; never release, publish, promote or tag; no `--admin`. The infra-flaky shortcut stays: its green re-run already is the manual run.
- Reply with one line: which run failed and the job number.
- **Nightly runs**: this path handles them too. The `nightly-check` routine (`/ci check`) only reports, so a run it reported still gets its job here.
- **One path**: a failed run that has an alert in #slack-automation-alerts gets the `labrun-rca` job of the "Slack alerts check" (`alerts.md`) instead of a bare `/rca` job; no alert keeps this job.

## Cost caps and the evidence rule (T20261207-514966)

- Source: GitHub Agentic Workflows "CI Doctor" (read-only, `timeout-minutes: 10`, one issue or comment per investigation, log excerpts and confidence required) and a community write-up (limit scope, track cost per failed run, require evidence before the agent acts). Result: **keep and extend**, not drop.
- Scope: unchanged. Red is red (owner, 2026-11-20), so no failure type is dropped to save cost; the caps below bound spend, never the response.
- Caps: per turn `ci-job-cap.sh` (default 6, unchanged); **per run id** one job (the marker) and at most `CCXP_CI_RUN_FIX_CAP` fix PRs (default 2); past it the job stops with `NEEDS INPUT` naming the PRs tried.
- Evidence line: the task body quotes the failing job, step and first meaningful error (a few log lines, commit SHA) before any task is filed or fix opened; unprovable means `Unconfirmed` plus an instrumentation task (`/rca` step 3). It is an output requirement, never a question and never a wait: the owner's rule above still starts the investigation, task, `/task queue <id> top` and `/drive` at once.
- Never silent: a failure over the per-turn cap is listed under Next (the `plan` command prints a stderr notice with the count), and a hit per-run cap is a `NEEDS INPUT` report.

## Limits

- At most N such jobs per turn, N from `bash <plugin-dir>/agent-pairing/scripts/ci-job-cap.sh` (default 6); list the rest under Next. Never re-dispatch the same run id; the dispatcher never loops or polls (the bounded poll above runs inside the job only).
- When `/rca` classifies it infra-flaky and the re-run is green, that is the investigation: no new task.
- The job must not publish, promote, tag or release, nor start any workflow again (`gh workflow run` or a re-run) unless `rerun-gate.sh` answered `rerun=ok` for it; it stops with `NEEDS INPUT` for expired credentials or owner-account needs; it never uses the autopilot dispatch clone.
