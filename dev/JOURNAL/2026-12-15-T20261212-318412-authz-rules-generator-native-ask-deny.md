---
status: Done
estimation: 2
type: feature
source: spike T20261207-304946 (dev/docs/2026-12-12-consent-native-permission-rules-spike.md)
related: T20261207-304946, T20261019-187676, E4
claimed_by:
claimed_role:
scheduled: 2026-12-14
---

# T20261212-318412: Authz list to native ask and deny rules (generator, owner applies)

## TLDR

- **Type**: feature
- **Problem**: the spike prototype (`hud/scripts/authz-rules.sh`) is not reachable from `ledger.sh`, has no input validation, and its two doc gaps are recorded only in the spike doc, not in the user-facing docs.
- **Solution**: add `ledger.sh authz rules` (print only, never write, never `allow`), harden the generator, document it as a stricter layer, and record the two live-session gaps as "not verified".

## Problem

- The spike (T20261207-304946) adopted a stricter native layer: `no` and unlisted authz keys become `ask`, `admin_or_bypass` a hard `deny`, `yes` keys emit nothing, never an `allow` (`dev/docs/2026-12-12-consent-native-permission-rules-spike.md`, "Per entry type").
- Verified: the prototype exists only as a loose script fed by `ledger.sh authz show | authz-rules.sh` (`tests/authz_rules.bats:18`); `ledger.sh authz` has only `list|show|set` (`hud/scripts/ledger.sh:1237`).
- Verified: the generator accepts any stdin: empty or non-JSON input exits 2 with a raw `jq` error, while `{}` or `[]` silently print the all-`ask` fragment (`hud/scripts/authz-rules.sh:41-49`, run on 2026-12-15).
- Not verified (needs a live `claude` session, which this run may not start): does `ask` still prompt under `bypassPermissions`, and what does `ask` do in an unattended `-p` run (spike doc, "Docs re-check", last bullet).

## Context

- The list stays the source of truth: `authz-effective` returns every known key (default `no`) plus extras (`hud/scripts/ledger.sh:1190-1198`); the persona reads it before dispatch (`agent-pairing/consent.md:7-14`).
- A native rule can only prompt or block; it cannot carry the owner's quote or a per-job limit, so the fragment can only be stricter than the list, never broader.
- Applying a fragment to any `settings.json` is an owner action; this task prints and stops.

## Plan

- `ledger.sh authz rules`: read `authz-effective`, pipe it to `authz-rules.sh` (sibling of `ledger.sh`), print the fragment on stdout (it is already JSON, so no `--json` flag); a one-line stderr note says it is print-only and the two behaviors are not verified. Writes nothing.
- Harden `authz-rules.sh`: exit 2 with a clear message on empty, non-JSON or non-array input (only a JSON array of objects is accepted); keep `unique` ordering and the "no `allow` key" guarantee; keep `admin_or_bypass` deny regardless of its value.
- Docs: say which keys have no mapped rule (`secret_handling`, `spend_money`, `owner_accounts_credentials`, `unlisted_other`: list-only). `hud/README.md` Authorization bullet and `agent-pairing/consent.md` get a short "Native rules fragment" note (list stays the source of truth; fragment is stricter only; owner applies; two gaps "not verified"). The consent wording itself is unchanged (no allow added).
- Spike doc stays as is (it already lists the gap as not verified); the task and docs record the gaps and the owner's follow-up ask.
- Reclaim follow-up (reuse `session.sh` pid plus pid_start) stays in T20261019-187676; no change here.
- Alternatives rejected:
  - Writing the fragment into `settings.json` ourselves: violates "owner applies" and the print-only rule.
  - Emitting `allow` for `yes` keys: a prefix allow is broader than "this job, this action" and drops the quote (spike doc, "Always stays in ccxp").
  - A new top-level script instead of a `ledger.sh` verb: the list, its defaults and its file lookup already live in `ledger.sh`; a second reader would drift.

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `hud/scripts/ledger.sh` | `1161-1238`, `1919` | `ledger-authz` verbs and dispatch; add `rules` |
| `hud/scripts/authz-rules.sh` | `1-51` | the generator; add input validation |
| `tests/authz_rules.bats` | `1-44` | existing 4 tests; add rules-verb tests |
| `hud/README.md` | `432` | Authorization bullet; add the fragment note |
| `agent-pairing/consent.md` | `5-14` | consent mechanics; add the fragment note |

## Test plan

- [x] Unit (`tests/authz_rules.bats`): `ledger.sh authz rules` (no `--json` flag) on a sample list gives `ask` for a `no` key, nothing for a `yes` key, `deny` for `admin_or_bypass`, and no `allow` key.
- [x] Unit: with no authz file every mapped capability is `ask` (unlisted reads as `no`).
- [x] Unit: the verb writes no file (settings, authz file mtime and a fake `settings.json` in the temp dir unchanged), and stdout is valid JSON while the note goes to stderr only.
- [x] Unit: empty or non-array stdin to `authz-rules.sh` exits 2 with a message.
- [x] Unit: `grep -ci '"allow"' agent-pairing/consent.md hud/README.md` shows no `"allow"` rule text (grep of the files, no git ref needed, so it works in a shallow CI clone).
- [x] CI: full `tests/` suite and doc lint green on the PR.
- [ ] Post-merge, owner only (not verified here): in a live session with a temp settings file, check `ask` under `bypassPermissions` and in a `-p` run.

## Done criteria

- [x] `ledger.sh authz rules` prints the fragment, writes nothing, never emits `allow` (`tests/authz_rules.bats`, new rules-verb tests).
- [x] `bats tests/authz_rules.bats` green (the file itself).
- [x] Consent wording unchanged apart from the documented fragment note, no allow added (the grep test above; reviewer reads the `agent-pairing/consent.md` diff).
- [x] The two doc gaps are recorded as "not verified" in `hud/README.md` and `agent-pairing/consent.md`, with the owner ask reported as NEEDS-ATTENTION.
- [ ] Live-session verification of the two gaps: external (the owner), left unchecked on purpose.

## Closed (2026-12-15)

- Shipped in **PR #481**: `ledger.sh authz rules` (print-only, stdout JSON, note on stderr), generator input validation (`hud/scripts/authz-rules.sh`), 9 new tests in `tests/authz_rules.bats` (13 pass), docs in `hud/README.md`, `hud/scripts/ledger.md`, `agent-pairing/consent.md`. Consent wording unchanged apart from the added "Native rules fragment" note; no allow rule anywhere.
- Quality regression (shellcheck_info,max_fn_lines,file_loc,design_score): the touched file `hud/scripts/ledger.sh` is a 2000-line legacy script with existing info-level findings and long functions; this change adds about 8 lines to it and the deltas are the file's existing totals, not new code. Design score 81 passes the 70 threshold (the baseline it was compared with was higher).
- Not verified (external, owner): whether `ask` prompts under `bypassPermissions`, and what `ask` does in an unattended `-p` run. Recorded as "not verified" in both docs; the owner check is filed as T20261215-241086.
- Reclaim follow-up stays in T20261019-187676 (no change here).

## Skills invoked

- TDD (`ccxp-skills:tdd`): yes, Phase 3.0 code-class (red run of 8 failing tests before the code)
- Verification (`ccxp-skills:verification-before-completion`): yes, Phase 3.6 + 7.0
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck (one bats stderr-capture fix)
- Receiving code review (`superpowers:receiving-code-review`): no, reviews found only citation nits, fixed
