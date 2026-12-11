#!/usr/bin/env bash
# .github/scripts/run-bats.sh — run bats in parallel with a bounded job count (T20261016-393753).
#
# Usage: run-bats.sh <bats args/files...>   (e.g. run-bats.sh tests/*.bats)
#
# Job count (one place, used by CI and local runs):
#   BATS_JOBS=<n>       explicit; still clamped to the hard cap unless BATS_JOBS_FORCE=1
#   CI=true             4 jobs (the 4-core public runner)
#   local default       min(cpus/2, ram_mb/BATS_JOB_MB, 4), floor 1 (a laptop must stay usable)
# CI=true also exports CCXP_LOCK_WAIT_SCALE=6 (lock wait deadline and stale age x6) unless already set.
# Inputs for tests/mocking: BATS_CPUS, BATS_RAM_MB; budget per job: BATS_JOB_MB (default 768).
# No memory watchdog: the RAM-bounded count is the guard; macOS has no reliable per-process
# memory cap (no cgroups, ulimit -v ignored), and free-page counters mislead there.
set -euo pipefail

BATS_HARD_CAP=4

function bats-cpus() {
  echo "${BATS_CPUS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 1)}"
}

function bats-ram-mb() {
  if [[ -n "${BATS_RAM_MB:-}" ]]; then echo "$BATS_RAM_MB"; return; fi
  if [[ -r /proc/meminfo ]]; then
    awk '/^MemTotal:/ { print int($2 / 1024) }' /proc/meminfo
  else
    echo $(( $(sysctl -n hw.memsize 2>/dev/null || echo 4294967296) / 1048576 ))
  fi
}

function bats-jobs() {
  local jobs cpus ram budget="${BATS_JOB_MB:-768}"
  if [[ -n "${BATS_JOBS:-}" ]]; then
    [[ "$BATS_JOBS" =~ ^[1-9][0-9]*$ ]] || { echo "run-bats: BATS_JOBS must be a positive integer" >&2; return 2; }
    jobs="$BATS_JOBS"
    [[ "${BATS_JOBS_FORCE:-}" == 1 ]] || (( jobs <= BATS_HARD_CAP )) || jobs="$BATS_HARD_CAP"
  elif [[ "${CI:-}" == true ]]; then
    jobs="$BATS_HARD_CAP"
  else
    cpus="$(bats-cpus)"; ram="$(bats-ram-mb)"
    jobs=$(( cpus / 2 ))
    (( ram / budget >= jobs )) || jobs=$(( ram / budget ))
    (( jobs <= BATS_HARD_CAP )) || jobs="$BATS_HARD_CAP"
  fi
  (( jobs >= 1 )) || jobs=1
  echo "$jobs"
}

function run-bats() {
  local jobs
  # Lock waits (_session/lock.sh) stretch under parallel load: widen their deadline and stale age on CI (T20261120-160823).
  [[ "${CI:-}" != true ]] || export CCXP_LOCK_WAIT_SCALE="${CCXP_LOCK_WAIT_SCALE:-6}"
  jobs="$(bats-jobs)"
  if (( jobs > 1 )) && command -v parallel >/dev/null 2>&1; then
    echo "run-bats: --jobs $jobs" >&2
    bats --jobs "$jobs" "$@"
  else
    echo "run-bats: serial (jobs=$jobs, parallel $(command -v parallel >/dev/null 2>&1 && echo present || echo missing))" >&2
    bats "$@"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  run-bats "$@"
fi
