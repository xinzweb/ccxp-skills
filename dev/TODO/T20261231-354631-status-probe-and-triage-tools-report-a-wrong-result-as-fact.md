---
status: Open
estimation: 1
source: self-check 2026-12-31
type: bug
description: "Status, probe and triage tools report a wrong result as fact"
---

# T20261231-354631: Status, probe and triage tools report a wrong result as fact

## Problem

- Unreadable, cut or unlike data is counted as read and compared, so the answer is wrong and looks certain.
- `biz-review/scripts/biz_review.py:152` (medium; new): The queue-health section of the business review reports green when none of the hub's member repos could be read (for example not registered or not cloned on this machine). It says '0 open across 2 repos', counting the skipped repos as read, so the overall report can be GREEN on no data.
  - Checked: Ran queue-health on a sample hub with two members and an empty repo registry: STATUS green, '0 open across 2 repos', with only a hub warning as the action.
- `quality-probe/scripts/probe.sh:463` (medium; still open since 2026-12-30, line as of f95e4da8): The quality probe reports false regressions, which then force an explanation line before a task can close. It compares this task's touched files with the previous task's (different files), so file_loc and max_fn_lines rise whenever the files are larger; secrets and dup_pct are measured over the whole repository although check probe says each probe measures touched files only.
  - Checked: Ran probe.sh for two tasks on different files: file_loc and max_fn_lines flagged as regressed; code still runs jscpd and gitleaks over the repo root (read only, not installed) against the 'touched files only' text.
- `quality-probe/scripts/probe.sh:463` (medium; still open since 2026-12-30, line as of f95e4da8): The delta compares this task's touched files with the last record, which is another task's files. Lines of code or function size going up then counts as a 'regression', so ordinary tasks get warnings and the close check fails until someone writes an explanation for nothing.
  - Checked: Ran probe.sh twice in a throwaway repo: the second task's larger, different file was reported as a regression with EXPLAIN-AT-CLOSE; verify-close.sh (read, not run) still fails a close without that line.
- `quality-probe/scripts/probe.sh:463` (medium; new): The probe compares a task's size numbers with the last record of any other task, over different files. Touching a longer file than the previous task did prints 'file_loc regressed', and verify-close then fails the close until an explanation is written for a regression that did not happen.
  - Checked: Two probe runs for different tasks on different files printed 'WARNING: file_loc regressed (delta 299)' and EXPLAIN-AT-CLOSE; read verify-close: it fails the quality check without an explanation line.
- `check/verbs/probe.md:129` (medium; new): The verb says it measures the touched files only and leaves legacy debt out, but duplication and secret counts are taken over the whole repository, so a task is warned about (and must explain) debt or changes that are not its own.
  - Checked: Read probe.sh: jscpd and gitleaks both run over the whole repo root, against the verb's 'Touched-files-only' text (those two tools are not installed, so not run).
- `nightly-rca/scripts/nightly-rca.sh:43` (medium; still open since 2026-12-30, line as of f95e4da8): A run that is still waiting to start is never classified 'queued': with no job started, start time falls back to the creation time, queue_min is 0, so it reads 'running' and, after 6 hours, 'hung' - the exact long-queue case the verdict was added to tell apart from a hang.
  - Checked: Ran 'nightly-rca.sh classify' on a run with no started job: after 2 hours 'verdict=running queue_min=0', after 8 hours 'verdict=hung queue_min=0', never 'queued'.
- `nightly-check/scripts/nightly-check.sh:39` (medium; new): Failed nightly runs over the per-call cap are reported as left for the next check, but with the daily schedule and the 26-hour window they have aged out by then and are never investigated; the next check reports nothing to do.
  - Checked: Ran the planner on five failed runs: day 1 prints 3 run and 2 next; 24 hours later with the 3 handled it prints nothing. The verb says other runs' inline handling does not cover nightly ones.
- `help-net/scripts/probe.sh:75` (medium; still open since 2026-12-30, line as of f95e4da8): The list of Google address ranges is incomplete, so a normal DNS answer is reported as possible poisoning, and /net help can then diagnose a poisoned or broken resolver on a healthy network.
  - Checked: Ran the case block of probe.sh: 172.253.x, 173.194.x, 108.177.x and 192.178.x (published Google ranges, from knowledge, not fetched) all give false_POSSIBLE_POISONING.
- `help-net/scripts/probe.sh:39` (medium; new): The service name is looked up by a device-name prefix, so primary interface en1 also matches en10 to en19 and the first in service order wins. A Wi-Fi connection can be reported as an iPhone tether (is_tether true), which steers the diagnosis to a hotspot throttle.
  - Checked: Ran only the lookup and tether lines with a made-up service order (en13 before en1), primary en1: service 'iPhone USB', is_tether true.
- `slack-check-reply/scripts/pending.sh:32` (medium; new): Asking for replies by task id misses an escalation raised on that task's PR, which is stored under '<task-id>-pr<N>'. It answers that no thread was recorded, and the verb then also skips the standup thread, so an owner's answer there is not found.
  - Checked: Added a thread keyed <id>-pr7 and asked for <id>: 'no escalation thread recorded', exit 3; the replies verb says on exit 3 to skip the standup step too.
- `_slack/webapi.sh:190` (medium; new): find-by-text searches only a message's text and attachments, not its blocks. An alert whose run link sits only in a button block is never found, so a headless standup does not post its RCA reply under it, although ccxp/SKILL.md tells it to use find-by-text for exactly this search and says such alerts carry the link only in a button.
  - Checked: Replaced the history call with a fixed message carrying the run URL only in top-level blocks: find-by-text printed []. Its filter reads text and attachments only, while the standup skill says to use it to match blocks too.
- `retro/scripts/stale-escalations.sh:58` (medium; still open since 2026-12-30, line as of f95e4da8): Rule A checks PR number N in whatever repo the retro runs in, but a '<task>-pr<N>' thread carries no repo. For a cross-repo task the PR is in the target repo, so a long-merged PR with the same number in this repo marks a still-pending owner escalation resolved; it leaves the blockers list and is pruned after 7 days.
  - Checked: Read stale-escalations.sh: Rule A still runs gh pr view <N> with no repo, and threads.sh add as /drive calls it records no repo for a <task>-pr<N> key.
- `_gh/ci-triage.sh:137` (low; still open since 2026-12-30, line as of f95e4da8): A failing gh call (bad login, wrong repo, no access) is discarded: the script prints that the run 'may not have failed' and 'no failed-step log available' and exits 0, so /rca sees an empty result instead of the real error.
- `_session/task-state.sh:103` (low; new): When GitHub cannot be read, the state query prints 'PRs: (none)' with exit 0, so a task with an open PR looks untouched.
- `_slack/webapi.sh:175` (low; still open since 2026-12-30, line as of f95e4da8): find-by-text with no bot token returns an empty list and success, so a caller reads 'no such message', although the README says every function fails closed without a token.
- `address-pr/scripts/auto-pick.sh:60` (low; still open since 2026-12-30, line as of f95e4da8): Auto-pick reports 'no open PR to address' when listing PRs failed, and with more than 30 open PRs it never sees the oldest ones (gh's default limit returns the newest 30 before the oldest-first sort).
- `biz/verbs/review.md:45` (low; still open since 2026-12-30, line as of f95e4da8): The email digest reads at most 15 threads of the label and says nothing when there are more. Overdue threads beyond the cap are never aged, the count is wrong, and the section can show green while replies are overdue.
- `biz/verbs/review.md:45` (low; new): The email digest reads at most 15 threads carrying the label, answered ones included, and nothing records that the list was cut. With more than 15, threads waiting for a reply can be left out while the section reports its count and colour as complete.

## Wanted

- A result is given only for data that was read in full and compares like with like; otherwise the output says what was not read.

## Test that is red today

- BATS with stubs: biz review with unreadable members is not GREEN; the probe compares the same files; a queued run with no started job reads `queued`.
