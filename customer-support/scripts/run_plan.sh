#!/usr/bin/env bash
# run_plan.sh — read-only planner for `/customer-support run <issue-ref>`
# (T20261211-242009; design: dev/docs/customer-support-run-design.md).
# Pure: durable facts in as flags, `NEXT=<step> REASON=<text>` out. No gh,
# no network, no writes — the caller (run.md) gathers the facts, executes the
# step, then re-plans. Also serves `run --plan`.
#
# Usage:
#   run_plan.sh --label <status label|none> [--kind issue|pr|non-support]
#               [--issue-state open|closed] [--task none|open|done]
#               [--pr none|open|merged] [--evidence none|ok]
#               [--draft none|unapproved|approved] [--marker yes|no]
#               [--awaiting-customer yes|no]
#               [--customer-comment-after-delivery yes|no]
#
# Steps (NEXT=): stop, intake, triage, start, drive, evidence, draft,
#   await-approval, deliver, done, report-blocked, report-needs-upstream,
#   report-awaiting-customer, report-premature-delivery,
#   report-unmarked-delivery, report-customer-comment.
# Never planned (by design): accept, reject, close, request-confirm, sweep.
# Exit: 0 plan printed, 2 bad usage.
set -euo pipefail

_CS_RP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./label_names.sh
source "${_CS_RP_DIR}/label_names.sh"

_cs-rp-out() { echo "NEXT=$1 REASON=$2"; }

_cs-rp-enum() { # <flag> <value> <allowed...>
  local flag="$1" v="$2" a
  shift 2
  for a in "$@"; do [[ "$v" == "$a" ]] && return 0; done
  echo "error: ${flag} must be one of: $* (got '${v}')" >&2
  return 2
}

cs-run-plan() {
  local label="" kind=issue istate=open task=none pr=none evidence=none
  local draft=none marker=no awaiting=no custcomment=no
  while [[ $# -gt 0 ]]; do
    [[ $# -ge 2 ]] || { echo "error: $1 needs a value" >&2; return 2; }
    case "$1" in
      --label) label="$2" ;;
      --kind) kind="$2" ;;
      --issue-state) istate="$2" ;;
      --task) task="$2" ;;
      --pr) pr="$2" ;;
      --evidence) evidence="$2" ;;
      --draft) draft="$2" ;;
      --marker) marker="$2" ;;
      --awaiting-customer) awaiting="$2" ;;
      --customer-comment-after-delivery) custcomment="$2" ;;
      *) echo "error: unknown flag '$1'" >&2; return 2 ;;
    esac
    shift 2
  done
  [[ -n "$label" ]] || { echo "error: --label required (a status label, or 'none')" >&2; return 2; }
  _cs-rp-enum --kind "$kind" issue pr non-support || return 2
  _cs-rp-enum --issue-state "$istate" open closed || return 2
  _cs-rp-enum --task "$task" none open "done" || return 2
  _cs-rp-enum --pr "$pr" none open merged || return 2
  _cs-rp-enum --evidence "$evidence" none ok || return 2
  _cs-rp-enum --draft "$draft" none unapproved approved || return 2
  _cs-rp-enum --marker "$marker" yes no || return 2
  _cs-rp-enum --awaiting-customer "$awaiting" yes no || return 2
  _cs-rp-enum --customer-comment-after-delivery "$custcomment" yes no || return 2

  # Not ours to touch: change nothing.
  if [[ "$kind" == pr ]]; then
    _cs-rp-out stop "reference is a pull request, not a support issue"; return 0
  elif [[ "$kind" == non-support ]]; then
    _cs-rp-out stop "not a support issue"; return 0
  elif [[ "$istate" == closed ]]; then
    _cs-rp-out stop "issue is closed"; return 0
  fi

  local cur
  cur=$(cs-label-canon "$label")
  local work_done=no
  [[ "$task" == "done" || "$pr" == merged ]] && work_done=yes

  case "$cur" in
    "$CS_L_WONTFIX"|"$CS_L_DUPLICATE")
      _cs-rp-out stop "terminal status ${cur}" ;;
    "$CS_L_BLOCKED")
      _cs-rp-out report-blocked "status is ${cur}; run does not unblock" ;;
    "$CS_L_NEEDS_UPSTREAM")
      _cs-rp-out report-needs-upstream "status is ${cur}; waiting on upstream" ;;
    none|"$CS_L_NEW"|"$CS_L_TRIAGED"|"$CS_L_IN_PROGRESS")
      if [[ "$awaiting" == yes ]]; then
        _cs-rp-out report-awaiting-customer "customer clarification pending"
      elif [[ "$task" == none ]]; then
        _cs-rp-out intake "no backing task (source-url dedup finds none)"
      elif [[ "$cur" == none || "$cur" == "$CS_L_NEW" ]]; then
        _cs-rp-out triage "task exists, issue not triaged yet (label only, no task comment)"
      elif [[ "$cur" == "$CS_L_TRIAGED" ]]; then
        _cs-rp-out start "triaged with a task: claim and start"
      elif [[ "$work_done" == no ]]; then
        _cs-rp-out drive "in progress, task not done and no merged PR"
      elif [[ "$evidence" == none ]]; then
        _cs-rp-out evidence "work done, no verified artifact evidence"
      elif [[ "$draft" == none ]]; then
        _cs-rp-out draft "evidence verified, no customer reply draft"
      elif [[ "$draft" == unapproved ]]; then
        _cs-rp-out await-approval "draft not approved (or changed since approval)"
      else
        _cs-rp-out deliver "evidence verified and draft approved"
      fi ;;
    "$CS_L_DELIVERED")
      if [[ "$marker" == no ]]; then
        if [[ "$evidence" == ok ]]; then
          _cs-rp-out report-unmarked-delivery "delivered without the cs-delivered marker (not delivered by run)"
        else
          _cs-rp-out report-premature-delivery "delivered label without cs-delivered marker or verified evidence; never self-reported"
        fi
      elif [[ "$custcomment" == yes ]]; then
        _cs-rp-out report-customer-comment "customer commented after delivery; report, do not close"
      else
        _cs-rp-out "done" "delivered with marker; awaiting support team"
      fi ;;
    *)
      echo "error: unrecognised status label '${label}'" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  cs-run-plan "$@"
fi
