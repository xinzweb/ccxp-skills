---
status: In Progress
estimation: 1
source: self-check 2026-12-30
type: bug
description: "turnstile-spin: validation can never pass and the widget secret is printed"
claimed_by: cc1-9f320372:9313d80548e3d0c4
claimed_role: interactive
claimed_session: 6dc8b215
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
