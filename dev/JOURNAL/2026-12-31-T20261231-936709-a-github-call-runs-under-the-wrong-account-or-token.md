---
status: Done
estimation: 1
source: self-check 2026-12-31
type: bug
description: "A GitHub call runs under the wrong account or token"
claimed_by:
claimed_role:
claimed_session:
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

## Design

- Shim: with `GH_TOKEN` set, `gh` and `git` run as the real tools with it, in both modes; no account is picked. `git` still wires `gh` as the credential helper, so the push asks for that token.
- `_session_gh`: a call the board token is refused is made again as gh's own account, reads and writes (each write only sets a value). "Who am I" is gh's own login, not the board token's.
- Trend row: `~/` in the gh config folder is expanded.

## What a user will notice

- `GH_TOKEN=... gh ...` acts as that token. A `GH_TOKEN` left in a shell or an env file is now used too, instead of the account picked for the folder.
- After the rebuild, `SESSION_TOKEN` / `PROJECT_PAT` also reach GitHub as themselves on this kind of machine; what they are refused falls back.
- The installed `ccxp-gh` does not change by itself: run `bash _gh/go/install.sh` from an up-to-date clone. `/migrate` will not ask, because `_gh/go/VERSION` is not raised here.

## Same pattern elsewhere

- The approval fallback and the `gh-app-token.sh` example are mended by the shim change. The other config-folder readers already expand `~`.

## Known limits

- `GITHUB_TOKEN` alone is still replaced by the folder's account, as before; set `GH_TOKEN` to choose.
- The next release should raise `_gh/go/VERSION`, so that other machines are told to rebuild.
- A board token with no repository read access may get board items with empty content and no error, so nothing falls back; not tried against GitHub.

## Closed (2026-12-31)

- Shipped in the pull request that holds this close. Every finding is mended.
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the numbers are compared with another task's record over other files; this change adds a few lines to `_session/_lib.sh` and test cases.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; red tests written and seen red before each mend
- Diagnose (`ccxp-skills:diagnose`): no
- Verification (`/check done`): no as a skill; suites and Go tests run, listed in the pull request
