---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Checks report a pass they never established"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-204727: Checks report a pass they never established

## Problem

- The merge gate, /site verify and several checks treat 'could not read', 'did not run' or 'one keyword matched' as passed.
- `address-pr/scripts/pre-merge-check.sh:221` (medium): The merge gate passes the test plan when it could not read the PR body: a failed gh call becomes an empty body, which counts as zero unchecked items, so a PR can be merged with unchecked pre-merge items.
  - Proof: Ran a copy of pre-merge-check.sh with only the body read failing (502): 'All pre-merge items checked', ALL CHECKS PASSED rc=0.
- `address-pr/scripts/pre-merge-check.sh:221` (medium): The test-plan check fails open: if reading the PR body fails (network or API blip), the body is treated as empty, the gate prints 'All pre-merge items checked' and the PR can be merged with unverified pre-merge items.
  - Proof: Same run as `address-pr/scripts/pre-merge-check.sh:221`: line 221 falls back to an empty body and the gate passes.
- `address-pr/scripts/pre-merge-check.sh:87` (medium): A passing check whose name or link merely contains 'fail' or 'pending' (test-failover, pending-queue-test, a repo named *failover*) is reported as failed or pending, so the hard gate blocks that PR every time and it can never be merged through merge.sh. The script already extracts the state column (CI_STATES) but greps the whole output instead.
  - Proof: Ran a copy of pre-merge-check.sh with a stub gh: 'test-failover pass' and 'pending-queue-test pass' both ended BLOCKED rc=1.
- `address-pr/scripts/pre-merge-check.sh:232` (medium): Unchecked pre-merge items that are indented (nested under a bullet) or written with '*' or '+' are not counted, so a PR with an unrun verification item passes the gate and merges.
  - Proof: Ran a copy of the gate with nested, '*' and '+' unchecked items: ALL CHECKS PASSED rc=0; line 232 counts only top-level '- [ ]'.
- `pr/verbs/address.md:270` (medium): The total wait budget for CI does not work: it is set by exporting WAIT_PR_DEADLINE once, but environment variables do not survive between Bash tool calls. wait-pr.sh then never returns 17, and 'still-pending, call again' can repeat without limit on a stuck check.
  - Proof: Read address.md:270 and wait-pr.sh: deadline comes only from env WAIT_PR_DEADLINE, nothing is stored; an export in one Bash call is gone in the next (drive/SKILL.md:476 gives no persistence either).
- `site/verbs/verify.md:80` (medium): Test-plan boxes are ticked on a keyword match although nothing tested the claim, and the ticks are written into the PR description.
  - Proof: Ran match-testplan.sh with passing route '/', responsive and a11y records: all 4 unrelated boxes ticked.
- `site/verbs/verify.md:46` (medium): If another server already holds the preview port, preview-up reports the preview as up although its own server failed, and all checks and ticks are made against the other site.
  - Proof: Local http.server on the port plus start command 'false': preview-up.sh printed 'Preview up' and exited 0.
- `site/verbs/verify.md:76` (medium): Following the steps as written checks nothing: routes are said to go in a ROUTES variable but the scripts read standard input, and no step runs the dependency installer (ensure-deps.sh) or the orchestrator that does.
  - Proof: ROUTES set and empty stdin: check-routes no output rc 0, a11y/responsive 'no routes on stdin', lighthouse 'not installed'; verify.md never mentions ensure-deps and gives no step to run verify.sh.
- `site/verbs/verify.md:119` (medium): Most documented .verify-site.json settings are ignored (routes, thresholds, sample_routes, a11y, responsive widths, ready_path). A site that requires performance 85 is judged at 80, best practices 95 and SEO 95 at 90, and boxes are ticked.
  - Proof: Grep of verify-site/scripts: only preview-up.sh reads .verify-site.json (preview.build/start/url); lighthouse thresholds come from THRESHOLD_* env defaults 80/90/90/90.
- `site/verbs/verify.md:38` (medium): The PR body, results and preview state use fixed names in /tmp. Two sessions verifying at once can write one PR's description over the other's, and the second run stops the first run's server.
  - Proof: verify.md:38/80/97 use fixed /tmp/pr-body*.md; with a shared VERIFY_SITE_TMP a second preview-up.sh stopped the first run's server.
- `verify-site/scripts/verify.sh:46` (medium): /site verify <PR> builds and checks whatever is checked out in the current directory and never checks that it is the PR's head (no checkout, no HEAD comparison, in neither the scripts nor site/verbs/verify.md). Run from main or another branch, it ticks the named PR's test-plan boxes from the wrong code.
  - Proof: grep for checkout|headRef|rev-parse|HEAD in scripts finds nothing; verify.sh and verify.md never compare the cwd with the PR head (only 'note the HEAD SHA').
- `verify-site/scripts/match-testplan.sh:56` (medium): A single keyword anywhere in a test-plan line ticks it, so items that need a human are ticked on the PR as verified: content claims are ticked by HTTP 200 ('renders'), menu behaviour by the no-overflow check ('mobile'), keyboard navigation by an axe scan ('keyboard'), and a '$375' price by the width keyword.
  - Proof: Ran match-testplan.sh on the four items with one pass each for routes, responsive, a11y: it ticked all four.
- `verify-site/scripts/check-a11y.sh:37` (medium): If the a11y or responsive check crashes part way (axe analyze and page.evaluate are outside the try), the routes already passed stay in the results, verify.sh swallows the exit code with '|| true', and the test-plan item is ticked although most routes were never checked.
  - Proof: Stub playwright/axe throwing on the 2nd route: only '/' passes recorded, match-testplan.sh ticked both items; verify.sh:110,115 use || true.
- `verify-site/scripts/verify.sh:94` (medium): The documented .verify-site.json settings for routes, lighthouse (enabled, thresholds, sample_routes), a11y.enabled and responsive (enabled, widths) are never read; only preview.build/start/url are. A repo that sets stricter thresholds is judged by the defaults (performance 80), so a score below its own bar passes and the box is ticked. The documented route fallback (the config list or a one-hop crawl) does not exist either: without a sitemap only '/' is checked.
  - Proof: grep for the config keys in scripts finds nothing; only preview.build/start/url are read; no crawl or config route list in verify.sh.
- `verify-site/scripts/preview-up.sh:73` (medium): If something else already serves the preview URL, the script reports 'Preview up' even though its own server failed to start, so the checks run against another site or an old build and tick the PR from it. site/verbs/verify.md says to stop when the port is in use.
  - Proof: Another server on 127.0.0.1:8793 and preview.start that exits 1: preview-up.sh printed 'Preview up', rc=0; verify.md step 3 says stop on port in use.
- `nightly-check/scripts/nightly-check.sh:36` (medium): Only runs that concluded 'failure' count. A scheduled run that ended 'startup_failure' (broken workflow file) or 'timed_out' is never investigated, and /ci check reports all nightly runs green.
  - Proof: nightly-check.sh plan prints nothing for startup_failure or timed_out, a run line for failure; check.md lists with --status failure only.
- `customer-support/scripts/transition.sh:70` (medium): /support request-confirm, described as a nudge comment on a delivered issue, posts nothing: the script exits 0 without any comment and the instructions never tell the agent to write one, so the customer can be reported as nudged when they were not.
  - Proof: Ran transition.sh request-confirm with a stub gh on a delivered issue: rc=0, only 'issue view' called; lifecycle.md and the verb file give no comment step
- `_session/lint_frozen.sh:45` (medium): The lint-frozen guard never fires on an installed plugin. It looks for the task linter under <profile>/skills/, but the plugin's files live in the plugin cache, so every task reads as claimable and drive or task claim opens a claim PR that the frontmatter check will reject.
  - Proof: Bad-frontmatter task with profile lacking skills/: is-frozen rc=1; with LINT_TASKS_PY at bundled linter rc=0; nothing in the tree sets LINT_TASKS_PY
- `design-score/scripts/score.sh:102` (medium): Section presence is matched ignoring case but section content is matched with case. A design doc headed '## Test Plan', '## Done Criteria' or '## Regression Test' scores 0 for those checks, and a support task fails the hard gate with the false message that the section is empty.
  - Proof: Scored the same support doc twice: title case gives C4 0/6, C5 0/16, 'Regression test is empty', FAIL; sentence case gives 77 PASS
- `repo-conventions/templates/task.md:8` (medium): The task template says `depends_on` entries `pr:<n>` and `run:<id>` are read by task-ready.sh, but the task lint rejects both. A user who follows the template gets a failing lint in lint.sh and in the lint-tasks action.
  - Proof: Read templates/task.md line 8 and task-ready.sh pr:/run: cases; ran lint_tasks.py on depends_on: [pr:12, run:345]: both rejected, exit 1.
- `repo-conventions/templates/link-check.yml:7` (medium): The workflow runs only for changes under dev/, yet the conventions say to make `link-check` a required status check. GitHub leaves a required check of a path-filtered workflow pending, so a pull request that does not touch dev/ cannot merge.
  - Proof: Read link-check.yml (pull_request paths dev/**) and conventions.md:102 (make it required). The pending state of a path-skipped required check is GitHub's documented behaviour; not run here.

## Wanted

- A check that cannot read or run fails and says so; boxes are ticked only for what was tested on the PR's head.

## Test that is red today

- BATS: pre-merge-check.sh with a failing gh body call exits non-zero; match-testplan.sh leaves 'I checked the copy reads well' unticked after an HTTP 200.

## Progress

### Part 1: merge gate and wait budget

- Mended: the four `pre-merge-check.sh` faults (the two bullets at line 221 are one fault) and the wait budget (`pr/verbs/address.md:270`)
- Same pattern, mended with them
  - an empty check list with exit 0, or `gh pr checks` failing with every row passed, was a pass
  - review threads past the first 100 were never read
  - "All comments resolved (Copilot Coding Agent)" was printed where nobody had reviewed
  - a line that merely mentioned `### Post-merge` ended the pre-merge part, hiding the items after it
- Left as it is: the Copilot requirement is still keyed on `pushedDate` (self-check finding `pre-merge-check.sh:151`)
- Not done: reading fences and comments as GitHub does. Two review rounds each found a way such a reader hides a real box, so the gate reads every line
- Compared old and new gate, read-only: same verdict on 76 pull requests (60 merged, 15 closed unmerged, 1 open); same unchecked items on all 943 merged descriptions; only the wording of passing lines differs

## What a user will notice

| Merge refused with | What to do |
|---|---|
| `Cannot read the PR description, so cannot tell whether the test plan is done` | Run the gate again; if it repeats, `gh pr view <n>` |
| `N unchecked pre-merge item(s)` for an indented, numbered, `*` or `+` box, also in code or a comment (a top-level one there always counted) | Do it and tick it; write an example as `[_]` |
| `Failed to get CI status (API error?)` | Run again; read the gh line under it |
| `gh pr checks exited N although no listed check failed` | Run again |
| `CI has an unknown check state` | `gh pr checks <n>`; a state gh did not have before needs a mend in the gate |
| `N unresolved comment(s)` or `Failed to parse unresolved thread count` past 100 threads | `review-threads.sh list <n>` |

- No longer refused: a passing check whose name or link says `fail` or `pending`
- `wait-pr.sh` now ends in `budget-exhausted` after 3600 s of repeated calls on one head; `WAIT_PR_BUDGET=<seconds>` changes it

### Part 2a: how a site check runs

- Mended: the commit is checked (`verify.sh:46`), the port (`preview-up.sh:73` and `verify.md:46`, one fault), fixed `/tmp` names (`verify.md:38`), a crash half way (`check-a11y.sh:37`), settings never read (`verify.sh:94` and `verify.md:119`, one fault), steps that checked nothing (`verify.md:76`)
- Same pattern, mended with them: a sitemap part that could not be read was skipped; an error page passed axe and the width check; the description read before the build was written back over later changes

| `/site verify` now stops with | What to do |
|---|---|
| `this checkout is not at the head of PR #N`, or `holds what PR #N does not` (exit 5) | Run it in a clean worktree after `gh pr checkout N` |
| `something already listens on host:port` (exit 3) | Stop that server, or set another `preview.url` and `preview.start` |
| `unknown setting ...` (exit 2) | Fix `.verify-site.json`; a typo used to mean the default |
| `NOT A PASS: <check> did not run to the end` (exit 1) | Read the `not checked` lines in the report |
| `..., so the routes are not known` (exit 6) | Mend the sitemap; with no sitemap, list `routes` in `.verify-site.json` |
| `another verify-site run (pid N) holds port P` (exit 3) | Wait for it, or use another port |

- `preview-up.sh` no longer stops another run's server; `preview.start` must stay in the foreground

### Part 2b: which boxes a site check ticks

- Mended: one keyword ticked an item (`verify.md:80` and `match-testplan.sh:56`, one fault); the build item ticked because the script ran
- `match_testplan.py` ticks an item only when every word of it is about something one check measured, and every path, width and score it names was measured
- Same pattern, mended with them: only the first line of an item was read; boxes under Post-merge, in code and in comments were ticked

What a user will notice (boxes): fewer boxes are ticked. An item with a word no check measures (`menu`, `keyboard`, `renders`, `links`) stays for a person, as does `every page` when the routes came from the crawl. To have a box ticked, write it as in the table in `site/verbs/verify.md`, one claim of one check per item.

### Part 3: the rest

All six bullets held and are mended: nightly runs that timed out or never started, the `request-confirm` comment step, the linter of an installed plugin, heading case in the design score, `pr:<n>` and `run:<id>` in the task lint, the `link-check.yml` path filter.

- Same pattern, mended with them: `**Type**: Support` with a capital switched the support hard gate off; a lint-frozen probe that could not run now says `not checked` (it still counts as claimable, on purpose)

What a user will notice:

- `/ci check` investigates more runs, and reports `failed` when a listing fails
- `transition.sh request-confirm` prints `Nothing was posted`: post the drafted comment on the person's order
- In a repository whose workflows run the task lint, `drive` and `task claim` now refuse a task whose frontmatter fails it: mend the frontmatter first. A repository without that check is not affected
- A support task headed `Support` must now pass the Repro and Regression test gate
- Repos that copied `link-check.yml` keep the old filter: remove `paths:` under `pull_request`

### Part 4: the same pattern elsewhere

A read of the other scripts whose answer decides something. Each fault had a red test first:

- `secrets-check` fallback: forced colour, an external diff driver or a failed `git diff` read as clean
- `review-threads.sh list`: thread text too long for a command line became an empty list
- The pull request's task lookup: a failed `gh` call meant "no task", so the entry gate said `untracked` and the support gate passed
- `gcpr-prep.sh secrets-check`: a failed `git status`, `rev-list` or `diff-tree` scanned nothing and said clean
- `sensitivity-check`: an unreadable message or text file was a warning
- `verify-delivery.sh`: names after the tenth were dropped
- Standup: timed out and never started runs were not failures; HUD: an unread default branch showed all clear
- `check-orphaned-refs.sh`: a failed diff was "no orphaned references"
- From the review: unreadable or non-ASCII file names were skipped, and a byte that is no UTF-8 hid a token from both secret scans

The rest is filed as T20261231-425455.

What a user will notice:

- `/pr address` says `unknown` for a pull request `gh` cannot read, and the support gate says `BLOCKED: support gate cannot read PR #N`: check `gh auth status` and the network, then retry
- With `PROJECT_PAT` or `SESSION_TOKEN` exported and unable to read the repository, the entry gate says `unknown` for a tracked pull request: the claim was not read. Unset it for `/pr address`, or give it read access
- `SENSITIVITY=blocked reason=...-unreadable`: give a file that exists
- `SECRETS=blocked reason=git-...-failed`: mend the repository (a broken index or a missing object), then run again

## Closed (2026-12-31)

- Shipped in [PR #970](https://github.com/xinzweb/ccxp-skills/pull/970), [#971](https://github.com/xinzweb/ccxp-skills/pull/971), [#972](https://github.com/xinzweb/ccxp-skills/pull/972), [#973](https://github.com/xinzweb/ccxp-skills/pull/973) and [#974](https://github.com/xinzweb/ccxp-skills/pull/974). All 21 bullets held and are mended; the two at `pre-merge-check.sh:221` are one fault.
- Checks are stricter; see "What a user will notice" above, for the next version number. No version bump here.
- Not verified: the site check was tested with stand-ins for curl, npm, node and Lighthouse, not on a live site with a browser.
- Left: the Copilot review requirement and the other items in T20261231-425455.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; each fault had a red test before its mend
- Verification (`/check done`): by hand, the affected bats files and CI on each pull request
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no
