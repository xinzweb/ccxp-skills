---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "turnstile-spin: validation can never pass and the widget secret is printed"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-296451: turnstile-spin: validation can never pass and the widget secret is printed

## Problem

- The validate filter treats the expected false as missing; create and fetch print the secret to stdout; the snippets never reset the widget.
- `turnstile-spin/scripts/validate.sh:46` (severe): Validation can never pass. The filter `.success // "missing"` treats the expected boolean false as absent, so a correct secret is reported as `expected success:false on a dummy token` and the wizard stops at Step 10. Without jq the fallback also yields `missing`.
  - Proof: Ran validate.sh with a stub curl returning success:false / invalid-input-response (jq 1.8.1): rc=1 'expected success:false'.
- `turnstile-spin/SKILL.md:70` (medium): The widget secret is shown in the conversation and its transcript. The skill tells the agent to run the create command and read `secret` from stdout; the bundled create and fetch scripts print it there too. Saying 'capture it into a shell variable' afterwards cannot unprint it.
  - Proof: Read SKILL.md:70 (parse secret from stdout), widget-create.sh:49 and fetch-secret.sh:50 echo the secret; it lands in the transcript.
- `turnstile-spin/references/nextjs-app.md:23` (medium): Forms built from the snippets work once per page load: Turnstile tokens are single-use and no snippet resets the widget after a fetch submit, so a retry after a server-side error (for example 'email taken') is rejected until reload.
  - Proof: No reset in turnstile-spin/ (grep); fetch-submit snippets keep the page. Cloudflare docs: tokens single-use, call turnstile.reset if the page stays.

## Wanted

- A correct secret validates, the secret never reaches stdout or the transcript, and a second submit works.

## Test that is red today

- BATS: validate.sh with a stubbed siteverify answering success:false exits 0.

## Solution

- Solved by removal, on the owner's word (2026-12-30): our copy `turnstile-spin/` is gone, with no alias or stub. Turnstile setup is now a dependency on `cloudflare:turnstile-spin` from Cloudflare's official plugin.
- The three findings above die with the copy; none of them was mended, and "Wanted" and "Test that is red today" above no longer apply.
- Rejected: mending the copy (two copies drift); keeping a forwarding stub (the owner asked for removal).
- Design approved in-conversation 2026-12-30.

## Test plan

- [x] `tests/turnstile_dependency.bats`: red on the old tree (all three tests), green after the removal.

## Done criteria

- [x] No skill of ours is named `turnstile-spin`, and nothing outside history names it bare: `tests/turnstile_dependency.bats`.
- [x] README and `cloudflare/SKILL.md` name `cloudflare:turnstile-spin` and the install commands: same test.

## Closed (2026-12-30)

- Shipped in the pull request that moves this file here. A removal, so it belongs in the next MAJOR release (README, "Migration notes").
- No deprecation window and no `dev/DEPRECATIONS.md` row: the owner ordered the removal outright. `release-checklist.sh` therefore does not list it, so the release notes of that MAJOR need it by hand: Removed `turnstile-spin`, use `cloudflare:turnstile-spin`; install Cloudflare's plugin if you set up Turnstile.
- No `/migrate` unit: the update changes nothing on disk, and the plugin is needed only for Turnstile setup.
- A project may hold its own copy of the old skill under `.claude/skills/` (the skill offered to save one); that copy is not touched by this change.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no skill call; the guard test was written first and seen red.
- Verification (`/check done`): yes, the done criteria checked against the test above.
- Diagnosing bugs (`/diagnose`): no, did not get stuck.
- Receiving code review (`superpowers:receiving-code-review`): see the review comments on the pull request.
