# Design: `/customer-support run <issue-ref>`

Design for the orchestrator subcommand (T20261020-131330, design deliverable T20261211-267410).
Sanitized: no real customer or issue names.
Status of facts: anchors below are *verified* against `main` unless marked *assumed*.

## TLDR

- **Type**: feature (design only; no code in this doc's PR).
- **Problem**: `/customer-support` is a passive label mirror; an engineer chains triage, start, drive, evidence, deliver by hand.
- **Solution**: one new subcommand `run` that is a stateless loop (observe, plan, execute or stop); the 13 existing verbs stay standalone and every label write still goes through `transition.sh`.
- **Boundary**: v1 stops at `delivered`; no ETA or stall comments, no `request-confirm`, never `accept`, so it does not depend on the open owner questions Q1, Q2, Q6, Q11 of T20261211-147747.

## Problem

- Each verb moves one step (`customer-support/SKILL.md:4` lists 13 verbs in `argument-hint`); `transition.sh` is the only label writer and is 220 lines (`customer-support/scripts/transition.sh`).
- Nothing calls `/drive`, builds, evidence or delivery in sequence; the engineer does it by hand per issue.
- Note: `triage --task` posts a tracking comment with the internal task id and title. T20261028-392844 treated that as a leak; owner decision d99 reversed it (support repo is internal-only), see T20261211-734931.
- Regression the design must keep closed: a premature `delivered` without evidence (a prior premature-delivery incident), guarded by `deliver_gate.sh`.

## Context

- Gates exist and stay unchanged: `customer-support/scripts/deliver_gate.sh` (69 lines, evidence), `accept_gate.sh` (44 lines, identity); `transition.sh:38-41` sources both before any label write.
- Evidence tooling: `links.sh` (180 lines) and the hub script `partner-download-url.sh` (*assumed* in the hub clone, same ephemeral-clone pattern as `links.sh`).
- Intake and driving reuse existing skills: `/to-task` (dedup key `source-url:`), `/claim`, `/drive`.
- Tests live in `tests/customer_support_*.bats` (10 files); new tests follow that pattern with mocked `gh`.

## Solution

### Shape

- `run <issue-ref> [--plan] [--until <step>]` is a stateless loop; state is derived from durable facts, never held by `run`:
  - lifecycle position = the single `status:*` label.
  - backing task = `source-url:` frontmatter (dedup key).
  - work progress = task status, claim, PRs on the task branch.
  - draft approval = a private draft file plus a `.sha256` sidecar.
  - delivery done = the `delivered` label AND a bot comment with hidden marker `<!-- cs-delivered -->`.
- Steps: intake (`/to-task`), triage (posts the tracking comment), claim + `start`, `/drive T<id>`, evidence (`links`, else `partner-download-url.sh`, HTTP-verify each URL), draft the customer reply to a private file, STOP for approval, post the approved text and `deliver`, stop at `delivered`.
- Every step checks "already done?" and skips, so re-entry resumes at the current label; `blocked` and `needs-upstream` report and exit.

### Home and files

- New row in `SKILL.md` plus a pointer; orchestration prose in `customer-support/run.md`; deterministic planner `customer-support/scripts/run_plan.sh` (`NEXT=<step> REASON=...`, also serves `--plan`).
- `transition.sh triage` gains `--no-task-comment` (opt-out; `run` no longer passes it, d99) and `deliver` writes the `cs-delivered` marker.
- Helpers: `draft_reply.sh` (private draft, lint, approval hash) and an artifact-evidence helper (URL verification, bare-repo `cloudsmith cp` form, platform tag check).

### Alternatives rejected

- New skill (`/support-run`): rejected, duplicates the gate entrypoint and splits one lifecycle across two skills.
- Replace the 13 verbs with `run`: rejected, `audit`, `sweep` and `close-support-issue` depend on them standalone.
- Name it `drive`: rejected, collides with `/drive`, which `run` calls.
- Let `run` suppress the task-tracking comment: rejected (d99, T20261211-734931); the support repo is internal-only, so the team should see developer updates.
- Auto-create tasks without dedup: rejected, `source-url:` dedup prevents duplicate tasks on re-entry.
- Cron-style hourly ETA in `run`: deferred to epic phases P2/P3 (T20261012-949870, T20261012-383399); interactive sessions cannot create schedules.

### Consent checkpoints

- Hard gates each pause with a dry-run and need their own approval, scoped to (issue, action, resolved target), expiring with the session:
  - real build dispatch; tag create or push; promote or publish to a customer-visible repo (including entitlement-token creation); manifest or default-version change; posting customer text.
- Customer text is never posted directly: draft file, path shown, `NEEDS INPUT`; on resume post only if the file's sha256 equals the approved hash.
- Mechanical lint fails the step on task ids (`T\d{8}-\d{6}`), customer org or person names, internal repo names or paths, long tokens outside evidence download URLs; reuse the P2 renderer lint when it lands.

### Gate preservation

- Never automated, no flag overrides: `accept`, `reject`, close, `sweep --apply`; `run` never reads `SUPPORT_TEAM_LOGINS` nor passes `--actor`.
- No self-reported delivery (no `--force`); no direct `labels.sh apply/toggle`; all label writes via `transition.sh`.
- Bypass regression tests are part of the final sub-task: a static check that no `run` code path calls `labels.sh` directly, `accept` is unreachable, and the a prior premature-delivery incident timeline is blocked.

### Background-job contract

- `run` never blocks on a prompt; its last message is at most 10 lines: `OUTCOME: <step>`, issue state, then `DONE: awaiting support team` or `NEEDS INPUT: <one question>` plus the artifact path.
- NEEDS INPUT points: reply-draft approval, each hard-gate dry-run, missing credential (never prompt for a secret), ambiguous artifact, closed issue or PR URL.
- Resume means re-spawning `run <ref>`; a long build exits with `OUTCOME: waiting on run <id>` instead of sleeping.

### P2/P3 reconciliation

- v1 does not emit ETA or stall comments; P2 (reporter engine, dry-run) and P3 (live reporting, scheduled tick) keep their scope and engine.
- When P2 lands, `run` reuses its renderer and deny-list lint rather than rebuilding them; milestone posting by `run` stays out until the owner answers Q1, Q2, Q6, Q11.

### Edge cases the tests must cover

- Premature `delivered` without links (gate blocks; refuse if the artifact is outside the customer-visible repo); no SBOM so fall back to `partner-download-url.sh`; `cloudsmith cp` needs the bare repo name; customer clarification pending (`awaiting customer`); artifact platform tag differs from the issue; customer comment after delivery (report, do not close); non-support issue, PR URL or closed issue (change nothing); task already Done (resume from evidence); concurrent runs (`claim` plus label check).

## Test plan

- [ ] Unit: `run_plan.sh` fixtures for each label and a premature-deliver timeline (sub-task T20261211-242009).
- [ ] Unit: draft lint and hash check, evidence helper with mocked curl (T20261211-367967, T20261211-136729).
- [ ] Static: bypass regression tests, evals `tool_not_called` accept/close (T20261211-272094).
- [ ] Dry-run on a test issue, then one real run (owner-gated; stays with T20261020-131330).

## Done criteria

- [ ] The tracking task T20261211-267410 clears `design-score/scripts/score.sh` (>= 70); this doc is its deliverable.
- [ ] Every sub-task file links this doc: `dev/TODO/T20261211-*-customer-support-run-*.md` (grep for `customer-support-run-design.md`).
- [ ] Sanitized: `grep -n "synxdb-support#" dev/docs/customer-support-run-design.md` returns nothing.
