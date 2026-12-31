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
# A run is `ok` only when its workflow file shows all of: a top-level `permissions:` block with no write,
# GitHub-hosted runners, no `environment:`, no secret but GITHUB_TOKEN, no reusable workflow, and no
# release, publish, deploy, promote or tag wording (full-line comments aside).
set -uo pipefail

usage() { echo "usage: rerun-gate.sh file <workflow.yml> | run|rerun <run-id> [--repo owner/repo]" >&2; exit 2; }
owner() { printf 'rerun=owner reason=%s\n' "$1"; exit 10; }

OUTWARD_WORDS='release|publish|deploy|promot|(^|[^a-z0-9_])tags?([^a-z0-9_]|$)'
OUTWARD_STEPS='(git|helm|gem)[[:space:]]+push|docker[[:space:]]+(image[[:space:]]+)?push|build-push-action|twine[[:space:]]+upload|terraform[[:space:]]+apply|kubectl|aws[[:space:]]+s3[[:space:]]+(cp|sync)|gh[[:space:]]+workflow[[:space:]]+run'

# rg_classify <file>: prints the verdict and exits.
rg_classify() {
  local f="$1" body label
  [ -r "$f" ] && [ -s "$f" ] || owner "the workflow file cannot be read"
  body="$(tr -d '\r' < "$f" | grep -vE '^[[:space:]]*#')"
  has() { grep -qiE -- "$1" <<<"$body"; }
  has '^jobs:' || owner "no jobs in the workflow file"
  has '^permissions:' || owner "no top-level permissions block, so what its token may do is unknown"
  has 'write-all|:[[:space:]]*write([^a-z-]|$)' && owner "its permissions include write"
  has '(^|[^a-z0-9_])environment[[:space:]]*:' && owner "a job uses a deployment environment"
  has 'uses:.*\.github/workflows/' && owner "it calls a reusable workflow that was not read"
  has 'secrets[[:space:]]*:[[:space:]]*inherit|secrets\[' && owner "it passes secrets on"
  grep -ioE 'secrets\.[a-z0-9_]+' <<<"$body" | grep -qivx 'secrets\.GITHUB_TOKEN' && owner "it uses a secret"
  has 'self-hosted' && owner "it runs on a self-hosted runner"
  while IFS= read -r label; do
    case "$label" in
      ''|ubuntu-*|windows-*|macos-*|'${{'*) ;;
      *) owner "runner '$label' is not a GitHub-hosted label" ;;
    esac
  done < <(sed -nE 's/^[[:space:]]*runs-on:[[:space:]]*([^#]*[^#[:space:]])?.*/\1/p' <<<"$body" | tr -d "\"'[]" | tr ',' '\n' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')
  has "$OUTWARD_WORDS" && owner "its file speaks of release, publish, deploy, promote or tag"
  has "$OUTWARD_STEPS" && owner "a step pushes, uploads or deploys"
  echo "rerun=ok"
  exit 0
}

# rg_run <run-id> <repo>: fetches the run's workflow file at the run's commit and classifies it.
rg_run() {
  local id="$1" repo="$2" meta path sha event name tmp
  meta="$(gh api "repos/$repo/actions/runs/$id" --jq '[.path, .head_sha, .event, .name] | @tsv' 2>/dev/null)" \
    || owner "run $id cannot be read"
  IFS=$'\t' read -r path sha event name <<<"$meta"
  path="${path%%@*}"
  case "$path" in .github/workflows/*) ;; *) owner "run $id has no workflow file" ;; esac
  [ -n "$sha" ] || owner "run $id has no commit"
  case "$event" in release|deployment|deployment_status) owner "the run was started by a $event event" ;; esac
  grep -qiE -- "$OUTWARD_WORDS" <<<"$name" && owner "the run is named '$name'"
  tmp="$(mktemp)" || owner "no temporary file"
  trap 'rm -f "$tmp"' EXIT
  gh api "repos/$repo/contents/$path?ref=$sha" -H 'Accept: application/vnd.github.raw+json' > "$tmp" 2>/dev/null \
    || owner "$path cannot be read at the run's commit"
  rg_classify "$tmp"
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
