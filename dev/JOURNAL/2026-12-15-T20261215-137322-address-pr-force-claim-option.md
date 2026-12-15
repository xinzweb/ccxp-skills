---
status: Done
estimation: 1
source: Owner request made in the work profile (session synxdb-team, decision d249), relayed by bus note, 2026-12-15
related: [T20261215-363036, T20261109-745828, T20261214-375954]
type: feature
description: /address-pr <n> --force-claim - owner-typed takeover of a task claim through the normal claim PR, all other gates stay
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261215-137322: `/address-pr <n> --force-claim`

## TLDR

- **Type**: feature
- **Problem**: `/address-pr` stops at exit 21 when the PR's task is held by a claimant `reclaimable` calls live, and the owner has no way to take the claim over short of waiting or hand-editing.
- **Solution**:
  - `/address-pr <n> --force-claim=<holder>`, owner-typed only, takes the claim over through a claim PR of ours (a forced takeover, `T20261109-745828`); the merge stays the lock;
  - the bare flag only reports who holds the task and what to type: the owner must type the holder's claim value back (`--force-claim=<claimed_by>`) before anything is written, so the owner has seen exactly whose claim is displaced; an unattended run is stopped by a skill rule and this step, not by a mechanical check;
  - the claim PR is admitted by `claim-takeover.sh` in a forced mode that skips only the `reclaimable` verdict; every other gate (independent review, checks, `merge.sh`, no `--admin`) is unchanged;
  - the takeover is recorded in both PR bodies, the commit message and the task's `claimed_takeover_from`; the flag is refused for unattended runs and for auto-pick.

## Problem

- **Owner ask, verbatim** (work profile, d249): "for /address-pr can we provide an option for \"force claim\"?"
- **Today** (verified by reading the code):
  - the gate asks `task_claim.sh pr-owner`; a task held by another claimant reads `owned:<H>` and `entry-gate.sh` exits 21 (`address-pr/scripts/entry-gate.sh:110-122`);
  - the one exception, a claim takeover PR (`claim-takeover.sh`), admits only a claimant that `reclaimable` calls reclaimable (`address-pr/scripts/claim-takeover.sh:113-114`);
  - so a live-looking claimant blocks the owner until the window passes (see `T20261215-363036`) or a hand edit.

## Context

- **Already there**: `acquire --force` (`T20261109-745828`) writes a forced takeover, `claimed_takeover_from`, and a suggested claim commit message; its tests pin that no skill script or doc passes it (`tests/task_claim.bats:1728-1744`). `claim-takeover.sh` already verifies that a PR's whole diff is exactly such a takeover (`address-pr/scripts/claim-takeover.sh:71-110`).
- **Why a flag and not a rule**: the owner decided forced takeover is manual-only. A flag the owner types in `/address-pr` is that decision, narrowed to one PR's task; nothing else may pass it.
- **Overlap**: `T20261215-363036` (merged) shortened the window; this task covers the case where even the short window is too long.

## Solution

- **Two PRs, one flag.** `P` is the PR the owner typed (owned by `H`); `C` is a new claim PR of ours that takes the task from `H`. `C` merges first, then `P` reads `mine` and the normal loop runs.
- **S1, the gate** (`entry-gate.sh <n> --force-claim`):
  - the flag is honoured only with an explicit PR number or URL; `-` (auto-pick) and `CCXP_CRON_MODE=1` refuse it with exit 2 and a stderr line;
  - `--force-claim` alone (no value) on `owned:<H>` exits 23 with the holder's full `claimed_by` value, its role (`claimed_role`) for the owner's eyes, and the exact flag to type; nothing is written, nothing is admitted;
  - `--force-claim=<holder>` must equal the full `claimed_by` value, whitespace removed on both sides (the gate already strips it, `entry-gate.sh:109`), the role not part of it, so another clone of the same machine never matches; else exit 23 again; a match, on a PR we may touch (`admitted` is not empty, a task id is known): if the PR is a claim-only takeover of `H`, the forced check admits it, exit 12, `admitted: claim-takeover:forced`; otherwise exit 13, verdict `owned:<H>`, meaning "forced takeover confirmed, claim it first";
  - every other verdict (`mine`, `free`, `new`, `foreign`, `unknown`) behaves as before, with or without the flag.
- **S2, `claim-takeover.sh ... --forced`**: skips only the final `reclaimable` verdict. The PR is still ours, changes exactly one task file, only claim fields, `claimed_takeover_from` equals the holder on `main`, and the holder still holds the task on `main`.
- **S3, `address-pr/scripts/force-claim.sh`** (the one script that passes the forced takeover, and the test allow-list names it):
  - `prepare <pr> <holder>`: re-runs the gate with the typed value and needs exit 13, needs a clean tree on a fresh `main`, cuts `t<id>-claim`, runs the forced takeover, commits `docs(claim): claim T<id> (FORCED takeover from <H>)`; prints the claim PR body (a line `Claim forced by owner (/address-pr <n> --force-claim), previous holder <H>`);
  - `record <pr> <claim-pr-url>`: appends the same line, with the claim PR link, to `P`'s body once (marker, idempotent).
- **S4, `merge.sh <n> --force-claim=<holder> --match-head <sha>`**: passes the flag to the gate it re-runs for `C`, and accepts exit 12 as it does for any takeover PR. Without the flag a forced takeover PR fails closed at the merge.
- **S5, the procedure** (`address-pr/SKILL.md` new section 1.7):
  - gate exit 23: report holder and the flag to type, stop; the session never supplies the value itself (a rule in the skill: the value must come from the user's own message);
  - gate exit 13: `force-claim.sh prepare`, push, `gh pr create` with that body, then address `C` in the same run with the same typed value (fresh independent review, checks, `merge.sh <C> --force-claim=<holder> --match-head`);
  - after the merge: `task_claim.sh verify-landed`, `force-claim.sh record`, re-run the gate for `P` without the flag (`mine`, exit 0) and continue at section 2;
  - a conflict on the claim line means another session got there first: defer, never retry.
- **S6, what stays**: independent review, all required checks, the hard gate, `--match-head`, no `--admin`; `/drive`, `/autopilot`, auto-pick and every script except `force-claim.sh` never pass the flag (a bats test greps for it).
- **Alternatives rejected**:
  - **Let `reclaimable` say reclaimable under the flag**: no PR-visible record and no merge as the lock.
  - **Add the claim to `P`'s own branch**: writes to another session's branch and skips the claim race rule.
  - **A `--force` option on `claim-pr.sh`**: spreads the manual-only flag into the script `/drive` calls.
  - **An environment variable instead of a typed flag**: it can be set by a job that was never told by the owner.
- **Interpretations chosen** (owner can overrule):
  - "recorded in the task's Progress" is the task file's `claimed_takeover_from` line, which the takeover PR writes and which stays until close, plus the two PR bodies and the commit message; the verifier forbids body edits in the claim PR, so no prose lands in the task file;
  - "owner typed it" cannot be proven by a script, and exit 23 prints the string to type, so a session could copy it. The layers: an explicit PR number, `CCXP_CRON_MODE` not set where it is an environment variable (the routine skill states it in the job prompt, so it may be absent), the holder's claim value typed back (a two-step confirmation that shows the owner whose claim is displaced), no script but `force-claim.sh` passing the flag, and a skill rule that the value comes from the user's own message, never from the session's own output. Autopilot dispatch sets no environment variable the scripts could read, so for an autopilot run the guard is the confirmation step plus that rule, not a mechanical refusal;
  - a human-assigned claim (not session-shaped) can be forced the same way, by typing its name back.

## Test plan

- [ ] `tests/address_pr_entry_gate.bats`: the bare flag or a wrong value with `owned:<H>` gives 23 and shows the holder, the right value gives 13, a forced claim-only takeover gives 12, `-` and `CCXP_CRON_MODE=1` give 2, other verdicts are unchanged.
- [ ] `tests/address_pr_claim_takeover.bats`: `--forced` admits a live claimant's takeover and still refuses a PR that is not claim-only, not ours, or whose holder is not the one on `main`.
- [ ] `tests/address_pr_merge.bats`: `--force-claim` is passed to the re-run gate; without it a forced takeover is refused.
- [ ] `tests/address_pr_force_claim.bats` (new): `prepare` needs exit 13, a clean fresh tree, writes the takeover, commit message and body; `record` is idempotent.
- [ ] `tests/task_claim.bats`: the no-caller tests name `force-claim.sh` as the single allowed caller and no longer trip on the `--force-claim` flag name; no other script or doc passes a forced takeover.

## Done criteria

- [ ] `/address-pr <n> --force-claim` reaches exit 13 and exit 12 for the claim PR: `tests/address_pr_entry_gate.bats`.
- [ ] The forced claim PR is admitted only when claim-only and ours: `tests/address_pr_claim_takeover.bats`.
- [ ] The takeover is recorded in the PR bodies, commit message and `claimed_takeover_from`: `tests/address_pr_force_claim.bats`.
- [ ] The flag needs the holder's claim value typed back, is refused with auto-pick and `CCXP_CRON_MODE=1` where that is set, and no other script passes a forced takeover: `tests/address_pr_entry_gate.bats`, `tests/task_claim.bats`.
- [ ] All other gates are unchanged: `tests/address_pr_merge.bats`.
- [ ] `address-pr/SKILL.md` documents section 1.7, the new exit 13 and `merge.sh --force-claim`.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `address-pr/scripts/entry-gate.sh` | `110-122` | the ownership case that gains exit 13 and the forced check |
| `address-pr/scripts/claim-takeover.sh` | `71-114` | the verifier that gains `--forced` |
| `address-pr/scripts/merge.sh` | `85-93` | the gate re-run that gains the flag |
| `address-pr/scripts/force-claim.sh` | new | the one caller of the forced takeover |
| `tests/task_claim.bats` | `1728-1744` | manual-only pins that name the allowed caller |
| `address-pr/SKILL.md` | `28-62` | gate table, new section 1.7 |

## Root cause

- **Mechanism**: the owned verdict is deliberately fail-closed (`entry-gate.sh:110-122`): only a reclaimable claimant can be taken over, so an owner who knows the holder is gone cannot act.
- **Git archaeology**: exit 21 came with the derived ownership of `T20260622-404636`; the takeover exception was added for stale claimants only in `T20261214-375954`; the forced takeover and its manual-only rule came in `T20261109-745828`. All three were deliberate; none gave the owner a typed override at the PR gate (assumed from the journals).

## Closed (2026-12-15)

- Shipped in **PR #522** (claim #518, design #519).
  - Met: every done criterion, each by the bats case named under it above (`tests/address_pr_entry_gate.bats`, `tests/address_pr_claim_takeover.bats`, `tests/address_pr_merge.bats`, `tests/address_pr_force_claim.bats`, `tests/task_claim.bats`); docs in `address-pr/SKILL.md` section 1.7 and the gate table, `_session/README.md`, `glossary.md`.
  - The gate shows the holder's full claim value on stderr; the design also said "its role": the role is not shown (the gate has only the owner string from `pr-owner`).
- Quality regression (shellcheck_info): two SC2016/SC2012 info notes in the new `force-claim.sh` (a literal backtick sentence in single quotes, `ls` for a task-file glob), the same shapes the sibling scripts already carry.
- Changes after the independent code review of PR #522: `prepare` rolls the clone back on any failure after the branch is cut, accepts a hand-assigned name with a space (the gate compares without whitespace), and needs HEAD equal to origin/main (no local commits ride into the claim PR); the gate stub of the new tests had a broken default that made two refusal cases pass for the wrong reason.
- Not verified here:
  - the whole flow against a real live-looking holder on a real PR (it needs two PRs and an owner at the keyboard); the units use a real git repo, the real forced takeover and stubbed gate and `gh`;
  - "owner typed it" is not provable by a script: the guard is the typed holder value, the refusal with auto-pick and `CCXP_CRON_MODE=1`, one allowed caller and a rule in the skill. Autopilot sets no variable the scripts could read.
- Task-side record is the task's `claimed_takeover_from` line (kept until close) plus both PR bodies and the commit message; the claim PR cannot carry body prose by design.

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, tests written first for the gate, verifier, merge passthrough and the new script, code-class
- Verification (`ccxp-skills:verification-before-completion`): partial, run by hand as the checks above, not through the skill
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see /address-pr on the PR; three independent design reviews
