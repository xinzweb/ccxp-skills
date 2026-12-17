---
status: Done
estimation: 1
type: feature
source: owner chat, 2026-12-17
related: T20261212-112084
description: Pick haiku/sonnet/opus per job and per autopilot cycle by a deterministic helper instead of a fixed sonnet default
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-14
---

# T20261217-330525: Auto model picking for ccxp-agent jobs and autopilot cycles

## TLDR

- **Type**: feature
- **Problem**: every ccxp-agent job and autopilot cycle runs on a fixed `sonnet` default, so a status lookup costs as much as a design job and a hard debugging job gets no stronger model.
- **Solution**: one deterministic helper, `agent-pairing/scripts/pick-model.sh`, maps a job kind (and, for autopilot, the task's `estimation` and `type`) to `haiku|sonnet|opus`; the persona, job-prompt doc and autopilot dispatch call it, with owner choice, decisions log and a per-profile JSON able to override.

## Problem

- Owner, 2026-12-17: "do we have auto model picking for subagents?" (answer no), then "27 file a task, let's build it".
- Today the model is a constant:
  - `agent-pairing/job-prompt.md` line 19: "Default job model is `sonnet` unless the user says otherwise." (verified)
  - `agent-pairing/assets/ccxp-agent.md` line 91: `general-purpose` on `sonnet` unless the user says otherwise (verified).
  - `autopilot/SKILL.md` line 96 dispatches the cycle with `subagent_type: general-purpose` and no model, so it inherits the same default (verified).
- Evidence the default is pinned by a test: `tests/agent_pairing.bats` lines 999 and 1001 grep for both sentences (verified).
- Related earlier wish T20261212-112084 lists only open design options; this task is the build and supersedes it.

## Context

- Existing pattern to copy: `agent-pairing/scripts/ci-job-cap.sh` reads one key from `<profile>/ccxp-hud.json` through `_session/profile-dir.sh`, with a documented default; its tests are `tests/ci_job_cap.bats`.
- The decisions log (`agent-pairing/decisions.md`) is `ccxp-decisions.json` in the profile dir; entries carry `status` and a one-line `text`, so a decision can carry a machine-readable line.
- The ledger row already records `--agent <type>/<model>` (persona line 152), so recording the picked model needs no ledger change.
- The persona text refreshes into a running session only after a plugin update (`agent-pairing/persona-refresh.md`); this task cuts no release.

## Solution

- Helper `agent-pairing/scripts/pick-model.sh <kind> [--owner <model>] [--task-file <path>] [--estimation N] [--type T] [--explain]`:
  - Prints one of `haiku|sonnet|opus|fable` (the Agent tool's model enum; the table only yields the first three, an owner, decision or config choice may name `fable`) on stdout (with `--explain`: `<model> <source>: <detail>`). Exit 2 on a bad kind or bad model name, never a guess.
  - Built-in table:
    - `lookup`, `status-probe` -> `haiku`
    - `docs`, `record-answers`, `code`, `review` -> `sonnet`
    - `research`, `design`, `debug`, `rca` -> `opus`
    - `autopilot` -> `opus` when `estimation >= 5`, or `type` is `research`, `rca` or `spike`, or `type` is `bug` with `estimation >= 3`; else `sonnet` (a cycle runs a full `/drive`, never `haiku`; missing frontmatter reads as `sonnet`).
  - Overrides apply to every kind, `autopilot` included (`all` too): "never `haiku`" describes the built-in table only, an owner, decision or config choice may pin any model. A failing `ledger.sh` call or a malformed store falls through to the next source.
  - An owner who names a full model id gets the matching alias from the dispatcher (stated in the ack); `all` is valid only as a decision or config key, not as a command-line kind; the pick runs before the ledger `start` line so that line can carry the model.
  - Dispatcher use (persona and `job-prompt.md`, second PR): pass `--owner <model>` when the user named a model; on a non-zero exit, an unclassifiable job or a helper missing from a stale plugin cache, use `sonnet` (today's default).
  - `model-picking.md` defines how a job maps to a kind (mixed job: the heaviest kind involved; unsure: `code`) and how to record a standing owner preference: only when the owner states a standing rule, as the exact `model-pick: <kind|all>=<model>` decision line.
  - Explicit `--estimation` and `--type` beat `--task-file`; a non-numeric `estimation` reads as 0; `--explain` sources are `owner`, `decision`, `config`, `table`.
  - Decisions are read through `hud/scripts/ledger.sh decision list --json`, so the store location rules (`CCXP_DECISIONS_FILE`, the ledger dir) stay in one place and tests set `CCXP_DECISIONS_FILE`.
  - Precedence, first hit wins: `--owner` (the owner named a model in this request), then an active global decision whose whole text is `model-pick: <kind|all>=<model>` (an optional tier prefix such as `[T1]` is allowed; newest first; a kind match beats `all`; repo-scoped decisions never apply), then `modelPick` in `<profile>/ccxp-hud.json` (`{"<kind|all>": "<model>"}`; a kind key beats `all`; a value that is not a model alias, or a `modelPick` that is not an object, is skipped, unlike a bad `--owner`, which is exit 2), then the table.
- Persona and `job-prompt.md`: replace the "default `sonnet`" sentence with "pick via `pick-model.sh <kind>` and say the model in the ack; `fork` keeps inheriting the parent model". Persona edit lands in its own PR and is left open for owner approval (constraint carried from T20261212-112084).
- Autopilot: both Agent-call paths change, `autopilot/SKILL.md` Phase 3 and the per-slot call in `autopilot/parallel.md`:
  - The dispatcher resolves the task file as `dev/TODO/<id>-*.md` of the dispatch clone and runs `pick-model.sh autopilot --task-file <file>`; an empty id (bare auto-selected `/drive`) or no file gives `sonnet`.
  - The result is the Agent call's `model`; the ledger start line records `--agent general-purpose/<model>`.
- Authorization for a model costlier than the dispatcher's own: the table in `agent-pairing/model-picking.md` is the written instruction that permits `opus` for `design`, `research`, `debug`, `rca` and large autopilot tasks.
- Alternatives rejected:
  - Let the job pick its own model: a model cannot be switched after dispatch, so the choice must come before the Agent call.
  - A single-key `defaultModel` setting: cannot express "cheap lookups, strong design", which is the point.
  - Free-text decision matching ("always use opus"): not deterministic; the `model-pick:` line keeps the helper testable.
  - Quota-aware picking (autopilot quota steering): out of scope; a profile can pin `autopilot` to `sonnet` through config.

## Test plan

- [x] `tests/pick_model.bats`: table for every kind, bad kind and bad model exit 2, `--explain` source names.
- [x] Same file: decision store follows `CCXP_DECISIONS_FILE`, a `[T1]` tier prefix is accepted, repo-scoped decisions are ignored.
- [x] Same file: precedence (owner beats decision beats config beats table), newest decision wins, retired and superseded decisions ignored, kind beats `all`, invalid config values fall through.
- [x] Same file: grep checks that `autopilot/SKILL.md` and `autopilot/parallel.md` pass `$MODEL` and record `--agent general-purpose/$MODEL`, and that `agent-pairing/model-picking.md` names every kind.
- [x] Same file: a malformed decisions store and a failing `ledger.sh` (a fixture plugin tree whose `hud/scripts/ledger.sh` exits 1) fall through to config then table; an `all` pin applies to `autopilot`.
- [x] Doc link: `agent-pairing/SKILL.md` lists `model-picking.md`; the doc states the table is the authorization for `opus`, the kind-mapping and mixed-job rule, the `sonnet` fallback and the standing-preference decision line (`tests/pick_model.bats` greps).
- [x] Same file: autopilot mapping from `--estimation`/`--type`/`--task-file` (estimation 1, 3, 5, 8; types chore, bug, research, rca, spike; missing file; config pin).
- [x] `tests/agent_pairing.bats` lines 999 and 1001 updated with the persona PR; persona size cap (48500 bytes) still passes.
- [x] CI: Markdown Lint, skill-quality, context-budget, identifier-scan green; `claude plugin validate .` shows zero warnings locally.

## Done criteria

- [x] Helper prints the table above for all kinds: `tests/pick_model.bats` table tests.
- [x] Owner choice, decisions log and profile JSON override in that order: `tests/pick_model.bats` precedence tests.
- [x] Autopilot estimation and type mapping (the built-in table never picks `haiku` for a cycle): `tests/pick_model.bats` autopilot tests.
- [x] Autopilot dispatch (Phase 3 and `parallel.md`) passes the model and records `--agent general-purpose/<model>`: grep tests in `tests/pick_model.bats` over `autopilot/SKILL.md` and `autopilot/parallel.md`.
- [x] T20261212-112084 closed as superseded in the close PR: its file moves to `dev/JOURNAL/` with a `## Closed` note naming this task.
- [x] Docs describe defaults and overrides: `agent-pairing/model-picking.md`, linked from `agent-pairing/SKILL.md`.
- [x] Persona and `agent-pairing/job-prompt.md` use the helper: second PR, open for owner approval.
- [x] No release, version bump or tag: `git diff origin/main -- .claude-plugin` empty.

## Closed (2026-12-17)

- Shipped in PRs 619 (filed and staged), 620 (design), 621 (helper, docs, autopilot dispatch, tests) and 624 (persona and `job-prompt.md`; merged by the owner, which closes this task).
- Done criteria met: `tests/pick_model.bats` (23 cases), `tests/agent_pairing.bats` wording checks, `autopilot/SKILL.md` and `autopilot/parallel.md` text, `agent-pairing/model-picking.md`; no release, version bump or tag (`.claude-plugin` untouched).
- Not yet live: the persona refreshes into a running session only after the owner cuts a release and updates the plugin; the release is a separate owner decision.
- Quality regression (shellcheck_info, max_fn_lines, file_loc, design_score): one new 110-line script and a 180-line test file against a baseline with neither, two SC2016/SC2015 info notes kept for readability, and a design score of 74 (threshold 70) from the kind-scaled code-only sections a small helper does not need.
- Follow-ups: none filed; reviewer nits (autopilot `SKILL.md` does not repeat the command that sets `MODEL`, a test title) are cosmetic.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, the tests were written with the helper in one pass (code-class; the bats file covers every rule)
- Verification (`ccxp-skills:verification-before-completion`): yes, full bats subset, skill score, `claude plugin validate .` (zero warnings), markdownlint before each PR
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): yes, four design-review rounds and two code-review rounds; findings fixed, none dropped
