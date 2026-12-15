#!/usr/bin/env bash
# keep-branch.sh <head-ref> — may a merged PR's head branch be deleted?
# Writes nothing. Run from a clone of the PR's repo.
#
#   exit 0  KEEP it; stdout says why: default | protected | release-name | unreadable
#   exit 1  delete it (an ordinary branch)
#   exit 2  usage
#
# Kept: the default branch, a protected branch, a release-looking name
# (release, releases or rel, alone or followed by - / _ .), and anything whose
# state cannot be read (a kept branch costs nothing; a deleted release does).
#
# Env (tests): GH_SH overrides the gh wrapper (default _gh/gh.sh).

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GH_SH="${GH_SH:-$HERE/../../_gh/gh.sh}"

[ "$#" -eq 1 ] || { echo "usage: keep-branch.sh <head-ref>" >&2; exit 2; }
ref="$1"

keep() { echo "$1"; exit 0; }

[ -n "$ref" ] || keep unreadable
json="$(bash "$GH_SH" repo view --json nameWithOwner,defaultBranchRef 2>/dev/null)" || keep unreadable
repo="$(printf '%s' "$json" | jq -r '.nameWithOwner // empty' 2>/dev/null)" || repo=""
default="$(printf '%s' "$json" | jq -r '.defaultBranchRef.name // empty' 2>/dev/null)" || default=""
[ -n "$repo" ] && [ -n "$default" ] || keep unreadable
[ "$ref" != "$default" ] || keep default

enc="$(jq -rn --arg b "$ref" '$b | @uri')"
protected="$(bash "$GH_SH" api "repos/$repo/branches/$enc" 2>/dev/null \
  | jq -r 'if .protected == true then "true" elif .protected == false then "false" else empty end' 2>/dev/null)" || protected=""
[ "$protected" != true ] || keep protected
[[ "$(printf '%s' "$ref" | tr '[:upper:]' '[:lower:]')" =~ ^(release|releases|rel)([-/_.]|$) ]] && keep release-name
[ "$protected" = false ] || keep unreadable
exit 1
