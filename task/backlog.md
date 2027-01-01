# Task backlog reference

Shared by `/task list` (also `--hub`), `next`, `queue` and `sweep`: the queue format and the task-file metadata schema. Loaded on demand by a verb file, never by the router.

## The queue: `dev/TODO/queue.md`

Priority is an explicit, ordered list, not a computed score. `dev/TODO/queue.md`
holds one line per task currently in `dev/TODO/`, top = highest priority:

```markdown
# TODO Queue

Ordered priority queue. Top = highest priority. One line per task, kept in
sync with `dev/TODO/` by `/task sweep` (adds missing, strikes closed/parked).
Reordered by `/task queue` (append if missing, or move `top`, `bottom`, `before` a task).
It's a plain list — hand-editing the order is a fully valid way to
reprioritize.

- [T20260702-947261](T20260702-947261-registry-token-rotation-baked-images.md): Container images with a container registry entitlement token baked in don't survive token rotation
- [T20260427-298901](T20260427-298901-registry-egress-cost-reduction.md): Cut registry spend (Round 2: eliminate proxy passthrough)
```

Parse each line as `- [T{id}](T{id}-{slug}.md): {title}` — the ID is
authoritative; the link target is the actual `dev/TODO/T{id}-*.md` filename
(relative link, clickable on GitHub and in-editor); the title is a
human-readability comment written at insert time and never re-validated, so
a stale title (the task was renamed since) is harmless.
`list`/`next` read this file for order. `sweep` is the only workflow that
adds or removes lines wholesale (keeping membership in sync with
`dev/TODO/`); `/task queue` repositions individual lines.

## Task metadata

Task files use **YAML frontmatter** for canonical metadata — same convention as `SKILL.md` files in this repo: a `---` … `---` block at the top of the file, parsed before the H1 title. Recognized by `/task`, `/ccxp` IPM, `/retro`, and `/drive`. All fields are optional except `status` and `estimation`; absent fields are treated as "no constraint."

```yaml
---
estimation: 3
status: Design
scheduled: 2026-05-19
deadline: 2026-05-22
depends_on: [T20260514-299367, T20260515-447733]
source: Retro 2026-04-25
---

# T{ID}: {Title}

…body…
```

**Field semantics:**

- `estimation`: a Fibonacci-style story point, one of `1`, `2`, `3`, `5`, `8` (duration buckets retired). Always `1` at file time; `/iterate` is the only place it's revised upward. Required for `/eta` projections (`points * hours_per_point`, from `dev/velocity.json`).
- `status`: one of `Open`, `Design`, `In Progress`, `Review`, `Parked`, `Done` (the `Blocked by T{id}` status was removed in 8.0.0: see `depends_on`). Required. Free text may follow the leading token (e.g. `In Progress — SUPERVISED (needs VPN)`); prose words such as `SUPERVISED` or `BLOCKED` gate nothing (d174).
- `scheduled`: `YYYY-MM-DD` (always a Monday). Written **only at IPM commit time** (`/ipm` step 5) for the tasks the IPM picks off the top of `queue.md`; it records which iteration a task landed in and does not drive priority. **Update-forward-only — never removed.** There is no GitHub Project board: `scheduled:` plus the local `dev/TODO/` and `dev/JOURNAL/` files are the whole source of truth for the iteration.
- `deadline`: `YYYY-MM-DD`. Hard date the task must be delivered by — usually customer-, release-, or compliance-driven. Informational — display it, but it does not reorder the queue; if a deadline makes something urgent, reflect that by moving it up (`/task queue T<id> top`).
- `when` / `when-end` / `place` / `person`: optional time (`YYYY-MM-DD` or `YYYY-MM-DDTHH:MM`), window end, context slugs, and involved-person aliases (never emails). Time fields never reorder the queue; position in `queue.md` stays the priority. Lint warns on a past `when`. Waiting on someone: `depends_on: [person:<alias>]`.
- `type`: `chore|feature|bug|event|research|spike|rca|support|other`. `event` needs `when`, is never auto-picked, and closes once its date passes. `todo-list.sh --type event` lists events.
- `source-url` / `support-issue` / `support-report`: `source-url` is set by `/task new <link>` for any tracked URL (dedup key); `support-issue` is a recognized legacy alias (pre-dates the `/support` -> `/to-task` rename). `support-report: on|off` opts in to outward status reports (absent = off). See `_support/README.md` and `/customer-support`.
- Migration: `bash <skills-root>/task/scripts/todo-deps.sh migrate [--dry-run]` moves each legacy `blocks: [X]` on A into X's `depends_on`, converts a `status: Blocked by ...` into a real status plus `depends_on` (and moves a legacy plain `blocked-by:` key into its own `depends_on`, de-duplicated, T20261213-342026); a `blocks:` entry naming an id with no task file, or a free-text `blocks:` line, is kept and warned about (file, line, id); `migrate --prune-missing` removes it, printing every removed line (T20261213-315919). `dependants T<id>` prints derived dependants.
- Views: `todo-deps.sh chain T<id>` and `tree`, both with `--json` (see the script header).
- `tier`: `1`-`4` (default `3`); autopilot takes the lowest eligible tier, then `queue.md` order. Reader: `todo-tier`.
- `depends_on`: task ids and external conditions (`human`, `vpn`, `owner-decision`, `person:<alias>`, `ext:<text>`) this task waits on (d101; the only authored relation; `/drive` chases all). Dependants (`Unblocks:` in `next`) are derived from its inverse; `blocks:` is retired (no longer read; `migrate` moves old lines) and `needs:` is retired (no longer read since 8.0.0; `migrate` moves old lines). Details: `lifecycle.md`.
- `source`: one-line origin (e.g. `Retro 2026-04-25`, `RCA run 12345`, `Customer ticket SUPPORT-123`).

There is no `priority:` field — position in `queue.md` **is** the priority. A prior version of this schema had a free-form `Critical/High/.../Low` field that duplicated what the queue now expresses directly; it's retired.

Start from the canonical scaffold: [`repo-conventions/templates/task.md`](../repo-conventions/templates/task.md) — copy it for the file body and fill it in (don't hand-copy a recent task file; that's how stale frontmatter comments propagate). The `_taskid/new.sh` helper mints the ID only (`--check ./dev` avoids collisions) — it does not write the file, and does not add it to `queue.md` (the next `/task sweep` picks it up, or `/task queue` immediately).

**Backwards compatibility**: Legacy task files (filed before the 2026-05-14 frontmatter migration) may still carry leading-bullet metadata (`- **Status**: …`). Treat both formats as equivalent when reading. New files and updates use frontmatter.
