# Spike T20261207-304946: consent list as native permission rules

Result: **adopt as a generated, stricter layer (ask and one deny), keep the list itself in ccxp.** A native rule can only say "prompt" or "block" for a tool call; it cannot say "yes, because the owner quoted X on date Y for this job". So `no` entries map to `ask`, `yes` entries map to nothing, and the list stays the source of truth. Reclaim: **the sweep covers a dead session only after the staleness window; it does not use lease expiry or the session registry.**

## Docs re-check (2026-12-12, code.claude.com/docs/en/permissions and auto-mode; verified)

- Rules evaluate deny, then ask, then allow; the first match wins; specificity does not reorder. Deny and ask rules also take tool-name globs; allow rules only after a literal `mcp__<server>__` prefix.
- Auto mode: `permissions.ask` is evaluated before the classifier and the classifier cannot auto-approve a matching action; `permissions.deny` blocks before the classifier is consulted and neither the classifier nor user intent overrides it. Broad allow rules (`Bash(*)`) are dropped in auto mode; narrow ones stay unless `autoMode.classifyAllShell` is true. `autoMode` prose rules (`hard_deny`, `soft_deny`, `allow`, `environment`) are read only from user, managed or `--settings` scopes, never from project settings, and `allow` there is additive, so it is not a policy boundary.
- Bash rules match the command text only. `Bash(git push *)` does not stop `git -C . push` or `sh -c '...'`; the docs say these are not a security boundary and point to PreToolUse hooks or the sandbox. MCP tool names (`mcp__server__tool`) match exactly, so they are the clean case. Read/Edit deny use gitignore syntax and apply to built-in file tools (best effort for Bash).
- Not verified: whether `ask` rules still prompt under `bypassPermissions` (the page says that mode skips prompts), and the behavior of `ask` in unattended `-p` runs (assumed denied when nothing can answer; an autopilot job would stall on it).

## Per entry type (authz keys from `ledger.sh authz`)

| Key | Native form | Verdict |
|---|---|---|
| `admin_or_bypass` | `deny Bash(gh pr merge *--admin*)`, `Bash(gh api *--admin*)` | **Adopt** as a hard deny (the standing rule is "never"); additive. Pattern is bypassable, so keep the persona rule and the merge gates |
| `customer_visible_posts`, `third_party_messages` | `ask` on exact MCP tools (Slack send and schedule, Gmail send, reply, forward); `Bash(gh issue comment *)`, `gh pr comment` | **Adopt** `ask` for MCP names (reliable); Bash forms best effort |
| `tagging`, `pushing_artifacts` | `ask Bash(git tag *)`, `gh release create`, `docker push`, `npm publish`, `twine upload` | **Adopt** `ask`; best effort (command-text match only) |
| `github_issues_update_close`, `gitlab_issues_update_close` | `ask Bash(gh issue close *)`, `gh issue edit`, `glab ...` | **Adopt** `ask`; `gh api` can do the same, so the list stays |
| `install_software_outside_repo` | `ask Bash(brew install *)`, `npm install -g`, `pip install` | **Adopt** `ask`, low value (too many installers) |
| `delete_data` | `ask Bash(rm -rf *)` | **Keep in ccxp** (trash.sh rule, `rm` variants and `find -delete` slip past); the ask rule is a cheap extra |
| `secret_handling` | `Read` deny of `.env`, `~/.ssh/**` would be clean for file tools | **Drop for now**: a hard deny would break skills that legitimately handle `.env` (1password-env-setup); owner decision |
| `spend_money`, `owner_accounts_credentials`, `unlisted_other` | none (no tool pattern says "costs money" or "uses an account") | **Keep** in ccxp |

Always stays in ccxp, whatever the key: the `yes` or `no` value itself, the owner's quote and date, owner-only `authz set`, quoting the entry into a job prompt (per-job limits), the auto-yes limits, and everything for jobs that run outside Claude Code's tool layer. Never emit a native `allow` from a `yes`: Claude Code cannot attach the quote or the per-job limit, and a prefix allow is broader than "this job, this action".

Interaction rules for the follow-up: `ask` for a `no` key means an autopilot or unattended job stops at that action, which is the intended behavior (guardrails a to h) but must be visible: the generator must print what it emits and must never touch settings itself; applying a fragment to `settings.json` is an owner action.

## Reclaim sweep and a dead session

Checked `_session/reclaim_sweep.sh` and `_tc_reclaim_decide` (`_session/task_claim.sh`). A claim by a dead session is freed only when the status is `In Progress` or `Review`, the claimant is session-shaped, no live GitHub run exists, and **both** the last commit and the last open-PR activity are at least `TASK_CLAIM_STALE_DAYS` (default 2) old. It does not read the session registry (`_session/session.sh`, PR #261) and there is no lease with an expiry. `claimed_by` is clone-stable (machine plus path hash), not a session id, so a registry liveness check cannot be mapped to a claim today. Consequences: a dead session's claim is covered, but only after about two days of silence; a dead session in a clone that another session reuses reads as that session's own claim (release-on-pickup frees it). Closing the gap (immediate reclaim) is the host-local clone lock already designed in T20261019-187676 (pid, start time, boot id); the registry's pid plus `pid_start` check is the same liveness test, so that task should reuse `session.sh` rather than add a second one. No change made here.

## Demo and test

`hud/scripts/authz-rules.sh` (prototype, prints a settings fragment from `ledger.sh authz show` on stdin, never writes a file, never emits `allow`) and `tests/authz_rules.bats` (4 tests, hand-made sample list in a temp dir: `no` gives ask, `yes` gives nothing, `admin_or_bypass` is always deny, and the reclaim decision for a dead owner). Run: `bats tests/authz_rules.bats`.

## Follow-up

Implementation task filed (staged): harden and document the generator (verify `ask` under bypass and `-p`), add `ledger.sh authz rules`, owner applies the fragment.
