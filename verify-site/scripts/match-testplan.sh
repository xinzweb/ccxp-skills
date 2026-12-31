#!/usr/bin/env bash
#
# match-testplan.sh — tick the test-plan items the check results prove.
# Args: $1 PR body, $2 ndjson results, $3 output path for updated body
# Prints (stdout): count of ticked items. The rules are in match_testplan.py.
set -euo pipefail
exec python3 -I "$(dirname "${BASH_SOURCE[0]}")/match_testplan.py" "$@"
