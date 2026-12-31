---
status: In Progress
estimation: 1
source: self-check 2026-12-31
type: bug
description: "A GitHub call runs under the wrong account or token"
claimed_by: cc1-9f320372:1fc46c9455001643
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-28
---

# T20261231-936709: A GitHub call runs under the wrong account or token

## Problem

- The token or config folder the caller meant is replaced, not expanded, or is one that cannot read what is asked.
- `_gh/go/implicit.go:93` (severe; new): With ccxp-gh linked as `gh` (the documented install), a `GH_TOKEN` the caller set on purpose is silently replaced by the token of a locally logged-in account. The merge-bot approval fallback (`address-pr/scripts/approve-dispatch.sh`, which calls 'plain gh' to avoid exactly this) therefore posts its APPROVE review as a human account while reporting 'approved via fallback'. The usage example at the top of `_gh/gh-app-token.sh` is affected the same way.
  - Checked: Built the picker from a copy, linked it as gh, ran the approval script with a stand-in gh and minter: it printed 'approved via fallback' and the review POST carried the local account's token, not the minted one. No GH_TOKEN check in implicit.go. Not tested: GitHub would reject the POST if that account is the PR author.
- `_session/task_claim.sh:1247` (medium; new): With a Projects-only token configured (the README asks for a token with Projects read and write), PR ownership answers 'unknown' for every PR with a task, so the PR address flow defers on its own PRs. The recent mend gave only the PR-to-task lookup a fallback to gh's own account; the other pull request and repository reads of the claim script still use the board token (ownership, landed check, staleness, which then reads live for ever).
  - Checked: Stub gh that refuses the board token: pr-owner answered free without the token and unknown with it; the body read in the location step is retried nowhere. Applies only to a token without pull request read access.
- `hud/scripts/hud-trend.sh:147` (medium; still open since 2026-12-30, line as of f95e4da8): With `issues.ghConfigDir` written as `~/...` (a documented form), the issues cell works but the weekly TREND Support row runs `gh` with the literal, unexpanded `~/...` as its config directory, which does not exist, so `gh` does not use the chosen account and the row is missing or wrong.
  - Checked: Ran ht-data with a fake gh and a ~/ config dir: gh received the literal ~/ value; only hud-issues.sh expands it.

## Wanted

- A `GH_TOKEN` the caller set is used as it is; a token that cannot read pull requests falls back to the account that can; `~` in a config folder is expanded.

## Test that is red today

- Go test: the shim leaves a preset `GH_TOKEN` alone. BATS: PR ownership with a Projects-only token is answered through gh's own account.
