#!/usr/bin/env bash
# routine-native-plan.sh [--repo DIR]
#
# Paper demo of T20261207-321460 (dev/docs/2026-12-11-native-scheduled-tasks-spike.md): prints, per merged routine,
# what a native Claude Code scheduled task would look like (cron line, venue, gaps). DRY RUN ONLY: it reads the
# routine config through routine-due.sh and prints text; it never creates a schedule, never calls /schedule or /loop,
# and never writes a file. Nothing in routine-due.sh changes.
set -euo pipefail

_RN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=routine-due.sh
# shellcheck source-path=SCRIPTDIR
. "$_RN_DIR/routine-due.sh"

# 1,2,..,7 (Mon..Sun) -> cron day-of-week list (Sunday is 0)
function rn-dow() {
  local d out=""
  for d in ${1//,/ }; do out+="${out:+,}$((d % 7))"; done
  echo "$out"
}

# one TSV row -> one plan line. Fields: name kind at secs days once nb na tz scope also from usage
function rn-line() {
  local name kind at secs days once _nb _na tz scope also from usage dow hm month="*" gaps=""
  IFS=$'\t' read -r name kind at secs days once _nb _na tz scope also from usage <<<"$1"
  # no `at` means no time gate; 09:00 below is only a placeholder the owner must pick
  hm="${at/#-/09:00}"
  [ "$at" != - ] || gaps+="no time gate in routine-due.sh, 09:00 is a placeholder; "
  dow="$(rn-dow "$days")"
  if [ "$kind" = every ]; then
    if ((secs < 3600)); then
      echo "$name: every ${secs}s -> /loop or desktop task only (cloud minimum is 1 hour); GAP: not_before/not_after and days windows have no native form"
    else
      echo "$name: every ${secs}s -> cloud or desktop cron; GAP: not_before/not_after and days windows have no native form"
    fi
    return 0
  fi
  [ "$days" = "1,2,3,4,5,6,7" ] || [ "$once" != week ] || gaps+="catch-up days (${dow}) would fire every listed day, not once per week; "
  [ "$once" != week ] || gaps+="once_per week needs the persona's done-marker to skip a repeat; "
  if [ "$once" = quarter ]; then
    month="1,4,7,10"
    gaps+="once_per quarter would fire every listed day of the quarter's first month and never later: it needs the persona's done-marker; "
  fi
  [ "$from" = - ] || gaps+="from ${from} (not before that date) has no native form; "
  [ "$usage" = - ] || gaps+="usage ${usage} (wait in AMBER or RED) has no native equivalent; "
  [ "$also" = - ] || gaps+="also_claims ${also} (companion routine) has no native equivalent; "
  [ "$tz" = - ] || gaps+="tz ${tz}: cloud cron is UTC unless CRON_TZ= is given; "
  [ "$scope" = repo ] && gaps+="scope repo: cloud runs a fresh clone, desktop needs the folder; "
  echo "$name: cron '${hm#*:} ${hm%%:*} * ${month} ${dow}' (desktop: machine local time; cloud: UTC unless CRON_TZ=; routine-due.sh itself uses the routine tz, default America/Chicago) -> prompt '$(rn-steps "$name")'; GAP: ${gaps:-none}"
}

# the step prompt of the built-ins (custom routines need routine-due.sh show)
function rn-steps() {
  case "$1" in standup) echo "/ccxp" ;; ipm) echo "/ipm" ;; retro) echo "/retro" ;; *) echo "(see: routine-due.sh show $1)" ;; esac
}

function routine-native-plan() {
  local repo="" top="" rows row
  if [ "${1:-}" = --repo ]; then repo="${2:?--repo needs a directory}"; shift 2; fi
  top="$(rd-repo-root "${repo:-.}")" || top=""
  rows="$(rt-config rows "$top")" || rows="$(rt-builtin-rows)"
  echo "DRY RUN: no schedule is created. Plan per routine:"
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    rn-line "$row"
  done <<<"$rows"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  routine-native-plan "$@"
fi
