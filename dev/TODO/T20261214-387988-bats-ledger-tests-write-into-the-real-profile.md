---
status: Design
scheduled: 2026-12-14
estimation: 1
type: bug
source: T20261214-106261 (running the bats files from inside an agent session)
related: [T20261214-106261]
description: The ledger bats tests write fixture decisions and authorizations into the running session's profile
claimed_by: cc1-9f320372:f4af0b02fba1849b
claimed_role: interactive
---

# T20261214-387988: bats ledger tests write into the real profile

## Problem

- `tests/agent_pairing.bats` and `tests/ledger.bats` set only `CCXP_LEDGER_FILE`.
  - When `CLAUDE_CONFIG_DIR` names a profile that has `ccxp-sessions/.isolation`, `ledger-shared-dir` (`hud/scripts/ledger.sh:170`) puts the decisions log and the authorization list in that profile, not next to the test ledger.
- A run from inside an agent session then adds fixture decisions to the real log and sets fixture authorizations to `yes` (`tagging`, `my_custom`, `customer_visible_posts`, `pushing_artifacts`, `github_issues_update_close`, `gitlab_issues_update_close`), which agents read as owner rules.
- It also changes existing entries: `tests/ledger.bats` runs `decision retire d1` and `d2`, `decision supersede d1` / `d2`, `decision enforce d9` and `authz set <key> no` against whatever holds those refs and keys (near lines 660, 685, 768, 666 and 1050-1080), so a cleanup has to restore entries, not only remove added ones.
- Seen 2026-12-14: the "Decisions log section" case of `agent_pairing.bats` fails under such a profile, passes with `CLAUDE_CONFIG_DIR` unset, and its fixtures were found in the profile's files. The `ledger.bats` part is from reading its `setup` (not run).
- Do not run these two files from a session until this is fixed; use `CLAUDE_CONFIG_DIR=$(mktemp -d)`.

## Done

- Every bats file runs against a scratch profile (`CLAUDE_CONFIG_DIR` in the temp dir; `CCXP_PROFILE_DIR`, `CCXP_DECISIONS_FILE`, `CCXP_AUTHZ_FILE`, `CCXP_SESSIONS_DIR` unset), set in one shared place.
- A test proves that a run started under an isolated profile leaves it unchanged.
- Out of scope: removing or restoring entries already written to a profile (the owner's call).
