#!/usr/bin/env bash
# rerun-gate.sh — may a failed workflow run be run again without the owner's word? (T20261230-292643)
# The one place in the suite that re-runs a workflow. A run that releases, publishes, tags, deploys or
# promotes is never run again by a skill, and in doubt a run counts as one.
#
#   rerun-gate.sh file <workflow.yml>                     classify a workflow file (local, no network)
#   rerun-gate.sh run <run-id> [--repo owner/repo]        classify a run from its workflow file (two reads)
#   rerun-gate.sh rerun <run-id> [--repo owner/repo]      the same, then run the failed jobs again only if ok
#
# stdout: `rerun=ok` (exit 0) or `rerun=owner reason=<text>` (exit 10, nothing was run). Exit 2 usage,
# 1 the rerun itself failed.
# A run is `ok` only when its workflow file shows all of, as literal text: a top-level `permissions:`
# block, every permissions entry `read` or `none`; every `runs-on` a known GitHub label (a matrix or
# other expression is not one); no `environment:`, no use of `secrets` but GITHUB_TOKEN, no reusable
# workflow, and no release, publish, deploy, promote, tag or push wording (full-line comments aside).
set -uo pipefail

usage() { echo "usage: rerun-gate.sh file <workflow.yml> | run|rerun <run-id> [--repo owner/repo]" >&2; exit 2; }
owner() { printf 'rerun=owner reason=%s\n' "$1"; exit 10; }

OUTWARD_WORDS='release|publish|deploy|promot|upload-?archives|wrangler|(^|[^a-z0-9_])tags?([^a-z0-9_]|$)'
OUTWARD_STEPS='(git([[:space:]]+-c[[:space:]]+[^[:space:]]+)*|helm|gem|oras|docker([[:space:]]+(image|compose|manifest))?|podman)[[:space:]]+push|--push([^a-z-]|$)|build-push-action|twine[[:space:]]+upload|terraform[[:space:]]+apply|kubectl|aws[[:space:]]+s3[[:space:]]+(cp|sync)|gh[[:space:]]+workflow[[:space:]]+run|/dispatches|curl[^|;&]*[[:space:]](-t|--upload-file)|(^|[^a-z0-9_-])(scp|rsync)[[:space:]]'
GITHUB_LABEL='^(ubuntu-latest|ubuntu-[0-9]{2}\.04(-arm)?|windows-latest|windows-[0-9]{4}|windows-11-arm|macos-latest|macos-[0-9]{2}(-large|-xlarge|-intel)?)$'

# rg_permissions_read_only <text>: every permissions entry, inline or a block, is read or none. Any
# other form (a write, an expression, an alias, a value on the next line) is not read-only.
rg_permissions_read_only() {
  awk '
    { line = $0; sub(/[ \t]+#.*$/, "", line) }
    block {
      if (line ~ /^[ \t]*$/) next
      match(line, /[^ \t]/)
      if (RSTART - 1 > base) {
        if (line !~ /^[ \t]*[a-z-]+:[ \t]*(read|none)[ \t]*$/) bad = 1
        next
      }
      block = 0
    }
    match(line, /permissions:/) {
      rest = substr(line, RSTART + RLENGTH)
      gsub(/^[ \t]+|[ \t]+$/, "", rest)
      match(line, /[^ \t]/); base = RSTART - 1
      if (rest == "") block = 1
      else if (rest !~ /^(read-all|[{][}]|[{][ \t]*[a-z-]+:[ \t]*(read|none)([ \t]*,[ \t]*[a-z-]+:[ \t]*(read|none))*[ \t]*[}])$/) bad = 1
    }
    END { exit bad }' <<<"$1"
}

# rg_runners <text>: one line per runs-on label; "?" where no literal label follows.
rg_runners() {
  awk '{ n = split($0, part, "runs-on:"); for (i = 2; i <= n; i++) print part[i] }' <<<"$1" |
    sed -E 's/[[:space:]]#.*$//; s/^[[:space:]]+//; s/^(\[[^]]*)\].*$/\1/; /^\[/!s/[,}].*$//; s/^\[//; s/[[:space:]]+$//; s/^$/?/' |
    awk '{ n = split($0, item, ","); for (i = 1; i <= n; i++) { gsub(/^[ \t]+|[ \t]+$/, "", item[i]); print item[i] } }'
}

# rg_classify <file>: prints the verdict and exits.
rg_classify() {
  local f="$1" body rest label labels
  [ -r "$f" ] && [ -s "$f" ] || owner "the workflow file cannot be read"
  # quotes and a space before a colon change nothing in YAML, so they are dropped before matching
  body="$(tr -d "\r\"'" < "$f" | grep -vE '^[[:space:]]*#' | sed -E 's/[[:space:]]+:([[:space:]]|$)/:\1/g')"
  has() { grep -qiE -- "$1" <<<"$body"; }
  has '^jobs:' || owner "no jobs in the workflow file"
  has '^permissions:' || owner "no top-level permissions block, so what its token may do is unknown"
  rg_permissions_read_only "$body" || owner "its permissions include more than read"
  has 'write-all|:[[:space:]]*write([^a-z-]|$)' && owner "its permissions include write"
  has '(^|[^a-z0-9_])environment:' && owner "a job uses a deployment environment"
  has 'uses:.*\.github/workflows/' && owner "it calls a reusable workflow that was not read"
  rest="$(sed -E 's/secrets\.GITHUB_TOKEN([^A-Za-z0-9_]|$)/\1/g' <<<"$body")"
  grep -qiE '(^|[^a-z0-9_-])secrets([^a-z0-9_-]|$)' <<<"$rest" && owner "it uses a secret"
  labels="$(rg_runners "$body")"
  [ -n "$labels" ] || owner "no runner is named"
  while IFS= read -r label; do
    [[ "$label" =~ $GITHUB_LABEL ]] || owner "runner '$label' is not a known GitHub-hosted label"
  done <<<"$labels"
  has "$OUTWARD_WORDS" && owner "its file speaks of release, publish, deploy, promote or tag"
  has "$OUTWARD_STEPS" && owner "a step pushes, uploads or deploys"
  echo "rerun=ok"
  exit 0
}

# rg_run <run-id> <repo>: fetches the run's workflow file at the run's commit and classifies it.
rg_run() {
  local id="$1" repo="$2" meta path sha event name tmp rc
  meta="$(gh api "repos/$repo/actions/runs/$id" --jq '[.path, .head_sha, .event, .name] | @tsv' 2>/dev/null)" \
    || owner "run $id cannot be read"
  IFS=$'\t' read -r path sha event name <<<"$meta"
  path="${path%%@*}"
  case "$path" in .github/workflows/*) ;; *) owner "run $id has no workflow file" ;; esac
  [ -n "$sha" ] || owner "run $id has no commit"
  # pull_request_target runs the base branch's file, which is not the one at head_sha
  case "$event" in release|deployment|deployment_status|pull_request_target) owner "the run was started by a $event event" ;; esac
  grep -qiE -- "$OUTWARD_WORDS" <<<"$name" && owner "the run is named '$name'"
  tmp="$(mktemp)" || owner "no temporary file"
  if gh api "repos/$repo/contents/$path?ref=$sha" -H 'Accept: application/vnd.github.raw+json' > "$tmp" 2>/dev/null; then
    ( rg_classify "$tmp" ); rc=$?
    rm -f "$tmp"
    exit "$rc"
  fi
  rm -f "$tmp"
  owner "$path cannot be read at the run's commit"
}

mode="${1:-}"; [ $# -gt 0 ] && shift
case "$mode" in
  file)
    [ $# -eq 1 ] || usage
    rg_classify "$1" ;;
  run|rerun)
    id="" repo=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --repo) [ $# -ge 2 ] || usage; repo="$2"; shift 2 ;;
        *) [ -z "$id" ] || usage; id="$1"; shift ;;
      esac
    done
    [[ "$id" =~ ^[0-9]+$ ]] || usage
    [ -n "$repo" ] || repo="$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)"
    [ -n "$repo" ] || owner "the repository of run $id is unknown"
    out="$(rg_run "$id" "$repo")"; rc=$?
    printf '%s\n' "$out"
    [ "$rc" -eq 0 ] || exit "$rc"
    [ "$mode" = run ] || gh run rerun "$id" --repo "$repo" --failed >&2 || exit 1 ;;
  *) usage ;;
esac
