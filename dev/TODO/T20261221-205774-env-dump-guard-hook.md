---
status: In Progress
estimation: 1
source: owner request "add export guard", 2026-12-21
type: feature
claimed_by: cc1-50ac6891:6b5b1c6e372f54a1
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-21
---

# T20261221-205774: PreToolUse hook that blocks commands printing the whole environment

## Problem

- **Type**: feature
- Background jobs keep running commands that print the whole environment; twice this put a GitLab token into local transcripts.
- Forms to block: bare `export`, `export -n`/`export -p` with no names, `env`/`printenv` with no args, `set` with no args, `declare -x`/`declare -p`/`typeset -x` with no names, `compgen -v`-style dumps, `cat /proc/self/environ`.
- `hooks/secret-guard.py` has a narrow `env-dump` rule only (bare `env`/`printenv`/`export -p`/`declare -x`/`set`); bare `export`, `export -n`, `typeset`, `compgen`, `/proc/*/environ` and nested or compound forms slip through.
- Wanted: a PreToolUse Bash hook modelled on `hooks/rm-guard.sh`, reusing its lexer and analyzer; the deny message names the safe alternative `[ -n "${VAR:-}" ] && echo set`.
- Must allow: `export FOO=bar`, `export FOO`, `env FOO=bar cmd`, `env -u X cmd`, `set -e`, `set -euo pipefail`, `set -x`, `set --`, `printenv HOME`, `declare -a arr`, and words inside quoted strings, comments or heredoc bodies that are data.
- Acceptance: table-driven bats for the block and allow lists; README and hooks docs updated; persona or job-prompt line updated only if it references the rule; no release.
