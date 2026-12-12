---
status: Done
estimation: 1
type: feature
source: owner chat 2026-12-12 (L61, L71, L74) via job r1058
related: T20261212-373549
description: Design a /task router skill (new, migrate, track, list, next, sweep, hub, top, bottom, stage, claim, release) and deprecate the old task skill names
claimed_by:
claimed_role:
scheduled: 2026-12-07
---

# T20261212-346021: Design a /task router skill and deprecate the old task skill names

## TLDR

- **Type**: feature
- **Problem**: eight skills (`/new-task`, `/migrate-task`, `/to-task`, `/todo`, `/top`, `/bottom`, `/stage`, `/claim`) are one task family under eight unrelated names; the family is hard to discover and each name pollutes the skill list.
- **Solution**: one thin `/task <verb>` router loading per-verb text on demand; the old names stay as deprecated aliases that print a fixed notice for the rest of this major version and are removed in the next major release.

## Problem

- Owner, verbatim:
  - "L61, we also have /new-task ? So, how about we create a new skill like /task to consolidate all /task related skills? like "/task new", "/task migrate", etc.?"
  - "L71 in the alias, can we add "deprecated, using ... instead, will be removed in next major release" instruction as the older alias is called?"
  - "L74 go"
- Today the family is split across eight top-level skills (inventory below), so a reader must know eight names to work the backlog.
- Design only: this PR changes the task file and nothing else.

## Context

- Starting point = the proposal from the chat (d85), verified against the repo below.
- Verified inventory (`SKILL.md` size / scripts dir), all at the repo root:

  | Skill | Size | Scripts | Becomes |
  |---|---|---|---|
  | `new-task` | 7.6 KB | none | `/task new` |
  | `migrate-task` | 6.4 KB | `migrate-task/scripts/` | `/task migrate` |
  | `to-task` | 6.4 KB | none | `/task track <url>` |
  | `todo` | 20.6 KB | `todo/scripts/`, `todo/hub.md`, `todo/evals/` | `/task list`, `next`, `sweep`, `hub` |
  | `top` | 8.2 KB | `top/scripts/` | `/task top` |
  | `bottom` | 4.4 KB | `bottom/scripts/` | `/task bottom` |
  | `stage` | 7.4 KB | `stage/scripts/` | `/task stage` |
  | `claim` | 10.9 KB | none (uses `_session/task_claim.sh`) | `/task claim`, `/task release` |

- Stay separate (workflows that act on a task, not task bookkeeping): `/drive`, `/iterate`, `/eta`, `/refresh`, `/epic`; also `/pin` (hub ranking, not queue order) and `/customer-support`.
- Call sites of the eight names (match `/<name>` followed by a non-word char; counts are files, from `git ls-files`):
  - Docs outside `dev/` and `tests/`: 51 (`lifecycle.md`, `README.md`, `glossary.md`, `engineering-standards.md`, `drive`, `autopilot` (`SKILL.md`, `dispatch-prompt.md`, `parallel.md`), `ccxp`, `address-pr`, `iterate`, `ipm`, `retro`, `eta`, `land`, `customer-support`, `biz-review`, `email-triage`, `repo-conventions` incl. `templates/`, `_session/README.md`, `_taskid/README.md`, `_ipm/README.md`, `_repos/README.md`, `_support/README.md`).
  - Scripts, yml and json outside `tests/`: 40. Mostly usage strings, comments and printed hints (for example `_queue/*.sh`, `_session/*.sh`, `hud/scripts/ledger.sh`, `hud/scripts/hud-lib.sh`, `ccxp/scripts/*.sh`, `epic/scripts/epic.sh`, `autopilot/scripts/autopilot-state.sh`, `repo-conventions/scripts/lint_*.py`); also `agent-pairing/routines.default.yml` (`{skill: "/todo list ..."}` routine steps) and `todo/evals/evals.json`.
  - Tests: 32 `tests/*.bats` files assert some of those printed strings.
  - Immutable history: 81 `dev/JOURNAL/` files and 8 open or parked task files mention old names; leave them (journal is a permanent record).
  - Persona `agent-pairing/assets/ccxp-agent.md` and `agent-pairing/*.md` (`rituals.md`, `task-per-job.md`, `decisions.md`, `ci-failure.md`) also reference them; the persona edit is its own step (owner-gated, decision Q4).
- Existing mechanisms to build on:
  - Alias precedent: `land/SKILL.md` is a 3-line forwarder to `/gcpr` ("Invoke the `gcpr` skill directly"). The deprecated aliases reuse that shape.
  - `hooks/skill-ask.sh` + `hooks/ask-skills.txt` ask permission when the model calls a listed skill; `to-task` is listed. A router changes what the hook sees (see Risks).
  - `skill-conventions` §1 (description = `Use when…`), §2 (naming), §9 (deterministic steps become scripts) and the 3 KB / 8 KB budgets in `.claude/CLAUDE.md` apply to the new `SKILL.md`.
  - `skill-conventions/scripts/skill_eval.py` matches skills by namespaced name (`ccxp-skills:todo`); evals need the new names.

## Design review 2026-12-12

- Owner answer, verbatim (d85): > "L186 all ok"
- Meaning: yes to all 8 open questions, each as recommended (table below). Nothing is open.

  | # | Decision |
  |---|---|
  | Q1 | `/to-task` becomes verb `track` |
  | Q2 | `release` is its own verb |
  | Q3 | bare `/task` prints the verb help |
  | Q4 | persona edit is a separate last PR for the owner |
  | Q5 | scripts move into `task/scripts/` only at 8.0 |
  | Q6 | extend `hooks/skill-ask.sh` to match `task` + first argument `track` |
  | Q7 | `/migrate` lands first: done (T20261212-373549, PR #336 merged); wording written against the real `migrate/SKILL.md` |
  | Q8 | no removal date; remove at the next major already needed |

## Root cause

- Why eight names: the family grew one skill at a time, never designed as a set.
  - `todo/SKILL.md` is the original (`5afe835`, 2026-09-28, initial public release); `land/SKILL.md` is from the same commit.
  - `/top`, `/bottom`, `/stage`, `/claim`, `/new-task`, `/migrate-task`, `/to-task` were each added later for one need, each with a fresh top-level name.
- `todo/SKILL.md` kept absorbing verbs (`list`, `next`, `sweep`, `hub`): 20.6 KB loaded for any one of them, the reverse of `skill-conventions` §9.
- Each skill was made model-invocable by `1fb355d` (2026-10-21), so every name now also costs a skill-list entry in every session.
- The permission hook (`b34d725`, 2026-10-14) keys on the skill name only; this is why a router needs the first-argument match (Q6).
- Alias precedent exists, so no new mechanism class: `land/SKILL.md` forwards to `/gcpr`.

## Repo file references

| File | Role in this design | Change |
|---|---|---|
| `new-task/SKILL.md`, `migrate-task/SKILL.md`, `to-task/SKILL.md`, `todo/SKILL.md`, `top/SKILL.md`, `bottom/SKILL.md`, `stage/SKILL.md`, `claim/SKILL.md` | the eight skills | bodies `git mv` to `task/verbs/`; each becomes an alias |
| `land/SKILL.md` | alias shape to copy | none |
| `hooks/skill-ask.sh`, `hooks/ask-skills.txt` | permission ask by skill name | add `skill:first-arg` match (Q6) |
| `migrate/SKILL.md` | `/migrate` (PR #336) | retarget `/migrate-task` mentions to `/task migrate` |
| `skill-conventions/scripts/skill_eval.py` | trigger-accuracy evals | new fixtures |
| `agent-pairing/routines.default.yml`, `todo/evals/evals.json` | old names in routine steps and evals | call-site migration |
| `agent-pairing/assets/ccxp-agent.md` | persona | separate owner PR (Q4) |
| `.github/workflows/repo-checks.yml` | CI | wire the new lint |

## Solution

### 1. Verb mapping

| Invocation | Replaces | Notes |
|---|---|---|
| `/task new [description]` | `/new-task` | file + stage a task |
| `/task migrate T<id> <repo> [--dry-run]` | `/migrate-task` | move a task file between repos |
| `/task track <url\|owner/repo#N>` | `/to-task` | name taken from the chat; `track` over `intake` |
| `/task list [flags]` | `/todo list` | same dimension flags |
| `/task next`, `/task sweep`, `/task hub` | `/todo next`, `/todo sweep`, `/todo hub` | unchanged semantics |
| `/task top T<id>... [--before T<id>]` | `/top` | |
| `/task bottom T<id>...` | `/bottom` | |
| `/task stage T<id>... [--no-isolate]` | `/stage` | |
| `/task claim T<id> [--no-isolate]`, `/task claim status` | `/claim`, `/claim status` | `--force` stays exactly as `/claim` has it |
| `/task release T<id>` | `/claim release T<id>` | promoted to its own verb as proposed |

- Bare `/task` (no verb) prints the verb table and stops; it does not default to `list`, so an unknown first word never silently acts.
- An unknown verb prints the table and the nearest verb; never guesses.
- Argument-hint: `new | migrate | track | list | next | sweep | hub | top | bottom | stage | claim | release`.

### 2. Router structure

- `task/SKILL.md`, target under 3 KB, contents:
  - the `Use when…` description naming every verb;
  - the verb table above (verb, one-line meaning, file to load);
  - one rule: read `task/verbs/<verb>.md` and follow it exactly, forwarding the remaining arguments; load nothing else.
- `task/verbs/<verb>.md`: the existing per-skill bodies moved with `git mv` (history kept), edited only for the verb header and for cross-links to other verbs. `list`, `next`, `sweep`, `hub` are four files cut from `todo/SKILL.md` (20.6 KB today; each loads alone, so `/task next` no longer pays for `sweep`'s text).
- Scripts do not move in this design: `todo/scripts/`, `top/scripts/`, `bottom/scripts/`, `stage/scripts/`, `migrate-task/scripts/` stay where they are. Reason: 40 files and 32 test files hard-code those paths; moving them buys nothing for users. Revisit after the aliases are removed (cheap then).
- The old skill directories therefore stay until the next major release, each holding the alias `SKILL.md` plus its scripts.
- Description wording must keep two pairs apart:
  - `/task migrate` moves a task file between repos' `dev/TODO/`; `/migrate` (landed: PR #336, `c73b4ba`, `migrate/SKILL.md` on main) runs the one-time data migrations after a plugin update. Real `/migrate` description today: "Use when the user explicitly asks to run the one-time data migrations a ccxp-skills plugin update needs ... Not for moving a task file between repos (that is /migrate-task)".
  - Final `/task migrate` wording: "move a task file to another repo's `dev/TODO/`; not the data migrations after a plugin update (that is `/migrate`)". Never "migrate" alone.
  - `migrate/SKILL.md` names `/migrate-task` in its description and body (3 places); sub-task 1 retargets them to `/task migrate`, since `/migrate-task` becomes a deprecated alias.
  - `/task claim` = hold a task for this clone; `/claim`'s old description stays on the alias.

### 3. Alias and deprecation mechanism

- Exact notice, one line, printed verbatim (owner L71):
  `/new-task is deprecated, use /task new instead; it will be removed in the next major release.`
  - Pattern: `/<old> is deprecated, use /task <verb> instead; it will be removed in the next major release.`
  - For `/todo` the verb is whichever sub-word was typed (`/todo sweep` prints `... use /task sweep ...`); bare `/todo` prints `use /task list`.
  - For `/claim release T1` it prints `use /task release`.
- How it is shown:
  - Each alias `SKILL.md` is a thin forwarder (the `land` shape) whose first instruction is: run `bash <skills-root>/_task/deprecated.sh <old> <verb>`, show its output to the user as the first line of the reply, then load `task/verbs/<verb>.md` and continue with the unchanged arguments.
  - `_task/deprecated.sh` is the single source of the sentence, so wording and the "next major release" clause live in one place, and a bats test can assert it. Sourceable and idempotent per `dev/guidelines.md`.
  - A typed `/new-task` loads the alias file directly, so the hook route cannot be the mechanism (typed skills bypass `PreToolUse` hooks, see `hooks/skill-ask.sh` header); the alias text is.
  - Because the line is model-relayed, the alias also tells the model to print it even when it is running unattended (`/autopilot`), where it ends up in the job log; call sites are migrated so unattended runs never hit it.
- Description of each alias: `Deprecated alias for /task <verb>; use /task <verb> instead` so the model prefers `task` when triggering by description; the body still carries `Use when the user types /<old>`.
- When removed: in the next major release (8.0.0), as a MAJOR change per `dev/guidelines.md` SemVer rubric (renaming a skill breaks old invocations). Deleting the eight alias dirs and `_task/deprecated.sh` is a single sub-task filed now (parked) so the promise is tracked.

### 4. Migration of call sites

- Rule: every reference outside the aliases, `dev/JOURNAL/` and historical task files switches to `/task <verb>`.
- Order (one PR per group, each green on its own):
  - Docs and skill bodies (`lifecycle.md`, `README.md`, `glossary.md`, `drive`, `autopilot`, `ccxp`, `address-pr`, `iterate`, `ipm`, `retro`, the `_*/README.md` files).
  - Scripts' printed strings, usage text and comments, together with the `tests/*.bats` assertions on them (same PR so tests stay green).
  - `agent-pairing/routines.default.yml`, `todo/evals/evals.json`, `skill_eval.py` fixtures, and the user-visible `routine` step names.
  - Persona and `agent-pairing/*.md`: last, owner-gated (decision Q4).
- Mechanical rewrite via a one-off script run per group, then a human diff review: `/todo (list|next|sweep|hub)` to `/task \1`; `/to-task` to `/task track`; `/new-task` to `/task new`; `/migrate-task` to `/task migrate`; `/top|/bottom|/stage` to `/task top|bottom|stage`; `/claim release` to `/task release`; remaining `/claim` to `/task claim`; bare `/todo` reviewed by hand (ambiguous).
- Also grep for non-slash forms: `ccxp-skills:todo`-style namespaced names in `skill_eval.py` and `tests/skill_ask_hook.bats`, and prose like `the todo skill`.

### 5. Lint

- New `repo-conventions/scripts/lint_task_aliases.py` (wired into `.github/workflows/repo-checks.yml` next to `lint_identifiers.py`, and into the `/gcpr` doc-lint bundle if cheap):
  - Fails on any `/new-task`, `/migrate-task`, `/to-task`, `/todo`, `/top`, `/bottom`, `/stage`, `/claim` outside an allowlist: the eight alias dirs, `_task/deprecated.sh`, `dev/JOURNAL/**`, closed or historical task files, and a short fenced "old name" section of `README.md`.
  - Matches the slash-name only at a word boundary and not inside a path (`/tmp/top`, `a/stage/b`), to avoid false hits on `/top` and `/stage`.
  - Message names the replacement (`use /task new`).
  - Self-tests in `repo-conventions/scripts/test_lint_task_aliases.py` (positive, negative, allowlist, path-not-command).
- Also assert in bats that every alias `SKILL.md` calls `_task/deprecated.sh` and that its verb exists as `task/verbs/<verb>.md` (catches a typo that would break an alias).

### 6. Tests

- bats: `_task/deprecated.sh` prints the exact sentence for each (old, verb) pair; every alias forwards to an existing verb file; every verb file in the router table exists; the router `SKILL.md` stays under the size cap.
- Existing script-level bats tests keep passing unchanged (scripts do not move); only assertions on printed old names change, in the call-site PR.
- Hook test: `ccxp-skills:task` with a `track` argument still triggers the ask (see Risks); `to-task` alias stays listed for the window.
- Evals: `skill_eval.py` fixtures for trigger accuracy: "file a task" selects `task` (not the `new-task` alias); "move T1 to the other repo" selects `task` with `migrate`, not `/migrate`.

### 7. Docs

- `README.md` skill list: one `/task` entry replaces eight; a short "Renamed in 7.8" table (old to new) kept until 8.0.
- `lifecycle.md`, `glossary.md` and `repo-conventions/SKILL.md` examples switch to `/task <verb>`.
- `skill-conventions` gets one paragraph: a family of skills with one noun becomes a router with `verbs/*.md`, plus the alias/deprecation recipe (so the next consolidation reuses it).

### 8. Release and version

- Ships as MINOR (7.8.0): new skill, old invocations keep working, only a notice is added.
- The deprecation notice is user-visible behavior but backward compatible, so it does not make the release MAJOR.
- Removal of the aliases is MAJOR (8.0.0); a parked task carries it, with `depends_on` the next-major decision.
- Release note text: list the eight renames and the 8.0 removal; `claude plugin validate .` must report zero warnings (the router description is long; check the length limit).

### Alternatives considered (rejected)

- **Keep eight skills, only add `/task` as a pointer doc.** Cheapest, but no discovery gain and the list stays long.
- **One fat `task/SKILL.md` with all verbs inline.** Breaks the 3 KB / skill-size discipline and loads about 70 KB for `/task top`; rejected for context cost.
- **Subcommands via separate skills named `task-new`, `task-top`, ...** Keeps loading granular but still eight list entries, just renamed; no router benefit.
- **Hard rename now (no aliases).** Breaks anyone with old names in scripts, routines and memory; violates the SemVer rubric unless shipped as MAJOR, and the owner asked for aliases.
- **Hook-based deprecation notice** (a `PreToolUse` hook adds context). Does not fire for typed `/skill` (verified in `hooks/skill-ask.sh`); alias text works for both typed and model invocation.
- **Move scripts under `task/scripts/` immediately.** Larger diff and 70-odd path edits with no user benefit during the window; deferred.

### Risks

- **Permission hook gap.** `hooks/ask-skills.txt` lists `to-task` because it posts nothing but files and stages work. After the router, the model reaches that behavior through `task`; either the hook learns to match `task` with first argument `track` (needs the hook to read `tool_input.args`), or `track` gets confirmation inside its verb file. Recommendation: extend `skill-ask.sh` with `skill:first-arg` entries (`task:track`), keep `to-task` listed for the alias window.
- **Trigger accuracy.** One skill with a long verb list in its description may match too eagerly (`todo` is a generic word). Mitigation: description says "Use when the user explicitly asks to file, track, migrate, list, pick, reorder, stage or claim a task" and evals above.
- **Notice noise in unattended runs.** Mitigated by migrating call sites first (sub-tasks 4 to 6 before any release note advertises it).
- **`/top`, `/stage` collide with common words** in the lint; handled by the word-boundary and path rule.

### Decisions (all 8 former open questions, answered 2026-12-12, see Design review)

1. **`/to-task` verb**: `track`.
2. **`release`**: its own verb; `claim status` stays under `claim`.
3. **Bare `/task`**: prints help (`list` is one extra word).
4. **Persona edit (`agent-pairing/assets/ccxp-agent.md`)**: separate last PR for the owner; until then the aliases cover it (an unattended persona run prints the notice, which is harmless).
5. **Scripts into `task/scripts/`**: at 8.0 only, with the alias dirs' removal.
6. **Permission hook**: `skill:first-arg` matching (asks only for `track`), as in Risks.
7. **`/migrate` first**: done (PR #336); descriptions in section 2 are written against it.
8. **Release train**: 7.8.0 ships routers + aliases; no removal date; removal rides the next major that is already needed (more than one release of overlap).

### Proposed sub-tasks (7; each its own task file at `/drive` time, sized at `/iterate`)

1. **Router core + deprecation helper**: `task/SKILL.md`, `_task/deprecated.sh` (+ README entry), verbs `new`, `migrate`, `track`; alias the three old skills; bats for the helper and forwarding; retarget `migrate/SKILL.md` mentions of `/migrate-task`.
2. **`list`, `next`, `sweep`, `hub` verbs**: split `todo/SKILL.md` into four verb files; alias `/todo` (verb derived from the first argument); keep `todo/hub.md` and scripts.
3. **Queue and claim verbs**: `top`, `bottom`, `stage`, `claim`, `release`; alias the four old skills (`/claim release` forwards to `release`).
4. **Hook + evals**: `skill-ask.sh` first-arg matching, `ask-skills.txt`, `skill_eval.py` fixtures and trigger-accuracy evals for the router.
5. **Call-site migration**: docs, skill bodies, scripts' strings and the bats assertions, `routines.default.yml`, evals; one PR per group as in section 4.
6. **Lint**: `lint_task_aliases.py` + self-tests + CI wiring; lands after 5 (so it starts green), and before the release note.
7. **Docs, release and removal tracking**: README table and "Renamed in 7.8" note, `skill-conventions` recipe, persona PR (owner-gated), MINOR version bump PR; file the parked 8.0 removal task.

- Order: 1, then 2 and 3 in parallel, 4, 5, 6, 7. The persona edit inside 7 waits for the owner.

## Test plan

- [x] Owner answered the open questions: "L186 all ok", recorded under Design review (PR #334).
- [ ] `python3 repo-conventions/scripts/lint_tasks.py --changed dev/TODO/T20261212-346021-task-router-skill-consolidation.md` passes (design-only PR, no code).

## Done criteria

- [ ] The owner approves or amends this design in the PR review of #334 (see `hooks/skill-ask.sh` and `land/SKILL.md` for the precedents the design reuses).
- [ ] The seven sub-tasks exist in `dev/TODO/` with the stated ordering and this task is closed referencing them (verify: `ls dev/TODO | grep task-router`, `/task sweep`; PR #334 body lists them).

## Closed (2026-12-12)

- Shipped: design PR #334 (owner approved), sub-tasks filed in #338; sub-tasks merged in #339-#357 (router core, list/next/sweep/hub, queue and claim verbs, hook and evals, call-site migration, alias lint, docs and removal tracking).
- Met: the seven sub-tasks exist and are merged; `/task <verb>` router live; old names are deprecated aliases printing the fixed notice (owner L71).
- External or pending: persona PR #358 is open for the owner (design Q4); the parked 8.0 alias-removal task is T20261212-146673 in `dev/PARKING/`.

## Skills invoked

- `/design-score` (this file, target 70), `/repo-conventions` (lint), `/migrate` read-only (its real description, section 2).
