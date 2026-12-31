# `_journal/` — JOURNAL compaction

Monthly compaction of `dev/JOURNAL/` — collapses last month's individual task-closure files into a single digest, moving originals to `archive/YYYY-MM/` (history preserved via `git mv`).

## Scripts

| Script | Purpose |
|--------|---------|
| `compact.sh <month> --repo-root <dir> [--dry-run]` | Archive all `dev/JOURNAL/*.md` files whose effective month (filename-date, or last-commit-date fallback) equals `<month>` into `archive/<month>/`, and write `dev/JOURNAL/<month>-digest.md` summarizing task closures and other archived files. A second run adds files that landed since to that digest and keeps its other lines; with nothing new it changes nothing. A digest it cannot add to stops the run before any file moves. |
