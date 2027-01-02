#!/usr/bin/env bash
# _session/merge-slot.sh — merge one session slot folder into another (T20261213-256493). Run through `session.sh merge-slot`.
#
#   session.sh merge-slot <from> <into> [--dry-run]
#
# Moves every thread, Next, parked, done and queued row of <sessions>/<from>/ledger.json into <sessions>/<into>/ledger.json:
#   - Next and parked rows get new refs after <into>'s counters; the old ref stays on the row as an alias
#   - threads keep their slug (a slug <into> already has becomes <slug>-merged; the old slug stays <into>'s own thread); their `sN` aliases are
#     renumbered into <into>'s `s` counter, `nN`/`kN` aliases follow the renumbered rows; links to jobs are dropped (job numbers are
#     per ledger and would point at the wrong job)
#   - done rows are appended as they are (a closed row's ref is history, not a live handle)
#   - queued jobs are appended after <into>'s own, in their order, with their flags; a job number <into> has used gets the next free one,
#     and the saved prompt, acceptance checks and local tries are copied under the new number
#   - session/session_label stamps are removed; <into>'s own rows, counters and running jobs are kept
# Safety: refuses when <from> has running jobs, a queued job that cannot be read or whose saved prompt is gone, is a live session's anchor (or this session's CCXP_SESSION), is <into> itself, or was
# already merged (marker <from>/.merged-into). Takes both ledger locks (sorted, so two merges cannot deadlock), then copies both ledgers to
# <ledger>.bak-merge-<UTC>-<pid> BEFORE writing, writes <into> atomically, re-renders its ledger.md, and verifies the result (row counts,
# every old ref reachable, counters not below any ref). On a failed check the backup path is printed (restore: cp -p <backup> <ledger>).
# The source folder is left in place, unchanged except the .merged-into marker, for the owner to trash. --dry-run prints the plan
# (counts and the old -> new ref map) and writes nothing. A missing <into> folder is created.
#
# Sourceable (no side effects at source time); bash 3.2 safe.
set -uo pipefail

_MS_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session.sh
. "$_MS_HERE/session.sh"
_MS_LEDGER_SH="$_MS_HERE/../hud/scripts/ledger.sh"

function ms_err() { echo "merge-slot: $*" >&2; }

# ms_merge_jq: stdin = <into> ledger JSON, --slurpfile S = <from> ledger; prints {merged, report}
function ms_merge_jq() { # <from-ledger> <now> <into-prompts-dir>
  jq -c --slurpfile S "$1" --arg now "$2" --arg P "${CCXP_PROFILE_DIR:-}" --arg fp "$(dirname "$1")/prompts" --arg ip "$3" '
    def num($p): (ltrimstr($p) | tonumber? // 0);
    def uniq($s; $used): if ($used | index($s)) == null then $s else uniq($s + "-m"; $used) end;
    def stored: if $P != "" and startswith(($P | rtrimstr("/")) + "/") then "${CLAUDE_CONFIG_DIR}/" + ltrimstr(($P | rtrimstr("/")) + "/") else . end;
    $S[0] as $L | . as $B
    | ($B.ref_counters // {}) as $bc
    | ([($bc.n // 0)] + [($B.next // [])[] | select(type == "object") | .ref | strings | num("n")] | max) as $n0
    | ([($bc.k // 0)] + [($B.parked // [])[] | select(type == "object") | .id | strings | num("k")] | max) as $k0
    | ([($bc.s // 0)] + [($B.aliases // {}) | keys[] | select(startswith("s")) | num("s")] | max) as $s0
    | ([($L.next // [])[] | select(type == "object" and (.ref | strings))]) as $ln
    | ([($L.parked // [])[] | select(type == "object" and (.id | strings))]) as $lk
    | ([($L.done // [])[] | select(type == "object")]) as $ld
    | ([($L.threads // [])[] | select(type == "object" and (.slug | strings))]) as $lt
    | ([($L.queued // [])[] | select(type == "object" and (.job | numbers))]) as $lq
    | (((($L.next // []) | length) - ($ln | length)) + ((($L.parked // []) | length) - ($lk | length)) + ((($L.done // []) | length) - ($ld | length))
       + ((($L.threads // []) | length) - ($lt | length)) + ([($L.unread // {})[]? | length] | add // 0)) as $left
    | ([($B.running // [])[]?, ($B.queued // [])[]?] | map(.job? | numbers)) as $used
    | (([($B.lifetime_jobs | numbers // 0), ($L.lifetime_jobs | numbers // 0), $lq[].job] + $used) | max) as $j0
    | (reduce $lq[] as $q ({last: $j0, list: []};
        if $q.job > ($B.lifetime_jobs | numbers // 0) and ($used | index($q.job)) == null then .list += [{old: $q.job, new: $q.job, row: $q}]
        else .last += 1 | .list += [{old: $q.job, new: .last, row: $q}] end) | .list) as $qm
    | ($qm | map(. as $m | (($m.row.prompt // "") | if startswith("${CLAUDE_CONFIG_DIR}/") and $P != "" then ($P | rtrimstr("/")) + "/" + ltrimstr("${CLAUDE_CONFIG_DIR}/") else . end) as $src
        | {old: $m.old, new: $m.new, src: $src, dst: (if $src == $fp + "/" + ($m.old | tostring) + ".md" then $ip + "/" + ($m.new | tostring) + ".md" else "" end)})) as $jobs
    | ($ln | to_entries | map({old: .value.ref, new: ("n" + (($n0 + .key + 1) | tostring)), row: .value})) as $nm
    | ($lk | to_entries | map({old: .value.id, new: ("k" + (($k0 + .key + 1) | tostring)), row: .value})) as $km
    | (reduce $lt[] as $t ({used: [($B.threads // [])[] | select(type == "object") | .slug], list: []};
        (if (.used | index($t.slug)) == null then $t.slug else uniq($t.slug + "-merged"; .used) end) as $ns
        | .used += [$ns] | .list += [{old: $t.slug, new: $ns, row: $t}]) | .list) as $tm
    | ($tm | map(.old)) as $told
    | ([($L.aliases // {}) | to_entries[] | select(.value as $v | $told | index($v)) | select(.key | startswith("s"))] | sort_by(.key | num("s"))) as $sa
    | ($sa | to_entries | map({old: .value.key, new: ("s" + (($s0 + .key + 1) | tostring)), slug: .value.value})) as $sm
    | ([($L.aliases // {}) | to_entries[] | select(.value as $v | $told | index($v)) | select(.key | startswith("s") | not)]) as $oa
    | ([($B.next // [])[]? | .ref | strings] + [($B.parked // [])[]? | .id | strings]) as $live
    | def mapref($r): ([$nm[] | select(.old == $r) | .new][0]) // ([$km[] | select(.old == $r) | .new][0]) // $r;
    def tnew($s): [$tm[] | select(.old == $s) | .new][0];
    def alias($old; $new): if $old == $new then . else .aliases = (((.aliases // []) + [$old]) | unique) end;
    def strip: del(.session, .session_label);
    ($nm | map(. as $m | $m.row | strip | .ref = $m.new | alias($m.old; $m.new))) as $n1
    | ($km | map(. as $m | $m.row | strip | .id = $m.new | alias($m.old; $m.new))) as $k1
    | ($tm | map(. as $m | $m.row | strip | .slug = $m.new
        | (if (.question_ref // "") != "" then .question_ref = (mapref(.question_ref) as $q | if $q == .question_ref and ($live | index($q)) != null then "" else $q end) else . end)
        | .links = ((.links // {}) + {jobs: []}))) as $t1
    | (($B.aliases // {}) | keys) as $bk
    | ((($sm | map({key: .new, value: tnew(.slug)}))
        + ($oa | map({key: mapref(.key), value: tnew(.value), old: .key}) | map(select(.key as $k | ($bk | index($k) | not) and (.key != .old or ($live | index($k) | not)))) | map({key, value})))
       | from_entries) as $al
    | {merged: ($B
        | .running = (.running // []) | .next = ((.next // []) + $n1) | .parked = ((.parked // []) + $k1)
        | .done = ((.done // []) + ($ld | map(strip))) | .threads = ((.threads // []) + $t1)
        | .aliases = ((.aliases // {}) + $al)
        | (if ($qm | length) > 0 then .queued = ((.queued // []) + [range(0; $qm | length) as $i
             | $qm[$i].row | strip | .job = $qm[$i].new | if $jobs[$i].dst != "" then .prompt = ($jobs[$i].dst | stored) else . end]) else . end)
        | .schema = ([($B.schema | numbers // 4), ($L.schema | numbers // 4), 4] | max)
        | .updated_at = $now
        | .lifetime_jobs = ([($B.lifetime_jobs | numbers // 0), ($L.lifetime_jobs | numbers // 0), $qm[].new] | max)
        | .ref_counters = {n: ($n0 + ($nm | length)), s: ($s0 + ($sm | length)), k: ($k0 + ($km | length))}),
       report: ([$nm[] | "next " + .old + " -> " + .new] + [$km[] | "parked " + .old + " -> " + .new]
                + [$tm[] | "thread " + .old + " -> " + .new] + [$sm[] | "alias " + .old + " -> " + .new]
                + [$qm[] | "queued q\(.old) -> q\(.new)"]
                + [$left | select(. > 0) | "warning: \(.) row(s) that cannot be read stay in the source ledger; look there before you trash it"]
                + [($ld | length) as $c | select($c > 0) | "done " + ($c | tostring) + " row(s) appended"]),
       counts: {next: ($nm | length), parked: ($km | length), threads: ($tm | length), done: ($ld | length), queued: ($qm | length)},
       jobs: $jobs,
       oldrefs: ([$nm[] | {old, new}] + [$km[] | {old, new}])}
  '
}

# ms_verify <ledger> <before-json: counts of <into> before> <merge-json>: 0 when the written ledger holds what the merge promised
function ms_verify() {
  jq -e --argjson b "$2" --argjson m "$3" '
    . as $R
    | (.next | length) >= ($b.next + $m.counts.next) and (.parked | length) >= ($b.parked + $m.counts.parked)
    and (.threads | length) >= ($b.threads + $m.counts.threads) and (.done | length) >= ([$b.done + $m.counts.done, 20] | min)
    and ((.queued // []) | length) >= ($b.queued + $m.counts.queued)
    and ([$m.jobs[] | .new as $n | [($R.queued // [])[].job] | index($n) != null] | all)
    and ((.ref_counters.n // 0) >= ([.next[].ref | ltrimstr("n") | tonumber? // 0] | max // 0))
    and ((.ref_counters.k // 0) >= ([.parked[].id | ltrimstr("k") | tonumber? // 0] | max // 0))
    and ([$m.oldrefs[] | . as $o | (($o.old == $o.new) or ([($R.next[], $R.parked[]) | select(.ref == $o.new or .id == $o.new) | (.aliases // [])[] | select(. == $o.old)] | length > 0))] | all)
    and ([$m.threads_new[] | . as $s | ([$R.threads[].slug] | index($s)) != null] | all)' "$1" >/dev/null 2>&1
}

# A queued job moves only whole: a row this merge can read, with its saved prompt on disk.
function ms_queued_ok() { # <from-ledger> <from-slot>
  local bad n p
  bad="$(jq -r '(.queued // []) | if type != "array" then "x" else (map(select((type == "object" and (.job | type) == "number") | not)) | if length > 0 then "x" else empty end) end' "$1")"
  [[ -z "$bad" ]] || { ms_err "refused: $2 has a queued job that cannot be read; fix or remove it in $1 first"; return 1; }
  while IFS=$'\t' read -r n p; do
    [[ -n "$n" ]] || continue
    # shellcheck disable=SC2016 # the stored form is the literal text ${CLAUDE_CONFIG_DIR}
    [[ "$p" != '${CLAUDE_CONFIG_DIR}/'* || -z "${CCXP_PROFILE_DIR:-}" ]] || p="${CCXP_PROFILE_DIR%/}/${p#*/}"
    [[ -f "$p" && -r "$p" ]] || { ms_err "refused: queued r$n of $2 has no saved prompt (${p:-none}); restore the file or drop it: CCXP_LEDGER_FILE=$1 ledger.sh queue drop $n"; return 1; }
  done < <(jq -r '(.queued // [])[] | "\(.job)\t\(.prompt // "")"' "$1")
}

# The files that hang off a job number go along under the new one, before any row points at them. Never overwrites.
function ms_copy_job_files() { # <merge-json> <from-ledger> <into-ledger>
  local old new src dst ext from to
  while IFS=$'\t' read -r old new src dst; do
    [[ -n "$old" ]] || continue
    for ext in prompt checks tries; do
      if [[ "$ext" == prompt ]]; then from="$src"; to="$dst"; else from="$2.$ext/$old.json"; to="$3.$ext/$new.json"; fi
      [[ "$to" != "" && "$to" != - && -f "$from" ]] || continue
      ( umask 077; mkdir -p "$(dirname "$to")" ) || { ms_err "cannot create $(dirname "$to")"; return 1; }
      if [[ -e "$to" ]]; then cmp -s "$from" "$to" || { ms_err "$to exists and differs; not overwriting it"; return 1; }
      else cp -p "$from" "$to" || { ms_err "cannot copy $from to $to"; return 1; }; fi
    done
  done < <(jq -r '.jobs[] | [.old, .new, .src, (if .dst == "" then "-" else .dst end)] | @tsv' <<<"$1")
}

function ms_main() {
  local from="" into="" dry=0 a dir fslot islot ffile ifile lockA lockB ts rc=0 now base out holder first second
  for a in "$@"; do
    case "$a" in
      --dry-run) dry=1 ;;
      -*) echo "usage: session.sh merge-slot <from> <into> [--dry-run]" >&2; return 2 ;;
      *) if [[ -z "$from" ]]; then from="$a"; elif [[ -z "$into" ]]; then into="$a"; else echo "usage: session.sh merge-slot <from> <into> [--dry-run]" >&2; return 2; fi ;;
    esac
  done
  [[ -n "$from" && -n "$into" ]] || { echo "usage: session.sh merge-slot <from> <into> [--dry-run]" >&2; return 2; }
  command -v jq >/dev/null 2>&1 || { ms_err "jq is required"; return 2; }
  dir="$(session_dir)" || { ms_err "no sessions dir (set CCXP_PROFILE_DIR or CCXP_SESSIONS_DIR)"; return 2; }
  fslot="$(session_slot_name "$from")" && islot="$(session_slot_name "$into")" || { ms_err "bad slot name"; return 2; }
  [[ "$fslot" != "$islot" ]] || { ms_err "<from> and <into> are the same slot"; return 2; }
  ffile="$dir/$fslot/ledger.json"; ifile="$dir/$islot/ledger.json"
  [[ -d "$dir/$fslot" ]] || { ms_err "no such slot folder: $dir/$fslot"; return 2; }
  [[ ! -e "$dir/$fslot/.merged-into" ]] || { ms_err "$fslot was already merged ($(cat "$dir/$fslot/.merged-into" 2>/dev/null)); trash the folder"; return 3; }
  [[ -s "$ffile" ]] && jq -e 'type == "object"' "$ffile" >/dev/null 2>&1 || { ms_err "$ffile is missing, empty or not a ledger"; return 3; }
  if [[ -e "$ifile" ]]; then jq -e 'type == "object"' "$ifile" >/dev/null 2>&1 || { ms_err "$ifile is not a ledger (corrupt?); not touching it"; return 3; }; fi
  # refusals
  if [[ "$(jq '(.running // []) | length' "$ffile")" != 0 ]]; then
    ms_err "refused: $fslot has running jobs ($(jq -r '[(.running // [])[] | "r" + (.job | tostring)] | join(" ")' "$ffile")); finish or stop them first"; return 4
  fi
  ms_queued_ok "$ffile" "$fslot" || return 4
  if holder="$(session_anchor_holder "$fslot")"; then ms_err "refused: $fslot is the anchor of a live session ($holder)"; return 4; fi
  if [[ -n "${CCXP_SESSION:-}" && "$(session_slot_name "$CCXP_SESSION" 2>/dev/null)" == "$fslot" ]]; then
    ms_err "refused: $fslot is this session's own anchor (CCXP_SESSION)"; return 4
  fi
  now="$(session_iso)"; ts="$(date -u +%Y%m%dT%H%M%SZ)"
  echo "merge-slot: from=$ffile into=$ifile" >&2
  base='{}'; [[ -s "$ifile" ]] && base="$(jq -c . "$ifile")"
  if [[ "$dry" == 1 ]]; then
    out="$(ms_merge_jq "$ffile" "$now" "$dir/$islot/prompts" <<<"$base")" || { ms_err "could not build the merged ledger"; return 1; }
    jq -r '"merge-slot: dry run: " + (.counts | "\(.next) next, \(.parked) parked, \(.threads) thread(s), \(.done) done row(s), \(.queued) queued job(s) would move"), (.report[] | "  " + .)' <<<"$out"
    echo "merge-slot: dry run: nothing written" >&2
    return 0
  fi
  # both ledger locks, sorted by path
  lockA="$ffile.lock"; lockB="$ifile.lock"
  if [[ "$lockA" > "$lockB" ]]; then first="$lockB"; second="$lockA"; else first="$lockA"; second="$lockB"; fi
  lock_acquire "$first" 60 200 0.1 || { ms_err "could not lock $first"; return 1; }
  if ! lock_acquire "$second" 60 200 0.1; then lock_release "$first"; ms_err "could not lock $second"; return 1; fi
  ms_apply_locked; rc=$?
  lock_release "$second"; lock_release "$first"
  [[ "$rc" == 0 ]] || return "$rc"
  # render ledger.md through the real writer (a no-op counter set), then verify what is on disk
  CCXP_LEDGER_FILE="$ifile" bash "$_MS_LEDGER_SH" set-counter n "$(jq '.ref_counters.n' "$ifile")" >/dev/null 2>&1 || ms_err "warning: could not render $(dirname "$ifile")/ledger.md"
  if ! ms_verify "$ifile" "$MS_BEFORE" "$MS_OUT"; then
    ms_err "VERIFY FAILED for $ifile; backup of it: $MS_IBAK (restore: cp -p '$MS_IBAK' '$ifile'); source untouched"; return 5
  fi
  ( umask 077; printf '%s %s\n' "$islot" "$now" > "$dir/$fslot/.merged-into" ) 2>/dev/null || ms_err "warning: could not write the .merged-into marker"
  jq -r '"merge-slot: merged " + (.counts | "\(.next) next, \(.parked) parked, \(.threads) thread(s), \(.done) done row(s), \(.queued) queued job(s)"), (.report[] | "  " + .)' <<<"$MS_OUT"
  echo "merge-slot: verified. backups: $MS_FBAK and $MS_IBAK"
  echo "merge-slot: $fslot is left in place at $dir/$fslot; trash it when satisfied"
}

# ms_apply_locked: uses ffile ifile ts now base set by ms_main (dynamic scope); sets MS_OUT MS_BEFORE MS_FBAK MS_IBAK
function ms_apply_locked() {
  local tmp merged
  base='{}'; [[ -s "$ifile" ]] && base="$(jq -c . "$ifile")"   # re-read under the lock
  MS_FBAK="$ffile.bak-merge-$ts-$$"; MS_IBAK="$ifile.bak-merge-$ts-$$"
  cp -p "$ffile" "$MS_FBAK" || { ms_err "cannot back up $ffile"; return 1; }
  if [[ -s "$ifile" ]]; then cp -p "$ifile" "$MS_IBAK" || { ms_err "cannot back up $ifile"; return 1; }
  else ( umask 077; printf '{}\n' > "$MS_IBAK" ) || { ms_err "cannot write $MS_IBAK"; return 1; }; fi
  MS_BEFORE="$(jq -c '{next: ((.next // []) | length), parked: ((.parked // []) | length), threads: ((.threads // []) | length), done: ((.done // []) | length), queued: ((.queued // []) | length)}' <<<"$base")"
  MS_OUT="$(ms_merge_jq "$ffile" "$now" "$(dirname "$ifile")/prompts" <<<"$base")" && [[ -n "$MS_OUT" ]] || { ms_err "could not build the merged ledger; nothing written"; return 1; }
  MS_OUT="$(jq -c '. + {threads_new: (. as $o | $o.merged.threads | .[(length - $o.counts.threads):] | map(.slug))}' <<<"$MS_OUT")"
  merged="$(jq -c .merged <<<"$MS_OUT")"
  ( umask 077; mkdir -p "$(dirname "$ifile")" ) 2>/dev/null
  ms_copy_job_files "$MS_OUT" "$ffile" "$ifile" || { ms_err "nothing written to $ifile"; return 1; }
  tmp="$ifile.tmp$$"
  ( umask 077; printf '%s\n' "$merged" > "$tmp" ) 2>/dev/null && mv "$tmp" "$ifile" || { ms_err "cannot write $ifile"; return 1; }
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  ms_main "$@"
  exit $?
fi
