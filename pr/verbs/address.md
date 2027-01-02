Address a PR's review comments, verify CI and affected pipelines, then merge or notify.

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Argument

`<arg>` is optional:

- `/pr address 188` — address a specific PR
- `/pr address https://github.com/<owner>/<repo>/pull/188` — by URL
- `/pr address` — auto-pick the next open PR (oldest first, authored by us)
- `/pr address 188 --force-claim=<holder>` — the owner takes the task's claim over from a live-looking holder (§1.7); only when the owner typed it

## Workflow

### 1. Find PR, authorship gate (§1.3) and ownership (§1.6)

One read-only script decides all three; it writes nothing:

```bash
GATE=$(bash <skills-root>/address-pr/scripts/entry-gate.sh <number|url|-> [--force-claim[=<holder>]]); RC=$?
```

`<number|url|->`: a PR number, a `…/pull/<n>` URL, or `-` to auto-pick (our own open PRs only; oldest-first, skipping `owned:<other>`/`unknown` and any PR on hold (§1.8), so one permanently-owned or held PR cannot block the rest). `$GATE` is one JSON line `{number, task_id, author, verdict, head_ref, head_sha, admitted}`. `$RC` is the gate; **anything not in this table, or an empty `$GATE`, is a stop** (fail closed):

`admitted` is the rule that let the PR in (§1.4): print it in the run report as `admitted by: <rule>`.

- `0` (`mine`, `untracked`): proceed to §1.5 (`untracked` includes a docs-only PR whose every changed file is under `dev/JOURNAL/` and whose task is closed: nothing left to claim; also our own PR, any files, whose task is closed: no claim to defer to; also `admitted: claim-in-pr`, `claim-in-pr:dead-clone`, `parked-docs-only` and `docs-dead-holder`, §1.4: merge those with `--match-head`)
- `10` (`free`): claim the task first (§1.6 `free`), then proceed (the gate has already tried the three `free` admits of §1.4)
- `11` (`new`): claim on the PR's own branch (§1.6 `new`), then proceed
- `12` (`reclaim`): our own claim takeover PR of a reclaimable claimant (§1.4), or of the holder the owner named (`admitted: claim-takeover:forced`, §1.7), or `admitted: claim-only` / `claim-only:dead-clone` / `close-dead-clone` (§1.4): proceed, and merge only with `--match-head`
- `13` (`owned:<agent>`, forced takeover confirmed): the owner typed `--force-claim=<holder>`: take the claim over through a claim PR first (§1.7), then gate this PR again
- `20` (`foreign`): neither ours nor a trusted author: **hard stop, no write action of any kind** (below)
- `21` (`owned:<agent>`): defer: another session owns the task; do not run the loop or merge
- `22` (`unknown`): defer: ownership unresolvable (fail-safe, never a silent merge)
- `23` (`owned:<agent>`, `--force-claim` without the holder typed back): stop; tell the owner whose claim would be displaced and the exact flag the script printed, and wait for the owner to type it (§1.7)
- `1`: `-` found no pickable PR: report "No open PRs to address" (the script's stderr names skipped PRs) and exit
- `2`: usage, fix the argument

**`20` foreign PR** (authored by someone else, a bot like `app/*` included, unless §1.4 lists that exact login; or author/login unreadable): the explicit number/URL path is not filtered by `--author @me`, so `address-pr 877` would otherwise review, edit and **merge a teammate's PR**. No merge, push, review comment, body/label edit or task-claim write.

- **Autonomous context** (`/ccxp` cron, auto-pick, `/drive` dispatch): `echo "PR #<number> authored by <author> (not us) — skipping, not touching."` and **exit**. Never pick a foreign PR again this run.
- **Explicit human invocation**: STOP and ask the user what they want — a read-only review/summary is fine if they confirm, but **never merge or mutate a foreign PR**, even on request (tell them to merge it themselves or have the author do it). Treat "help with" as advisory-only.

§1.3 is about **whose PR it is**; §1.6 about **which CC session is driving our shared PRs**; the script checks them in that order and both must pass. The §1.5 Project writes below run only after the gate.

### 1.4. Trusted authors and claim takeover PRs

The two narrow ways past a hard stop. Both are decided by the gate script, never by the session.

**Trusted author** (`admitted: trusted-author:<file>`). A repo lists extra PR authors in `dev/address-pr-trusted-authors.txt`, so that a bot's PR (a release branch merged back, for example) can be reviewed and merged.

- One login per line as `gh pr view` reports it (`app/<slug>` for an app), matched exactly, ignoring case. No globs; `#` comments and blank lines allowed.
- Read from the default branch only. A missing list, a failed read or one malformed line means `foreign`. A trusted author's PR that changes the list is `foreign` too.
- Every other gate is unchanged: ownership (§1.6), the fresh independent review, all required checks green, `merge.sh`, rebase merge. For an `app/` author the task id comes from the body `Task:` line or the branch name only, not from commit headlines.
- **No writes to their branch:** never push, force-push or commit to the PR head of a trusted-author PR. A needed review fix, rebase or `new` claim is `NEEDS INPUT` naming the PR. A `free` task is still claimed, through its own claim PR.
- Auto-pick does not auto-pick trusted authors: run `/pr address <number>` explicitly.

**Claim takeover PR** (`admitted: claim-takeover`, exit `12`). A PR that takes a task over from a reclaimable claimant reads `owned:` although it is what clears that claim. `claim-takeover.sh` admits it only when it is ours and its whole diff is that one task file's claim fields; every other `owned:` case still exits `21`.

- A review finding is never fixed by adding changes outside the claim fields: stop and report instead.

**Narrow admits of our own PR**. The gate admits five shapes the claim procedure cannot serve, each decided by a script, each `admitted by: <rule>` in the report, and all merged only with `merge.sh <number> --match-head <reviewed sha>`, never `--auto` (merge.sh refuses them unpinned or armed). Everything else keeps its verdict.

- `claim-only` (exit `12`, verdict `free`): our PR whose whole diff is one task file's claim fields on a task nobody holds (`claim-takeover.sh --free`). Refused if another session holds the claim, the PR touches any other file, the claim on the head is neither this clone's nor a `:dead-clone` one, or the PR is not ours. `claim-only:dead-clone` is the same when the claim on the head is that of another clone of this machine whose session is over (clone removed, or its session positively dead: `task_claim.sh host-state` says `gone` or `dead`; a crashed clone that still exists reads `orphan` and is not admitted): the claim PR a removed worktree left behind. A live clone, another machine or a human name stays `free` (exit `10`).
- `claim-in-pr` (exit `0`, verdict `mine`): our implementation PR that carries its own claim commit (`claim-pr.sh --no-branch`) on an existing task that is free on `main`. Needs a `claimed_by:` line on the head (`main` may lack the line, it must hold no claim), this clone's claim on the head, a same-repo task, and no other task or parking file changed (`task_claim.sh pr-head-claim`); any other implementation file may change. `claim-in-pr:dead-clone` is the same with the claim of an ended clone of this machine, as above. Else the verdict stays `free`.
- `parked-docs-only` (exit `0`, verdict `untracked`): our PR on a task in `dev/PARKING` that is unclaimed, every changed file a `.md` under `dev/JOURNAL`, `dev/EPICS`, `dev/docs` or `docs/` or the task's own parked file (never `SKILL.md`, `CLAUDE.md`, `AGENTS.md`, another parked task), nothing under `dev/TODO`. It claims nothing and un-parks nothing (`task_claim.sh pr-parked-docs`). One code file or config in the diff, or a claim on the head, means not admitted.
- `close-dead-clone` (exit `12`, verdict `reclaim`): our close PR (the task's move to `dev/JOURNAL`, status `Done`, claim fields cleared) when the holder on `main` is `cc1-<this machine's id>:<hash>` and reads reclaimable: a removed clone at once (base status In Progress or Review), else the stale window. Needs a diff of exactly the move, plus at most what `close-move.sh` and the queue strike write besides it: `dev/TODO/queue.md` with removed lines only, each naming the task, and `dev/EPICS/*.md` whose changed lines all name the task; and no other open PR naming the task (`claim-takeover.sh --close`). The claimant identity scheme is unchanged: a holder of another machine, or a live one, still exits `21`.
- `docs-dead-holder` (exit `0`, verdict `untracked`): our docs PR on a task whose holder on `main` is a removed or dead clone of this machine and reads reclaimable and no other open PR names the task (as for the close). The PR leaves the claim alone: it changes the task file (its whole frontmatter byte for byte, only the body differs) and otherwise only docs (`.md` under `dev/docs`, `dev/JOURNAL`, `dev/EPICS`, `docs/`; never `SKILL.md`, `CLAUDE.md`, `AGENTS.md`, `dev/TODO`, `dev/PARKING`). A holder on another machine or a live one still exits `21` (`claim-takeover.sh --docs`).

### 1.7. `--force-claim=<holder>` — the owner takes a live-looking claim over

For a PR whose task is held by a claimant that still looks live (exit `21`), when the owner wants it anyway. It is the owner's own flag, so:

- **Only the owner's message supplies it.** The value comes from the user's own message, never from this session's earlier output (the gate prints the string to type on exit `23`: show it to the owner and stop). `/drive`, `/autopilot`, `/ccxp`, auto-pick and every other script never pass it. The gate refuses it (exit `2`) with `-` and under `CCXP_CRON_MODE=1`.
- **Two steps.** `/pr address 188 --force-claim` alone ends at exit `23`: nothing is written; the output names the holder's full claim value. The owner then types `--force-claim=<that value>`. A wrong value is exit `23` again.

With the value typed (exit `13`):

1. `bash <skills-root>/address-pr/scripts/force-claim.sh prepare <pr> <holder>` from a clean, fresh `main`: it re-checks the gate, cuts `t<id>-claim`, writes the forced takeover into that one task file and commits it. It prints the branch and a PR body file; the body says `Claim forced by owner ... previous holder <holder>`.
2. Push the branch, `gh pr create --body-file <that file>`, and address that claim PR in the same run with the same typed value: `entry-gate.sh <claim-pr> --force-claim=<holder>` admits it only when it is ours, one task file, claim fields only, and the holder named is the one on `main` (`claim-takeover.sh --forced` skips nothing else); then the usual fresh independent review, required checks and `merge.sh <claim-pr> --match-head <sha> --force-claim=<holder>`. A conflict on the claim line means another session took the task first: defer, never retry.
3. After it merges: `verify-landed <id>`, `force-claim.sh record <pr> <claim-pr-url> <holder>` (appends the same line and the claim PR link to the body of the PR you were asked to address), then gate that PR again without the flag (`mine`, exit `0`) and continue at §2.

- **What stays**: the independent review of both PRs, every required check, the hard gate, `--match-head`, and no `--admin`. Nothing else about the PR's own loop changes.
- **Where it is recorded**: both PR bodies, the claim commit message, and the task's `claimed_takeover_from` line (kept until the task closes). A claim commit never carries prose in the task body: the verifier rejects any body change.
- A holder that is a person's name (a hand-assigned claim) is forced the same way, by typing the name back.

### 1.8. Hold gate — a PR on hold is never merged (owner rule d268)

`bash <skills-root>/address-pr/scripts/hold-gate.sh <number>` decides; `merge.sh` and `auto-pick.sh` run it themselves, and no flag, env var or argument skips it. Run it once right after the entry gate: exit `31` or `32` means stop this PR (report `NEEDS INPUT: PR #<n> is on hold`, naming the reason it printed), no review loop, no merge, no push.

- **Held when** any of: the PR is a **draft**; it carries the label **`hold`** (case-insensitive); or its title or body has an explicit hold statement.
- **Hold statement** = `Not for merge`/`Not for merging`, `Do not merge` or `Don't merge` (then end of line, punctuation, or `until`/`before`/`pending`/`yet`/`now`/`this`/`it`/`them`/`without`/`into`/`to`/`if`/`after`/`while`/`unless`/`because`/`for`) or `Hold`/`On hold` (then end of line, `:` `.` `!`, a spaced `-`, or `until`/`off`/`pending`/`merging`), or either followed by `this`/`the PR`/`merge` where the sentence ends or says until when, at the *start* of a line, a table cell (a bare `Hold` cell is a header), a sentence (after `.` `!` `?`) or after a `[tag]`; in the title also after `[` or `(` (a `fix(x):` scope is not one) or, for a title ending in the merge words, after `:` or a dash. Ignored before the words: list marker, checkbox, heading `#`, `[`, `(`, emphasis, a warning sign, `please`, `WIP`/`Draft`, `Note:`/`Important:`/`Status:` (`**Hold:** ...`, `Please do not merge until Friday`, `feat: x (do not merge)`).
- **Never a hold**: fenced code, inline code, `>` quotes and HTML comments, and prose that merely mentions the words ("on hold" in passing, "Hold on, ...", "Do not merge conflicts by hand", a PR that describes this gate). In a description of the gate, quote the words or keep them inside a sentence.
- **Exit codes**: `31` held (reason on stderr), `32` the PR cannot be read (fail closed, never read as "no hold"), `2` usage. `merge.sh` passes `31`/`32` on and calls `gh pr merge` for neither.
- **Lifting a hold is the owner's act**: remove the label, mark the PR ready, or delete the line. A job never edits a PR to lift one, and offers no bypass.
- **Order**: put the hold on *before* arming `merge.sh --auto`; GitHub merges an armed PR on its own and does not re-read the text.

### 1.5. Status=Review + PR ref (best-effort)

`/pr address` may be invoked independently of `/drive` (e.g., reviewing an already-open PR). To make the Project board show the PR is in human-reviewable state, sync it up front:

One call does it (`pr-sync.sh`): correlates via the gate's `task_id` (from `_session/pr_task_id.sh`: branch name, PR body `Task:` link, commit-message scan), sets Project Status = Review, appends the PR ref to the task's Project item title (`set-pr-ref.sh`, idempotent), and prints the clone-locality note (`_taskid/in-this-repo.sh`):

```bash
bash <skills-root>/address-pr/scripts/pr-sync.sh <number> "$(jq -r .task_id <<<"$GATE")"
```

Every step is best-effort: failures log to stderr and the script exits 0. If `task_id` is empty (untracked branch, no body Task: link, no T-id in commits), skip the Project writes — the file-driven mirror workflow will reconcile state on the next push.

**Clone-locality note (informational only):** `pr-sync.sh` runs the `in-this-repo.sh` guard for visibility.

- Unlike `/drive`, here a non-zero result is **expected and fine**: cross-repo `/pr address` runs in the *target* clone (e.g. hub=hub-repo, target=ccxp-skills) where the task file is *not* present by design. So this is **warn-only/informational** in `/pr address` — never refuse, and ignore `DRIVE_STRICT_CLONE` here.
- Its only purpose is to surface the rare case where you expected a same-repo PR but are standing in the wrong clone.
- `/pr address` reads ownership (§1.6) and, on a `free` verdict, claims the task itself (see §1.6's `free` handling) — this note is about the *clone-locality* guard specifically, which stays informational-only here; the guard's harder, refusing teeth are in `/drive` and `/task queue`.

**Self-isolation (standalone only).** When this run must check out or edit the PR branch (a fix, a rebase), do it in a worktree, not the ambient clone: `bash <skills-root>/_worktree/self-isolate.sh isolated` exit 0 means already isolated, so work in place; exit 1 means `WORK=$(bash <skills-root>/_worktree/self-isolate.sh acquire <pr-number> pr)`, then inside it `git fetch origin <headRefName> && git checkout --detach origin/<headRefName>` (detached: the branch is often checked out in the ambient clone) and push with `git push origin HEAD:<headRefName>`; `release "$WORK"` on exit (a `ws_release: kept <path>: <why>` line means the worktree holds unpushed work: put it in the report, never remove it another way). A run that is a step of `/drive` (or `/autopilot`) never acquires: the caller owns the checkout. Review-only or merge-only runs need no checkout.

`/pr address` owns the `Review` transition (not `/drive` Phase 3) because `/drive` hands off to address-pr the moment the PR opens, and the entire multi-iteration PR loop (CI fixes, review back-and-forth, force-pushes, merge gate) belongs in the Review stage. Owning it here means re-invoking `/pr address` from another session correctly re-asserts `Review` on every entry.

### 1.6. PR ownership — DERIVED from the task claim (authoritative anti-steal)

- The §1.5 Project-board writes (Status mirror + PR ref) are **soft visualization** (task-keyed, best-effort) — they are NOT a lock.
- Two CC sessions (e.g. an interactive session and the `/ccxp` cron) can otherwise drive the same PR concurrently because the PR lives on GitHub, reachable from every clone, and "one-session-per-clone" only protects working trees.
- That is how a PR got merged by the cron while a human was still (silently) waiting on a labrun.

(The §1.3 authorship gate must already have passed — §1.6 applies only to PRs that are ours.)

- **PR ownership is NOT tracked separately on the PR.** There is no `cc-owned` label or marker comment.
- A PR is owned by whoever owns the **task it implements** — that task's `claimed_by: cc1-<machine-id>:<path-hash>` on `main`, which is durable, GitHub-persisted, and atomically arbitrated by the merge (the same (machine, clone) agent identity, and the release-on-pickup "≤1 task at a time", that `task_claim.sh` already enforces).
- The old per-PR marker stranded green PRs under dead sessions (#1361/#1326/#1386/#1524) and leaned on a verified-dead liveness probe that isn't feasible on stable signals.
- Deriving ownership from the task makes that whole failure class vanish: a dead agent's claim self-clears when its clone next picks up work (release-on-pickup), or via the reclaim sweep for a foreign dead clone.

The gate (§1) already resolved the owner via `_session/task_claim.sh pr-owner <number>`; its verdicts mean:

- **`mine`** — this clone holds the task claim (the normal `/drive` path: it claimed the task before opening the PR). Proceed.
- **`free`** — the task exists **on `main`** but is unclaimed (the gate has already admitted the narrow `free` shapes of §1.4: a claim-only PR, a PR carrying its own claim, a parked docs-only PR). **Claim it before doing anything else** — see below. Don't just "proceed"; a PR can sit open against an unclaimed task for weeks, during which the Project board reads `Open`/unclaimed even while a PR against it exists, and a peer session could pick the same task for duplicate work.
- **`new`** — the task file does **not exist on `main` yet**: this very PR introduces it (the `/task queue` pattern — `queue.md` + the new task file committed together) and it's unclaimed. Distinct from `free` because the claim mechanics differ — see its own procedure below.
- **`untracked`** — the PR maps to no task (`fix/*` branch, no `Task:` link). No cross-session task to coordinate on; proceed.
- **`owned:<agent>`** — a *different* (machine, clone) agent holds the task. Defer; do not drive or merge.
- **`unknown`** — the task file couldn't be resolved (network / not found). Fail-safe: defer, never a silent merge.
  - A stale branch-name-vs-body-Task:-link mismatch can also surface as `unknown` on a rescoped PR; that is a tooling bug to fix separately, not license to bypass the fail-safe. If you have manually confirmed the real current task from the PR body and claimed *that* task, you may proceed — but say so explicitly and file or link the tooling bug if not already tracked.

**`free` → claim now, same mechanism as `/drive` Phase 1's Claim PR** (this is the one case where `/pr address` *does* acquire, not just read):

1. `$TASK_ID` is already resolved from §1.5. From `main`: `bash <skills-root>/drive/scripts/claim-pr.sh <id>` (branches `t<id>-claim`, `release-others`, `acquire`, status-preserve, commit).
2. The script already committed (pure frontmatter change — status + `claimed_by`); push, `gh pr create`, and drive *that* claim PR through this same `/pr address` loop to merge (§2.d reads it `proven`: no review agent).
3. **Conflict on the `claimed_by:` line = you lost the race** — another session claimed the task in the same window. `git checkout main && git pull && git remote prune origin`, re-run `task_claim.sh pr-owner <number>`; it should now read `owned:<other>` — defer per that case.
4. Once the claim PR merges, `git checkout main && git pull && git remote prune origin`, run `bash <skills-root>/_session/task_claim.sh verify-landed <id> [--repo <hub-owner/repo>]` (bare `acquire` is local-only; branch on the stdout token: only `landed` proceeds), then continue to §2 on the *original* PR you were addressing.

**Status-preserve (both `free` and `new`)** is built into `claim-pr.sh`: `task_claim.sh acquire` hard-sets `status: In Progress`, so the script captures the status first and writes it back when it was neither `Open` nor `In Progress` (e.g. `Design` just recorded by `/iterate`), plus a best-effort `status.sh` board mirror.

- The frontmatter edit is what merges to `main` in the claim commit; `status.sh` alone would not be enough.
- This is the stronger form of `/ipm` step 3.4's `acquire` then `status.sh <id> Design`.

**`new` → claim directly on the PR's own branch** — unlike `free`, there is **no separate claim-branch/merge round-trip**, because `free`'s procedure above can't work here: `task_claim.sh acquire`'s file lookup (`_tc_find_file`) is a **local filesystem glob**, and a fresh branch cut off `main` does not have a file that exists only on this PR's own (not-yet-merged) branch. Instead:

1. `git fetch && git checkout <the PR's headRefName>` — the **existing** PR branch, not a new one, so the just-added task file is present in the local working tree.
2. `bash <skills-root>/drive/scripts/claim-pr.sh <id> --no-branch` (release-others, acquire, status-preserve, commit) — now succeeds, since the file is right there on this checked-out branch.
3. Push — lands as one more commit on the **same** PR; no separate claim PR.
4. **Push rejected (non-fast-forward) = you lost the race** — mirrors `free`'s step 3 above: another session saw `new` on this same PR and pushed its own claim commit first. Do **not** force-push. `git fetch && git checkout <branch>` again (picks up their commit) and re-run `task_claim.sh pr-owner <number>` — it re-resolves via the same head-ref path against the *new* head SHA, reads their now-stamped `claimed_by`, and reports `owned:<other>`. Defer per that case.
5. Otherwise, continue driving this PR through the rest of this loop (§2 onward) as normal — one PR, one push, done.

**No heartbeat / release for the `mine`/`owned` cases.** Ownership is already established when the task was claimed; `/pr address` only *reads* it there. There is no TTL marker to heartbeat, and nothing to release at merge — the task claim is released at task close (`/drive` Phase 7 / the journal-move PR, via `task_claim.sh release`).

- **Cross-repo ownership resolution.** For a cross-repo task (hub repo holds the task file + claim, e.g. `hub-repo`; target repo holds the PR, e.g. `ccxp-skills`/`example-website.com`), the claim is written from the **hub** clone (`/drive` Phase 1) but `/pr address`'s cross-repo mode runs from the ephemeral **target** clone (Phase 1.5: `/tmp/<task-id>-<slug>-target`) — a different path on the same host.
- `_tc_claimant_id`'s exact identity match can never call that "mine" on its own, which without this recognition made every cross-repo PR fall through to `owned:<hub-clone>` (from the target clone) or `untracked`/wrong-PR (from the hub clone, since `gh pr view <n>` resolves against `$PWD`'s origin).

`_tc_pr_owner` closes this gap with `_tc_is_own_cross_repo_clone`, a pure check consulted only when `_tc_decide` itself said `other`:

- **Host must match** — a genuinely foreign host is never "mine", cross-repo or not.
- **The current clone's path must be *this task's* ephemeral target directory** — `basename` matches `<task-id>-*-target`, the exact naming convention Phase 1.5 creates for *this* task. A same-host clone working a *different* task (even one that also looks like an ephemeral target clone), or any path that isn't that naming convention, still falls through to `owned:`/defer.

- Net effect: a session driving its own cross-repo PR from the target clone now reads `mine` (proceed), while every foreign-host, foreign-task, or non-ephemeral same-host case is unchanged — the anti-steal guarantee above holds exactly as before.
- This does **not** address the secondary hub-clone-side symptom (`gh pr view <n>` resolving the wrong repo's PR # when invoked from the hub clone) — cross-repo `/pr address` is already documented (§1.5 cwd-discipline note) to always run from `$TARGET`, so that path isn't exercised here.

### 2. Loop until hard gate passes

- **cwd discipline (cross-repo mode)**: If `/pr address` is invoked on a PR that lives in a different repo than the maintainer's hub clone (typical for cross-repo /drive dispatches: hub=hub-repo, target=ccxp-skills / example-website.com / build-pipeline-repo), `cd` into the target repo's clone before any `git` / `gh pr` invocation, and verify `pwd` literally matches that path.
- `pre-merge-check.sh` reads files from cwd; the wrong cwd means the wrong file gets validated. Same gotcha class as `/drive` Phase 3 and `/pr land` Step 4 — see those for the full discussion.

**Each iteration:**

#### a. Hard gate (FIRST step, every iteration)

(No ownership heartbeat — PR ownership is the durable task claim on `main`, §1.6, not a TTL marker to keep alive.)

- **Pre-gate verification (before the pre-merge check):** `pre-merge-check.sh` is a green-light script — it checks CI, review-comment resolution, and test-plan boxes, but does not challenge unstated assumptions. Before relying on its verdict, **invoke `/check done`** in `pr-loop` mode on the current PR state.
- Gaps it catches that the script can't: test-plan items mechanically checked but never exercised; a pipeline that "passed" by skipping the failing job; commit/PR-body claims that drift from the actual diff; workflow-file changes that need *post*-merge dispatch, not pre-merge.

This fires **every iteration** of the §2 loop, not just the first — each push reset re-introduces stale-assumption risk. If verification surfaces a gap, fix it (commit + push triggers a fresh iteration) and re-run §2.a from the top. For docs-only PRs (same change-kind heuristic as `/drive` Phase 3.0), verification scope is lighter (links, frontmatter, render) but still gated.

**Doc-consistency check (alongside verification):** run the doc-freshness helper so a behaviour / structure / setup change doesn't merge with stale docs (especially `README`-like docs):

```bash
bash <skills-root>/_docs/doc-impact.sh "origin/${base_ref:-main}"   # base_ref = the PR's base branch
```

- **Secret-handling check (recommended):** run `/check secrets` on the PR diff; advisory, masked findings only.
- If it flags docs the PR didn't touch, the change isn't done: push a commit updating them (a fresh §2 iteration), or — interactively — record an explicit "reviewed, no change needed".
- **Unattended (ccxp loop):** do not block the merge — proceed, but file a follow-up doc-conformance task (`bash <skills-root>/_taskid/new.sh --check ./dev`, its queue row added by `bash <skills-root>/_queue/queue-op.sh stage <id>` in the same commit) for the unaddressed flags so drift is tracked, not lost.
- It's a **follow-up**, so stamp its `scheduled:` into the **next** iteration after writing the file: `bash <skills-root>/_ipm/stamp-scheduled.sh dev/TODO/<id>-<slug>.md next` (token-free; update-forward-only). Docs-only PRs are exempt (the change *is* the docs). Same change-kind heuristic as the verification step above.

- **Review threads (before the pre-merge check).** A ruleset with `required_review_thread_resolution` makes every unresolved thread merge-blocking, yet `gh pr merge` only says "the base branch policy prohibits the merge" (`reviewDecision` stays empty). Check them first:

  ```bash
  bash <skills-root>/address-pr/scripts/review-threads.sh list <number>      # TSV of unresolved threads; exit 0 = none
  ```

  - For each bot-opened row apply step d's discipline: fix the code, then `review-threads.sh reply <number> <thread-id> --fixed <sha>` (the sha must be a commit of this PR touching the thread's file; the marker must be the last comment in the thread), or push back with `reply ... --pushback <file>` giving the specific constraint, never a style preference.
  - Then `bash <skills-root>/address-pr/scripts/review-threads.sh resolve <number>`: it resolves only bot-opened threads carrying one of those markers (pushback resolutions capped at 5 per run) and prints what remains. Never resolve a thread without fixing it or arguing it.
  - Exit `10` (bot-opened threads remain, including ones the token cannot resolve) counts as `BLOCKED`: loop under the §2.f valve, and stop and report once the valve trips. Exit `11` (only human-opened threads remain): stop and report to the owner, do not loop. Exit `3`: gh failure, stop. Contract and tests: `tests/address_pr_review_threads.bats`.

- Then run the pre-merge check script. It is the single source of truth for CI, test plan, and pipeline verification. What it cannot read blocks: run it again, never merge around it.
- (Repos without the script — e.g. ccxp-skills — fall back to the manual gate: CI, mergeability, test-plan boxes.) The script reads review threads only; the review of §2.d is checked by `merge.sh`.

```bash
bash <skills-root>/address-pr/scripts/pre-merge-check.sh <number>
```

For a `support` task also run `bash <skills-root>/_support/gate-pr.sh <number>` (same-commit regression test; no-op for other PRs; see [`_support/README.md`](../../_support/README.md)); a non-zero exit blocks the merge like `❌ BLOCKED`. For a trusted `app/` author prefix it with `SESSION_PR_TASK_ID_NO_COMMITS=1`.

- If it outputs `✅ ALL CHECKS PASSED`: also check mergeability (`gh pr view <number> --json mergeable`). If CONFLICTING → rebase in step b. If MERGEABLE → go to step d; **the loop ends only when the gate passes and §2.d's review rule holds**.
- If it outputs `❌ BLOCKED`: **read the failures and fix them in steps b-e below, then loop back to step a.**
- **NEVER skip the hard gate. NEVER declare ready without it passing.**
- **A non-zero exit from `pre-merge-check.sh` (or `_support/gate-pr.sh`) means STOP: no merge in the same command, no retry-by-merging.** `merge.sh` enforces this at the merge step.

#### b. Rebase if needed

A trusted-author PR (§1.4) is never rebased or fixed from here: where steps a to d say to commit or push, stop with `NEEDS INPUT` naming the PR.

Check mergeability (the default branch may have advanced since last iteration):

```bash
gh pr view <number> --json mergeable --jq '.mergeable'
```

- If `UNKNOWN`: retry after 10 seconds
- If `CONFLICTING` (`mergeStateStatus` DIRTY, `wait-pr.sh` exit `14`): check out the PR branch in a clean clone and run `bash <skills-root>/address-pr/scripts/rebase-pr.sh <baseRefName>` (from `gh pr view <number> --json baseRefName`: a PR is rebased onto its own base, not always `main`; a conflict confined to `dev/TODO/queue.md` is resolved mechanically, both sides and the order kept). Then `fresh-base.sh check --base <baseRefName>`, re-run tests, `git push --force-with-lease`, and wait again. Exit `20` (`conflict-other: <files>`) or `3`: stop and return `NEEDS INPUT` naming the files; never resolve anything but queue bookkeeping by guess.
- If `MERGEABLE`: continue

#### c. Fix CI failures

```bash
gh pr checks <number>
```

- If any check is `fail`: read the failure logs, fix the code, commit, push.
- If checks are `pending`: wait with `wait-pr.sh` (below), never by ending the turn.
- If all checks `pass` (or no checks for docs-only PRs): continue. A repo whose pipeline has an `all-tests` job needs that check to have passed: with none, the test workflow never started, and the gate blocks.

**Waiting is bounded and ends in an action, never in silence.** Run `bash <skills-root>/address-pr/scripts/wait-pr.sh <number>` in the foreground (read-only; `WAIT_PR_TRIES` x `WAIT_PR_INTERVAL`, default 15 x 10 s, so one call stays under a tool timeout). It polls, then re-reads the PR and exits with one outcome; act on it in the same turn:

| Exit | stdout | Do now |
|---|---|---|
| `0` | `merged` | §3.4 |
| `10` | `green-not-merged` | run `merge.sh` (step e/§3.3 gates still apply) |
| `11` | `still-pending` | call `wait-pr.sh` again |
| `12` | `closed` | stop and report |
| `13` | `checks-failed` | fix (this step), push, wait again |
| `14` | `conflict` | step b rebase, push, wait again |
| `15` | `blocked-approval` | `review-threads.sh list`, step d approval gate; if still missing, `NEEDS INPUT` |
| `16` | `behind` | step b rebase, push, wait again |
| `17` | `budget-exhausted` | stop: `NEEDS INPUT` / `STUCK` with the last outcome |
| `4` | (stderr) | gh unreadable: retry once, then stop |

- The total budget needs nothing from you: `wait-pr.sh` stores it per PR head (default 3600 s, `WAIT_PR_BUDGET=<seconds>` on the call to change it), so repeated calls end in `17`. Never rely on an exported `WAIT_PR_DEADLINE`: it is gone in the next tool call.
- **Never end a turn "waiting for a notification"** from a background watcher (Monitor, `run_in_background` poll). A watcher may be used for speed, but its timeout, exit or lost notification must not be the only thing that wakes you: before you end a turn, run `wait-pr.sh` once and act on its exit.

#### d. Address Claude Code review

- No external bot.
- The reviewer is a **fresh, independent Claude agent** dispatched via the `Agent` tool — it has no memory of why this change was made, which is the property that made Copilot's review useful in the first place (a second pair of eyes, not the same author grading their own work).
- This also drops the org-tier dependency (Copilot Enterprise / Code Review add-on) entirely — every repo gets the same review mechanism regardless of GitHub plan.

- **The review rule:** a PR merges only with our independent review of its head commit and no finding of it open, or with a `proven` head (below). A push makes a new head, which needs a new review. `merge.sh` refuses anything else; `--auto` pins only the arming, so run `gh pr merge <NUMBER> --disable-auto` before any push to an armed PR.
- State lives on the PR itself, not in local files — re-invoking `/pr address` from a different clone or session must re-derive the same state, not restart blind (same durability rule as §1.5/§1.6).
- Keyed to the **head SHA the review actually covered**, not a timestamp — a push landing between the diff fetch and the comment post would date-order *after* the comment despite never having been reviewed.

```bash
bash <skills-root>/address-pr/scripts/review-state.sh <NUMBER> --verdict   # -> "clean <head-sha>" | "findings <head-sha>" | "needs-review <head-sha>" | "proven <head-sha>"
```

It reads our own latest `**Claude Code review:**` comment, takes the `(sha: …)` from its header line, and compares it with the PR's current head (exit 3 = gh failed: stop, never read as `reviewed`). Keep the printed sha as `HEAD_SHA`.

- `clean <sha>`: this exact commit is reviewed and nothing is open — go to the approval gate below (LGTM check), then step e.
- `needs-review <sha>`: dispatch a fresh review (steps 1-3 below).
- `proven <sha>`: the diff shows this head only claims or releases one task (`claim-takeover.sh --proof`; `CCXP_CLAIM_PROOF=0` turns it off). Start no review agent. The approval gate below takes it as a clean bill. Merge with `merge.sh <NUMBER> --match-head <sha>`, never `--auto`; say `merged on a proof, no review` in the report.
  - `merge.sh` refuses it until a check of that head has succeeded and none is unfinished: wait (`wait-pr.sh`) and run it again. A head that still has no check gets the usual review.
- `findings <sha>`: a review of this commit has open findings, also one from an earlier run: answer them first (below), never skip to the merge on them. Trusted-author PR (§1.4): `NEEDS INPUT`.

1. **Diff the PR**, scoped to the actual changed files:

   ```bash
   gh pr diff <NUMBER>
   ```

2. **Dispatch an independent review agent** via the `Agent` tool (`subagent_type: code-improvement-scanner`, or `general-purpose` if the diff is a workflow/config change outside that agent's usual scope). Give it the diff (or point it at the branch/files — its own choice how to read them) and an explicit review brief: find real bugs, correctness issues, security issues, and quality problems; if the diff is correct and complete, say so plainly (a clean bill) rather than manufacturing nitpicks. **Do not tell it what the implementation was trying to achieve beyond the PR's own title/description** — that context gap is what makes the review independent.

   - **The brief must state the agent is read-only**, whatever `subagent_type` it gets: "READ-ONLY. Do not edit, write, commit, push, comment on or otherwise change anything (files, branches, the PR); read and report only." `general-purpose` carries `Tools: *` (`Bash`/`Edit`/`Write`/`gh`), so the restriction has to be an explicit instruction, never implied by "it's a reviewer" (a reviewer once pushed a fix commit to the PR branch unasked).
   - **Backstop:** record the head SHA and commit count (`gh pr view <NUMBER> --json headRefOid,commits`) before dispatch and compare after it returns. A moved head or extra commit is an unexpected write: stop, treat the review as void, inspect the commit, and revert it (or have the owner decide) before continuing.
3. **Post the agent's report as a PR comment** from a file: write the report to `$REVIEW_REPORT_FILE` (never splice the agent's freeform text into a shell argument — it routinely contains `$`, backticks or code snippets), then:

   ```bash
   bash <skills-root>/address-pr/scripts/post-review.sh <NUMBER> "$HEAD_SHA" "$REVIEW_REPORT_FILE"   # add --dry-run to preview
   # add --clean when the report is a clean bill (merge.sh requires that mark)
   ```

   It posts `**Claude Code review:** (sha: <HEAD_SHA>)` plus the report, so the audit trail lives on the PR. Nothing is posted on a non-zero exit: `2` empty/unreadable report, `3` stale (the head moved since `HEAD_SHA`; re-run `review-state.sh` and review the new head), `4` gh failure.

- Findings you answer with a pushback instead of a code change are recorded by posting the report again with `--clean`, each finding followed by why it is wrong.
- If the report is a clean bill (no real findings): review is complete — set `CLEAN_BILL=1`, dispatch the approval gate below, then continue to step e.
- If the report describes real issues: **before responding**, invoke `superpowers:receiving-code-review`. It enforces: steelman the finding before deciding to push back; distinguish "wrong because I have context the reviewer lacked" from "wrong because I want to be done"; and when pushing back (not making a code change), post a follow-up PR comment with the specific design constraint or test that makes the finding incorrect — not "stylistic preference". Then address each per the skill's output: fix code (commit + push — the head SHA changes, so `review-state.sh` reports `needs-review` and a fresh review re-triggers next iteration), or post the pushback comment and move on. **Never silently drop a finding without a comment explaining why.** This targets the same "argue with the reviewer to feel productive" anti-pattern the Copilot-era wording warned about — the skill is still the brake, just aimed at a different reviewer.

- **Dispatch the approval gate (only after a clean bill, only when the repo has one).** A repo with a `pr-approve.yml` approval workflow (`.github/workflows/pr-approve.yml` on its default branch; check once per run, since a repo can gain it later) uses it to submit a real GitHub `APPROVE` review from a separate `merge-bot` GitHub App identity, pinned to the exact commit this step's review just covered.
  - **Why a bot:** branch protection with `required_approving_review_count: 1` blocks automation because a PR's author cannot approve their own PR. A separate bot identity can, so automation merges without a bypass list.
  - **Mechanical only:** the workflow never decides *whether* to approve; that judgment is entirely this step.
  - **Setup:** create a GitHub App with pull-request write access and install it on the repo; store its App ID and private key as repo secrets (or in 1Password for the local fallback); add a `workflow_dispatch` `pr-approve.yml` (inputs `pr_number`, `commit_sha`) that mints the App token and posts `APPROVE` at that commit.
- Repos without the workflow skip this block entirely; nothing else in `/pr address` depends on it.
- **Central approver (optional).** A repo whose merge-bot secrets live in another repo names it in `.github/pr-approver`:
  - Content: exactly one `owner/repo` slug (blank and `#` lines ignored), read from the default branch only.
  - Then `approve-dispatch.sh` checks `pr-approve.yml` on the approver and dispatches it there (`-R <approver> -f repo=<this repo's bare name> -f pr_number=… -f commit_sha=…`); the approver's workflow must accept the `repo` input. The poll still reads this PR's own reviews.
  - No file (404): nothing changes. Malformed or unreadable: exit `15`, nothing dispatched.

**LGTM supplement.** The PR author's `LGTM` comment is a second trigger for this same dispatch — it is *not* an approval itself (the bot's real `APPROVE` review is what satisfies `required_approving_review_count`, and branch protection still decides merge). It supplements the independent review, never replaces it:

- A review of `HEAD_SHA` must exist and **no finding may be unanswered** (each fixed, or pushed back with a comment; set `FINDINGS_OPEN=1` while any is, which blocks the LGTM path); the LGTM never skips the review or silences an open finding.
- `bash <skills-root>/address-pr/scripts/has-lgtm.sh <NUMBER> [--after <time of our latest pushback comment>]` decides: exit 0 prints the author. It counts only when the PR author is the gh user (never for a trusted author), and only that author's own, non-bot comment after the latest push whose first line is a bare `LGTM` (not `LGTM but`, `not LGTM`, quoted, or a `**Claude Code review:**` comment); any later author comment other than a clean LGTM (hold, wait, a second thought) revokes. Contract and tests: `tests/address_pr_has_lgtm.bats`.
- Only the author's LGTM triggers (other maintainers' do not); no ack comment is posted. Exit 1 or 2 means no LGTM — behave exactly as before.
- No `pr-approve.yml` in the repo: nothing is triggered; notify/wait as usual, and note "LGTM seen, no approval workflow" in the §3 report.

```bash
# --clean-bill: the review of HEAD_SHA was a clean bill (wins); --findings-open: a finding is still unanswered
FLAGS=(); [ "${CLEAN_BILL:-0}" = 1 ] && FLAGS+=(--clean-bill); [ "${FINDINGS_OPEN:-0}" = 1 ] && FLAGS+=(--findings-open)
[ -n "${PUSHBACK_AT:-}" ] && FLAGS+=(--after "$PUSHBACK_AT")
bash <skills-root>/address-pr/scripts/approve-dispatch.sh <NUMBER> "$HEAD_SHA" --auto "${FLAGS[@]}"   # add --dry-run to preview
```

`--auto` picks the trigger: a clean bill, else the author's LGTM (`has-lgtm.sh`, `--after` = our latest pushback comment), else exit `14` `no-trigger` (skip the gate, notify/wait as usual). `CLEAN_BILL` / `FINDINGS_OPEN` count only when exactly `1`.

`approve-dispatch.sh <NUMBER> <HEAD_SHA> (--auto [--clean-bill] [--findings-open] [--after <time>] | --clean-bill | --lgtm-by <login> [--findings-open]) [--dry-run]` encodes the dispatch: it runs `gh workflow run pr-approve.yml -f pr_number=… -f commit_sha=<HEAD_SHA>`, then polls the PR's own reviews (not the workflow run) for a genuine `APPROVED` review pinned to that exact commit.

The poll is bounded (`APPROVE_POLL_TRIES` x `APPROVE_POLL_INTERVAL`, default 12 x 10s) so a slow or failed dispatch never hangs the loop. One line on stdout, and the exit is the verdict; an exit not listed here, or empty output, is a stop:

- `0` `approved via workflow|fallback <sha>`: a real approval landed
- `10` `no-workflow`: no `pr-approve.yml` (the check cannot tell "absent" from a transient/auth failure: deliberately fail-safe, worst case a repo that should auto-approve is skipped and the merge stalls, never an approval that should not exist); nothing dispatched. Note "LGTM seen, no approval workflow" in the §3 report when it was an LGTM
- `11` `timeout`: dispatched but no approval landed and the fallback was unavailable or failed: warn and continue; the §2.a mergeability check is the backstop
- `15` `bad-approver`: `.github/pr-approver` exists but is not exactly one valid `owner/repo` slug, cannot be read (any error but 404), or this repo's name cannot be read: fail closed, nothing dispatched; fix the file. A central approver without `pr-approve.yml` is `10` `no-workflow`
- `14` `no-trigger`: only with `--auto`: no clean bill and no author LGTM; nothing dispatched, skip the gate
- `13` `dry-run`: only with `--dry-run`; nothing was changed, never an approval
- `12` `not-eligible`: `--lgtm-by` with `--findings-open` (an LGTM never silences an open finding); nothing dispatched
- `2` usage: no trigger flag, both flags, or a bad sha (fail closed)

The fallback (local-mint `_gh/gh-app-token.sh` + the same pinned `APPROVE`) runs only when `GH_APP_ID` and a private key are already in the environment; the token is never printed. Contract and tests: `tests/address_pr_approve_merge.bats`.

- Standard route: the dispatched `pr-approve.yml` (App secrets stay in GitHub). Local minting via `_gh/gh-app-token.sh` is a fallback only; no bypass list is ever used.
- Trust model: anyone who can dispatch workflows on the repo can obtain a bot approval for any PR and SHA; the approval means something only because this step dispatches after a clean independent review.
- Auto-merge is armed in §3.3 (`gh pr merge --auto`), only after the hard gate and step e pass, so GitHub cannot merge ahead of the test plan; it then fires once branch protection's required approval and checks pass. Where `--auto` is refused (no protection on the repo), §3.3 merges as before.

#### e. Verify test plan

- **Auto-record every out-of-band gate as a pre-merge item FIRST (Layer B — the single source of truth).** The moment you kick off any verification that is NOT a required GitHub check on the PR — a labrun, a `--ref <branch>` pipeline dispatch, an external/manual check — immediately write it into the PR body's `### Pre-merge` section as an unchecked item carrying the run URL, BEFORE you start waiting on it:

```bash
gh pr edit <number> --body "$(...append '- [ ] labrun green — <run-url>'...)"
```

- Tick the box only once that run is green.
- This is what makes the gate **cross-session**: `pre-merge-check.sh` §3 (and the ccxp-skills manual fallback) already block merge on any unchecked pre-merge item, so the instant the gate is on the PR, *every* session — including the `/ccxp` cron — is blocked until it's satisfied.
- A PR merged out from under a human precisely because its labrun gate lived only in session-private context and never on the PR. If it's a gate, it goes on the PR.

Then check the PR body for unchecked pre-merge items (`- [ ]`):

1. For each unchecked item:
   - **If it requires a pipeline run**: trigger it on the branch using `--ref <branch>`.
   - If verifiable: run the verification, check the box via `gh pr edit`
   - If not verifiable (manual/external): stop and report to the user — the hard gate will block until it's resolved.
2. **CRITICAL: Never declare a pre-merge item as "needs merge first"** unless the workflow literally doesn't exist on main yet.

**Post-merge items**: Do NOT verify before merge. List them in the report.

- **Never declare a PR ready with unchecked test-plan items.** Every verifiable `- [ ]` must actually be checked off (not just left for the maintainer to trust) before reporting the PR ready to merge — an item that "needs a workflow run" means trigger it and wait, not skip it.
- If an item genuinely can't be verified pre-merge, say so explicitly in the report rather than silently treating unchecked as checked.

**PR titles need a descriptive slug, not just the bare task ID.** `fix(rc-confirm-promote): stop gh workflow run's stdout leaking into run_id (T20260727-252437)` — never a title that's only `T20260727-252437`. A bare ID gives a reviewer no context without looking up the task file; this applies to claim PRs and journal-move PRs too, not just the main implementation PR.

#### f. Safety valve

- After **5 full iterations**, stop and ask the user.
- If a fix introduces new failures, stop and report.

### 3. Notify and report

When the hard gate passes (pre-merge-check.sh outputs ALL CHECKS PASSED):

1. Send Slack notification. `slack-text.sh` renders the text (it sends nothing); pass the number of test-plan items needing manual verification, if any, then hand the line to `/slack send`:

   ```bash
   bash <skills-root>/address-pr/scripts/slack-text.sh <number> <url> [--unverified <N>]
   ```

   Verified: `PR #<number> is ready to merge — CI green, Claude Code review addressed, test plan verified. <url>`; with `--unverified N`: `… Claude Code review addressed. N test plan items need manual verification. <url>`.

2. Report to the user:
   - PR number and URL
   - CI status (all checks)
   - Number of review iterations completed
   - Number of comments addressed
   - Test plan status (all checked / N items need manual verification)
   - Current branch

3. **Before arming the merge, run `review-threads.sh list <number>`** (with `--auto` GitHub waits silently, so a thread-blocked merge would otherwise stall without a stated cause); re-run it whenever a merge is refused with "base branch policy prohibits" or has not landed after `wait-merged.sh`, to tell unresolved threads apart from a missing approval. Then **follow the merge policy in `dev/guidelines.md`** — tiered merge, pipeline verification on branch, main must always be green. Merge ONLY through `bash <skills-root>/address-pr/scripts/merge.sh <number> [--auto] [--match-head <sha>] [--force-claim=<holder>]` (the last only for a forced claim PR, §1.7: it is handed to the gate this script re-runs). A trusted-author, claim takeover or narrow-admit PR (§1.4: `claim-only`, `claim-in-pr`, `parked-docs-only`, `close-dead-clone`) merges with `merge.sh <number> --match-head <reviewed HEAD_SHA>`, never `--auto`: it re-runs the entry gate at that sha, and for a trusted author also needs at least one successful check. The head branch of a trusted-author PR is never deleted by us, and where the repo auto-deletes merged branches an unprotected one stops the merge (`NEEDS INPUT`); our own is deleted unless `keep-branch.sh` keeps it (default, protected, release-named or unreadable), and a kept head that the repo would auto-delete stops the merge with `NEEDS INPUT`. Never delete a kept head branch by hand or in clean-up. The script first runs `hold-gate.sh` (§1.8: exit `31` on hold, `32` unreadable, no merge), then re-runs `pre-merge-check.sh` and `_support/gate-pr.sh` and exits `30` without calling `gh pr merge` when the gate fails (a non-zero gate is a hard stop: never chain a bare `gh pr merge` after the check with `;` or `||`; repos like ccxp-skills have no branch protection, so GitHub enforces nothing). Use `merge.sh <number> --auto` (runs `pr merge --auto --rebase --delete-branch` after the gate; `--delete-branch` only for an ordinary branch of ours) when a bot approval landed in step d (falling back to plain `merge.sh <number>` if `--auto` is refused); `--auto` returns before the merge happens, so run `bash <skills-root>/address-pr/scripts/wait-merged.sh <number>` (read-only poll, `WAIT_MERGED_TRIES` x `WAIT_MERGED_INTERVAL`, default 30 x 10s) and continue to step 4 and any branch cleanup only on exit `0` (`merged`); `12` closed unmerged, `4` state unreadable: stop and report, never assume merged. On `11` (still open) do **not** end the turn: run `wait-pr.sh <number>` and act on its exit per the §2.c table (`14` DIRTY means rebase, `13` failed check means fix, `15` missing approval means the step d gate or `NEEDS INPUT`, `10` means merge now). Or plain `merge.sh <number>` for the auto-merge tier, or notify for wait-for-approval tier.

4. **Status=Done** (after merge succeeds; skip this step for `admitted: claim-takeover`, whose task was only just taken over):

   ```bash
   if [ -n "$TASK_ID" ]; then
     bash <skills-root>/_session/status.sh "$TASK_ID" Done
   fi
   ```

   Set Project Status=Done (intentional double-coverage with `/drive` Phase 7 — catches the merge-via-UI path where /drive never sees the close). Best-effort and idempotent; a no-op if `/drive` already wrote it.

   - **No PR-ownership release step.** Ownership is the task claim, not a per-PR marker — there is nothing to remove from the PR. The task claim is released at task close: `/drive` Phase 7 (the journal-move PR runs `task_claim.sh release <task-id> <final-status>`).
   - On an early exit (safety valve §2.f, deferring in §1.6, or handing back to the user) there is likewise nothing to release — you never wrote PR-side ownership, so you can't strand it.

5. **Sync the session's clone** (after merge succeeds, run from the clone that holds the PR):

   ```bash
   bash <skills-root>/repo/scripts/session-sync.sh merged
   ```

   It fast-forwards the session's own clone (or active repo) only when that is the repo just merged, under `/repo sync`'s rules; a job's clone or worktree is never touched. Put its line, if any, in the report. Silent with `CCXP_AUTO_SYNC=0`.

## Important Notes

- **Concurrency safety.** Follow `dev/guidelines.md` — read-only operations may run in parallel, but side-effecting operations (checkout, stash, edit, commit, push) must run sequentially. Finish all mutations for one branch before switching to another.
- **Gate before every push** of this loop (a fix, a rebase): `bash <skills-root>/gcpr/scripts/gcpr-prep.sh prepush --base <baseRefName>` after the commit; any non-zero exit means no push.
- **Every push resets the loop** — including `--amend` + `--force-with-lease`. After ANY push, wait for both CI and a fresh Claude Code review before declaring clean. Never skip re-review after a force-push.
- **Never sneak changes into an approved PR.** If you push new commits or amend after the PR was approved, the approval is stale. Do NOT merge — the new changes need fresh review. Create a new PR if the scope changed, or request re-review. This applies even if the new changes don't touch manifests or docs.
- **One PR = one scope.** Don't pile unrelated fixes onto an existing PR branch. If you discover something to fix while working on a PR, create a separate branch/PR for it.
- Between iterations, wait 60 seconds for CI to run
- When fixing code, run tests locally (`bats tests/`) before pushing to avoid ping-pong failures
- Use the same commit message conventions as `/pr land` (conventional commits, Co-Authored-By trailer)
- If a review finding is debatable (style preference, not a bug), reply with justification in a PR comment — don't change code unnecessarily
- Callers and docs outside the diff that name what changed: when `python3 <skills-root>/agent-pairing/scripts/scout.py on` exits 0, get them as a reading list first (`scout.py run`, [`local-lane.md`](../../agent-pairing/local-lane.md) "Reading list"); the diff and the lines to fix are read by you.
- Always read the full review report before fixing — some findings are wrong or don't apply; the reviewing agent has no memory of why the change was made, so it can misjudge intent
