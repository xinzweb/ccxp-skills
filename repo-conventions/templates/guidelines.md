# Developer Guidelines

These guidelines apply to all work in the {{ repo-name }} project.

## Core Principles

- **KISS** / **DRY** — keep it simple, don't repeat yourself
- **Idempotent, sourceable, function-wrapped** bash scripts
- **Fix the root cause, not the symptom**

## Branch and Merge Policy

<!-- branch-policy: team -->

The `main` branch is the source of truth. Never push directly to `main`.

1. **Create a feature branch** — all changes go through a feature branch, no exceptions
2. **Branch naming**: `t{task-id}-short-description` for tracked tasks; `fix/`, `feat/`, `docs/` prefixes for untracked work
3. **Open a PR** — clear summary and test plan
4. **CI must pass** — all checks green before merge
5. **Merge method** — rebase and merge, via `gh pr merge --rebase --delete-branch`
6. **Delete the branch after merge**
7. **Approval gate** — a repo with `.github/workflows/pr-approve.yml` gets a real GitHub approval from `merge-bot`: `/pr address` dispatches the workflow (pinned to the reviewed commit) after a clean independent review, then arms `gh pr merge --auto`. Enable `required_approving_review_count: 1` with dismiss-stale-reviews and an **empty bypass list**

## TODO Lifecycle

Tasks live as individual files — the filesystem is the index. **Never mirror the index in CLAUDE.md.**

- **Open tasks**: `dev/TODO/*.md`
- **Parked tasks**: `dev/PARKING/*.md`
- **Completed**: `dev/JOURNAL/yyyy-mm-dd-{id}-slug.md`

### Task ID Format

```
TYYYYMMDD-NNNNNN
```

Generate with the shared helper — single source of truth, so every skill that creates a task uses the same generator and the same collision-avoidance rules:

```bash
bash _taskid/new.sh --check ./dev
```

(Resolve `_taskid/new.sh` relative to wherever the ccxp-skills plugin is
installed on this machine — a loaded skill's own directory, printed as
"Base directory for this skill", not a hardcoded path.)

Pass `--check <dev-dir>` so the helper rejects any ID that already exists under `dev/{TODO,PARKING,JOURNAL}/` and retries. Do NOT inline the `printf ... /dev/urandom ...` command in a new skill or script — add a call to this helper instead.

### Task File Header

Task metadata uses **YAML frontmatter** (`---` … `---` at the top of the file), same convention as `SKILL.md` files in `ccxp-skills`. The H1 title follows. See `ccxp-skills/task/backlog.md` for the full field schema and semantics.

```markdown
---
estimation: {1|2|3|5|8}
status: {Open|Design|In Progress|Review}   # a wait on a task is depends_on: [T{id}] (the `Blocked by` status was removed in 8.0.0)
source: {GitHub issue, upstream link, or process note}
description: {One-line summary}
---

# T{ID}: {Title}
```

### Status Flow

```
Open → Design → In Progress → Review → Done
                                         ↕
                                      Parked
```

- **Done** = `git mv` from `dev/TODO/` to `dev/JOURNAL/yyyy-mm-dd-{id}-slug.md`, its `dev/TODO/queue.md` row removed in the same commit. Include this move in the implementing PR.
- **Parked** = `git mv` from `dev/TODO/` to `dev/PARKING/`, its queue row removed too. A new or revived task gets its row in the same commit (`/task stage`).

### Branch Rule

**Do NOT update CLAUDE.md when journaling.** The `dev/JOURNAL/` folder IS the index. Mirroring it in CLAUDE.md duplicates content, eats the auto-loaded context budget, and creates merge conflicts on every completed task. CLAUDE.md only changes when the project's overall structure changes.

## Script Standards

```bash
#!/usr/bin/env bash
set -euo pipefail

function my-operation() {
  local param="${1:-default-value}"
  # Idempotent body
}

# Run only if executed directly (not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  my-operation "$@"
fi
```

Rules: wrap logic in functions, make scripts sourceable, keep operations idempotent, use `set -euo pipefail`.

## Multi-repo

- **Which repos exist**: `/repo scan` writes a registry of the repos on this machine (a git repo with a `dev/TODO/` directory); `/repo list` reads it; `/repo switch <name>` sets the working repo for backlog and queue lookups (no `/cd`, no directory change; `switch -` resets). See `_repos/README.md`.
- **Mutating work stays in a worktree or ephemeral clone**: a session claims, branches and commits in its cwd repo or in the repo it acts on (`/repo switch`, `/autopilot on`), always in a worktree or ephemeral clone of it, never in another live session's working tree.
- **Cross-repo work** (the one home of this rule; skills link here, never restate it):
  - Work in another repo happens only in a fresh ephemeral clone (e.g. `/tmp/T<id>-<slug>-target`; a user-supplied checkout path is the one exception), never by `cd` into an existing local clone, which may be another live session's working tree.
  - Branch, commit and open the PR from that clone; remove the clone explicitly after merge. Mechanics: the ccxp-skills `/drive` skill, Phase 1.5.
  - A rule that binds more than one skill lives in this conventions layer (guidelines / `lifecycle.md`) with skills linking to it; a rule found in only one SKILL.md is a gap.
- **One GitHub account**: sibling repos are assumed to share the current repo's org and account; no per-repo account probing.

## Release & Versioning

Optional: a repo with no versioned releases deletes this section.

- Classify each change by what a **caller** (a user or a script) already relies on; one breaking change in a release makes the whole release MAJOR (most-severe-wins).

| Level | Trigger |
|-------|---------|
| **MAJOR** | Breaks what a caller relies on: a published skill, command or API renamed or removed; a flag, subcommand or optional config key removed; an on-disk config or state schema changed so old files break; information removed from the UI or output |
| **MINOR** | New commands, flags or optional config keys; changed behaviour of an existing command; new or changed information shown |
| **PATCH** | Fixes with no visible change |

- Keep the version in one file (for example a plugin's `.claude-plugin/plugin.json`) and bump it in its own small PR through the Branch and Merge Policy above.

## Deprecations

- Anything deprecated gets one row in `dev/DEPRECATIONS.md` (template: `repo-conventions/templates/DEPRECATIONS.md`) and a removal task; removal happens only in a MAJOR, after at least one release carrying both old and new.
- Release gate: before the version bump and again before tagging, check the table (rows due, `since: next` filled in). Rules: `upgrades.md` in ccxp-skills.

## Documentation

- **Task tracking**: `dev/TODO/` (active), `dev/JOURNAL/` (completed)
- **Inline comments**: only where logic isn't self-evident
- **Commit messages**: conventional commits format
- **Prefer bullets over paragraphs**: chunk information into bullet points, short lists, and tables so a reader can scan and find the one fact they need — don't bury it inside a paragraph. Keep each level to roughly 3 bullets; nest a sub-list under one of them instead of running past that into a wall of siblings, or folding the extra detail back into prose. Reserve prose for narrative that genuinely doesn't decompose (a root-cause story, a rationale). Applies to README, guidelines, task files, and JOURNAL entries alike.
