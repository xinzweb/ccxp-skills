# Full file references (T20261219-160174)

Every file the owner is shown (replies, job reports, context-file links) is a FULL reference: never a bare filename, relative path or `~` path.

## The rule

- Merged into the repo's default branch and unmodified locally: `https://github.com/<owner>/<repo>/blob/<default>/<path>`, plus `#L<n>` for a cited line.
- Everything else: the absolute path from `/`, plus `:<n>` for a cited line.
  - Local only, untracked, edited after the merge, deleted locally, on an unmerged PR or feature branch, in a `/tmp` clone, outside any repo, or a non-GitHub origin.
- Why: the owner reads only the default branch and does not review PRs (owner, 2026-12-19). URLs are never sha-pinned.

## The helper

- Run `bash <plugin-dir>/agent-pairing/scripts/file-ref.sh <path|bare-name> [--line N]` for any repo file you cite; never build the form by hand.
- It fetches `origin` (a failed fetch warns and uses the cached ref), reads the default branch from `origin/HEAD`, and tests `git cat-file -e origin/<default>:<path>` plus `git diff --quiet origin/<default> -- <path>`.
- A bare name resolves when exactly one file in the current repo matches; otherwise exit 1.
- Exit: 0 printed, 1 unresolvable, 2 usage.

## Interplay

- Line-number prefixes (`line-numbers.md`) come first; the URL or path follows and stays clickable.
- The `file://` line `ledger.sh reply` prints for a context file is already absolute (context files live outside any repo): leave it.
