---
status: Done
estimation: 1
type: bug
source: Owner chat 2026-12-11; dispatcher assumed yes (single sensible option)
description: Fix 2 stale HUD TypeScript test failures and run `claude plugin test .` in CI
claimed_by:
claimed_role:
---

# T20261211-332871: HUD TS tests: fix 2 stale failures and run `claude plugin test .` in CI

## Problem

- **Type**: bug
- **Origin**: owner asked "you can install the typescript test runner, right?" (owner chat 2026-12-11; dispatcher assumed yes, single sensible option)
  - Nothing to install: `claude plugin test .` from the repo root runs the HUD TypeScript tests
  - `claude plugin test hud` fails with "no hooks module to load", because hooks live in `hooks/hooks.json` at the root
- **Evidence**: a run on main gave 284/286 passing, 2 failing
  - `hud/hooks.test.tsx` "no ci configured: the band is one row and nothing is highlighted": expected 2 rows, got 3
  - `hud/configure.test.ts` "config: the queue source question is asked after version, default branch is the recommended first option, and is written as {source}": expects text `default branch (recommended`, actual question reads "Queue source: default branch (the default and recommended; ..."
- **Gap**: CI does not run these TS tests today, so the drift went unnoticed

## Done criteria

- Both tests green
  - Fix the test if it is stale
  - Fix the code if the band really grew a row wrongly
- `claude plugin test .` runs in CI, if the claude CLI can be used on the GitHub runner without secrets
  - Otherwise document the local command in `dev/guidelines.md` or `hud/README.md`, and say why CI cannot run it

## Closed (2026-12-12)

- Shipped in the PR from branch `t20261211-332871-hud-ts-tests`; `claude plugin test .` now 312 pass, 0 fail locally (`hud/configure.test.ts` asserted the old question wording; `hud/hooks.test.tsx` counted Boxes and the engine now adds an outer wrapper column, so it counts band rows).
- CI: new `hud-ts` job in `.github/workflows/tests.yml` installs the CLI pinned at 2.1.346 and runs `claude plugin test .`; no secret. First CI run on the PR is the proof that no login is needed.
- Docs: `hud/README.md` "TypeScript tests".

## Skills invoked

- TDD: no, test-only fix
- Verification: yes, local run
