#!/usr/bin/env bash
# action-plan.sh --class CLASS --confidence CONF [options] — the /rca step 6
# gating matrix as a plan: one line per action, on stdout. It only DECIDES
# which actions apply; it runs, posts and writes nothing. Classifying the
# failure (and judging Confirmed vs Unconfirmed) stays with the caller.
#
#   --class CLASS        our-code | upstream | configuration | transient |
#                        infrastructure (case-insensitive; "Our code" works too)
#   --confidence CONF    confirmed | unconfirmed
#   --kb-task-open [ID]  step 3.5 found an open task for this failure (only
#                        valid with confirmed); ID (T<id>) is echoed on TOP
#   --recent N           transient only (required unless --kb-task-open): how many times this failure
#                        happened in the last 7 days, this run included
#   --retry-result R     infrastructure only: pass | fail | pending (default
#                        pending = the retry has not finished yet)
#   --run-id N [--repo R] | --workflow-file F
#                        infrastructure only: what failed, for rerun-gate.sh. RETRY is
#                        printed only when it says the workflow may be run again;
#                        with neither, or with --no-rerun (read-only callers), never
#   --report-only        a caller that changes nothing: implies --no-rerun, and what would file
#                        or re-top prints as SUGGEST <command the person may type>
#
# Output (one action per line, KEY[ key=value]; lines are in execution order):
#   RETRY                    run the failed jobs again (rerun-gate.sh rerun)
#   ASK_OWNER reason=<text>  in place of RETRY: nothing is run again, name the run
#                            to the owner
#   TOP [id=T<id>]           re-top the open task (step 3.5); replaces TASK
#   TASK kind=fix            file the task (our code / upstream / configuration,
#                            transient at 3+, infrastructure whose retry failed)
#   TASK kind=instrument     file the instrumentation task (unconfirmed)
#   PROMOTE                  /task queue <id> top promote + scheduled: stamp (steps 3-4)
#   NOTE reason=<text>       nothing to file
#   IF_RETRY_FAILS <action>  the same, but only once the retry has failed
# Exit: 0 ok, 2 usage / inconsistent inputs (nothing is printed).
set -uo pipefail

die() { echo "action-plan.sh: $1" >&2; exit 2; }

cls="" conf="" kb_open=0 kb_id="" recent="" retry="pending"
run_id="" repo="" wf_file="" no_rerun=0 report_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --class)       [ $# -ge 2 ] || die "--class needs a value"; cls="$2"; shift 2 ;;
    --confidence)  [ $# -ge 2 ] || die "--confidence needs a value"; conf="$2"; shift 2 ;;
    --recent)      [ $# -ge 2 ] || die "--recent needs a value"; recent="$2"; shift 2 ;;
    --retry-result) [ $# -ge 2 ] || die "--retry-result needs a value"; retry="$2"; shift 2 ;;
    --run-id)      [ $# -ge 2 ] || die "--run-id needs a value"; run_id="$2"; shift 2 ;;
    --repo)        [ $# -ge 2 ] || die "--repo needs a value"; repo="$2"; shift 2 ;;
    --workflow-file) [ $# -ge 2 ] || die "--workflow-file needs a value"; wf_file="$2"; shift 2 ;;
    --no-rerun)    no_rerun=1; shift ;;
    --report-only) report_only=1 no_rerun=1; shift ;;
    --kb-task-open)
      kb_open=1; shift
      if [ $# -gt 0 ] && [[ "$1" =~ ^T[0-9]{8}-[0-9]{6}$ ]]; then kb_id="$1"; shift; fi ;;
    *) die "unknown argument: $1" ;;
  esac
done

cls="$(printf '%s' "$cls" | tr '[:upper:] ' '[:lower:]-')"
conf="$(printf '%s' "$conf" | tr '[:upper:]' '[:lower:]')"
retry="$(printf '%s' "$retry" | tr '[:upper:]' '[:lower:]')"
case "$cls" in our-code|upstream|configuration|transient|infrastructure) ;; *) die "--class must be our-code|upstream|configuration|transient|infrastructure, got '$cls'" ;; esac
case "$conf" in confirmed|unconfirmed) ;; *) die "--confidence must be confirmed|unconfirmed, got '$conf'" ;; esac
case "$retry" in pass|fail|pending) ;; *) die "--retry-result must be pass|fail|pending, got '$retry'" ;; esac
[ "$kb_open" = 0 ] || [ "$conf" = confirmed ] || die "--kb-task-open needs --confidence confirmed (step 3.5 runs only on a confirmed KB match)"
if [ "$cls" = transient ]; then
  # an open KB task re-tops without the 3+ check, so the count is then optional
  if [ "$kb_open" = 1 ] && [ -z "$recent" ]; then recent=0
  else [[ "$recent" =~ ^[0-9]+$ ]] || die "--recent N (a count) is required for a transient failure"; fi
elif [ -n "$recent" ]; then
  die "--recent applies to transient failures only"
fi
[ "$cls" = infrastructure ] || [ "$retry" = pending ] || die "--retry-result applies to infrastructure failures only"

out=()
add() { out+=("$1"); }
# task_actions <prefix>: the file-a-task pair (or the re-top when step 3.5 found one)
task_actions() {
  local p="$1" kind="$2"
  if [ "$kb_open" = 1 ]; then
    add "${p}TOP${kb_id:+ id=$kb_id}"
  else
    add "${p}TASK kind=$kind"
    add "${p}PROMOTE"
  fi
}

fix_kind=fix
[ "$conf" = unconfirmed ] && fix_kind=instrument

case "$cls" in
  our-code|upstream|configuration)
    task_actions "" "$fix_kind" ;;
  transient)
    if [ "$kb_open" = 1 ]; then
      task_actions "" fix                      # the 3+ check no longer applies
    elif [ "$conf" = unconfirmed ]; then
      task_actions "" instrument               # unconfirmed always files
    elif [ "$recent" -ge 3 ]; then
      task_actions "" fix
    else
      add "NOTE reason=transient, fewer than 3 occurrences in the last 7 days"
    fi ;;
  infrastructure)
    # first of all: may it be run again at all? Only rerun-gate.sh says yes.
    gate="$(dirname "${BASH_SOURCE[0]}")/rerun-gate.sh"
    if [ "$no_rerun" = 1 ]; then verdict="rerun=owner reason=this caller re-runs nothing"
    elif [ -n "$wf_file" ]; then verdict="$(bash "$gate" file "$wf_file")"
    elif [ -n "$run_id" ]; then verdict="$(bash "$gate" run "$run_id" ${repo:+--repo "$repo"})"
    else verdict="rerun=owner reason=the workflow was not checked (no --run-id or --workflow-file)"
    fi
    if [ "$verdict" = "rerun=ok" ]; then
      add "RETRY"
    else
      add "ASK_OWNER reason=${verdict#rerun=owner reason=}"
      [ "$retry" != pending ] || retry=fail    # nothing is run again, so the failure stands
    fi
    if [ "$kb_open" = 1 ]; then
      task_actions "" fix
    elif [ "$retry" = fail ] || [ "$conf" = unconfirmed ]; then
      # a failed retry files the fix task; unconfirmed files the instrumentation
      # task whatever the retry did
      task_actions "" "$fix_kind"
    elif [ "$retry" = pass ]; then
      add "NOTE reason=retry passed, no task needed"
    else
      task_actions "IF_RETRY_FAILS " fix
    fi ;;
esac

if [ "$report_only" = 1 ]; then
  for line in "${out[@]}"; do
    case "$line" in
      "TOP id="*) echo "SUGGEST /task queue ${line#TOP id=} top" ;;
      TOP)        echo "SUGGEST /task queue <id> top" ;;
      TASK*)      echo "SUGGEST /task new (kind=${line#TASK kind=})" ;;
      PROMOTE)    ;;
      *)          echo "$line" ;;
    esac
  done
  exit 0
fi
printf '%s\n' "${out[@]}"
