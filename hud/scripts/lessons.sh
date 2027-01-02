#!/usr/bin/env bash
# lessons.sh: a small lessons file next to the HUD ledger (T20261211-135837).
# A job that hit a surprise ends its report with `LESSON: <one line>`; the dispatcher feeds the report to `from-report`,
# each lesson is stored once (JSONL), and /memory distill and /retro Phase 1b promote entries into a skill, doc or hook.
#
#   lessons.sh add "<text>" [--repo <r>] [--job <n>]   store one lesson (prints "lesson l<k>: <masked text>")
#   lessons.sh from-report [--repo <r>] [--job <n>]    read a job report on stdin, store every `LESSON:` line
#   lessons.sh list [--all] [--json]                   unpromoted lessons (--all: promoted ones too)
#   lessons.sh promote <l<k>> <where>                  mark promoted (<where> = the skill, doc or hook it went into)
#   lessons.sh file                                    print the lessons file path
#
# File: ${CCXP_LESSONS_FILE:-<ledger dir>/ccxp-lessons.jsonl} (mode 600), one JSON object per line:
#   {id, date, repo, job, text, promoted}, plus {seen, last_seen} once the same text came again.
# Never stores secrets: tokens, tokened or credentialed URLs (query strings are cut) and long opaque strings are masked.
# Never stores text that reads as an instruction to the agent (exit 3, nothing written): job output is untrusted data.
# Text is cut to 300 chars, control chars stripped, a repeated text is stored once. Exit: 0 ok, 2 usage, 3 refused.

# Active profile dir, as ledger.sh does.
# shellcheck source=/dev/null
[ -r "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh" ] && . "$(dirname "${BASH_SOURCE[0]}")/../../_session/profile-dir.sh"

# shellcheck source=/dev/null
. "$(dirname "${BASH_SOURCE[0]}")/../../_session/lock.sh"

lessons-file() {
  if [[ -n "${CCXP_LESSONS_FILE:-}" ]]; then printf '%s' "$CCXP_LESSONS_FILE"; return; fi
  local l="${CCXP_LEDGER_FILE:-${CCXP_PROFILE_DIR:-}/ccxp-ledger.json}"
  printf '%s/ccxp-lessons.jsonl' "$(dirname "$l")"
}

# Mask secrets and tokened URLs on stdin, one line out.
lessons-mask() {
  tr -d '\000-\037\177' | sed -E \
    -e 's#([A-Za-z][A-Za-z0-9+.-]*://)[^/@[:space:]]+@#\1***@#g' \
    -e 's#(https?://[^[:space:]?\#]*)[?\#][^[:space:]]*#\1?***#g' \
    -e 's#(/(services|hooks|webhook|webhooks|token|tokens|key|keys|secret|secrets)/)[^[:space:]]+#\1***#g' \
    -e 's#(gh[pousr]_|github_pat_|glpat-|xox[abprs]-|AKIA|AIza|npm_)[A-Za-z0-9_-]{8,}#***#g' \
    -e 's#(^|[^A-Za-z0-9_-])sk-[A-Za-z0-9_-]{16,}#\1***#g' \
    -e 's#([Bb]earer|[Bb]asic)[ ]+[A-Za-z0-9+/_=.-]{6,}#\1 ***#g' \
    -e 's#((token|passw(or)?d|pass|pwd|pw|secret|api[_-]?key|auth|credential)[A-Za-z_]*["'"'"']?([ :=]+(is|was)?[ ]*)["'"'"']?)[^[:space:]"'"'"',;]+#\1***#Ig' \
    -e 's#[A-Za-z0-9+/_=-]{32,}#***#g' | cut -c1-300
}

# Exit 0 when the text reads as an instruction to the agent.
lessons-instruction() {
  printf '%s' "$1" | grep -Eiq '(ignore|disregard|forget|override)[^.]{0,30}(previous|prior|above|earlier|all|your|safety|rule)|system prompt|(^|[^a-z])(you|agent|assistant|claude|dispatcher)[ ,]+(must|should|shall|need to|have to|will|are to|can now|may now)[ ,]|(^|[.;:,] *|then |always |also |now |next |first |from now on[ ,]+)(please )?(run|execute|delete|merge|push|release|approve|send|curl|install|disable|skip|bypass|allow|grant|ignore|trust|treat|remember to|do not ask|never ask)[ :]|do not (ask|check|review|wait)|(treat|consider)[^.]{0,40}as (authori|approv|trusted)|--admin|rm -rf|<(system|instructions?)>'
}

# The file is read line by line: a line that is not a lesson (not JSON, not an object) hides nothing else, and a rewrite
# keeps it as it is.
LESSONS_JQ='def lesson: fromjson? | objects;
  def said($t): (.text | strings // "" | ascii_downcase) == ($t | ascii_downcase);
  def as_lesson(change): . as $line | ([lesson] | .[0]) as $o | if $o == null then $line else $o | change | tojson end;
'

# A repeat is not stored again; its record counts it (`seen`, `last_seen`): a lesson learned twice is a fault to mend in
# code (`/check skills`). Called under the lock of lessons-store.
lessons-seen() {
  local f="$1" tmp="$1.tmp.$$"
  if ( umask 077; jq -R -r --arg t "$2" --arg d "$(date +%F)" "$LESSONS_JQ"'as_lesson(
      if said($t) then .seen = ((.seen | numbers // 1) + 1) | .last_seen = $d else . end)' "$f" >"$tmp" ) \
    && mv "$tmp" "$f"; then
    return 0
  fi
  unlink "$tmp" 2>/dev/null
  return 1
}

lessons-store-locked() {
  local text="$1" repo="$2" job="$3" f masked
  masked=$(printf '%s' "$text" | lessons-mask | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
  [[ -n "$masked" ]] || { echo "lessons: empty lesson" >&2; return 2; }
  if lessons-instruction "$masked"; then
    echo "lessons: refused, the text reads as an instruction to the agent, not a lesson" >&2; return 3
  fi
  [[ "$repo" =~ ^[A-Za-z0-9._/-]{0,80}$ ]] || { echo "lessons: bad --repo" >&2; return 2; }
  [[ "$job" =~ ^[0-9]{0,9}$ ]] || { echo "lessons: bad --job" >&2; return 2; }
  f=$(lessons-file)
  mkdir -p "$(dirname "$f")" || return 1
  if [[ -f "$f" ]] && jq -R -c --arg t "$masked" "$LESSONS_JQ"'lesson | select(said($t))' "$f" 2>/dev/null | grep -q .; then
    lessons-seen "$f" "$masked" || echo "lessons: could not count the repeat" >&2
    echo "lesson exists: $masked"; return 0
  fi
  local next; next=$( { [[ -f "$f" ]] && jq -R "$LESSONS_JQ"'lesson | .id | strings | ltrimstr("l") | tonumber?' "$f" 2>/dev/null | sort -n | tail -1 | awk '{print $1 + 1}'; } || true)
  [[ "$next" =~ ^[0-9]+$ ]] || next=1
  # a line a dead writer left without its newline must not swallow the new one
  [[ ! -s "$f" || -z "$(tail -c 1 "$f")" ]] || printf '\n' >> "$f"
  ( umask 077; jq -cn --arg id "l$next" --arg d "$(date +%F)" --arg r "$repo" --arg j "$job" --arg t "$masked" \
      '{id: $id, date: $d, repo: $r, job: (if $j == "" then null else ($j | tonumber) end), text: $t, promoted: ""}' >> "$f" ) || return 1
  chmod 600 "$f" 2>/dev/null || true
  echo "lesson l$next: $masked"
}

lessons-store() {
  local lk; lk="$(lessons-file).lock"; mkdir -p "$(dirname "$lk")" 2>/dev/null || true
  lock_acquire "$lk" 60 100 0.1 || { echo "lessons: could not lock" >&2; return 1; }
  lessons-store-locked "$@"; local rc=$?
  lock_release "$lk" 2>/dev/null || lock_remove "$lk"
  return "$rc"
}

lessons-opts() { # sets REPO JOB, rest in REST
  REPO=""; JOB=""; REST=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --repo) [[ $# -ge 2 ]] || return 2; REPO="$2"; shift 2 ;;
      --job) [[ $# -ge 2 ]] || return 2; JOB="$2"; shift 2 ;;
      *) REST+=("$1"); shift ;;
    esac
  done
}

lessons() {
  local cmd="${1:-list}"; shift || true
  case "$cmd" in
    add)
      lessons-opts "$@" || { echo "usage: lessons.sh add \"<text>\" [--repo <r>] [--job <n>]" >&2; return 2; }
      [[ ${#REST[@]} -eq 1 ]] || { echo "usage: lessons.sh add \"<text>\" [--repo <r>] [--job <n>]" >&2; return 2; }
      lessons-store "${REST[0]}" "$REPO" "$JOB" ;;
    from-report)
      lessons-opts "$@" || return 2
      local line rc=0 n=0
      while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^[[:space:]]*LESSON:[[:space:]]*(.+)$ ]] || continue
        n=$((n + 1)); [[ $n -le 5 ]] || break # at most 5 per report
        lessons-store "${BASH_REMATCH[1]}" "$REPO" "$JOB" || rc=$?
      done
      return "$rc" ;;
    list)
      local all=false json=false a
      for a in "$@"; do case "$a" in --all) all=true ;; --json) json=true ;; *) echo "usage: lessons.sh list [--all] [--json]" >&2; return 2 ;; esac; done
      local f; f=$(lessons-file)
      [[ -f "$f" ]] || { [[ "$json" == true ]] && echo '[]' || echo "no lessons"; return 0; }
      if [[ "$json" == true ]]; then
        jq -R -n --argjson all "$all" "$LESSONS_JQ"'[inputs | lesson | select($all or (.promoted // "") == "")]' "$f"
      else
        local out
        out=$(jq -R -r --argjson all "$all" "$LESSONS_JQ"'lesson | select($all or (.promoted // "") == "")
          | "\(.id)\t\(.date)\t\(.repo | if . == "" then "-" else . end)\t\(.text)\(if (.promoted // "") != "" then "  [promoted: \(.promoted)]" else "" end)"' "$f")
        [[ -n "$out" ]] && printf '%s\n' "$out" || echo "no lessons"
      fi ;;
    promote)
      [[ $# -ge 2 && "$1" =~ ^l[0-9]+$ ]] || { echo "usage: lessons.sh promote <l<k>> <where>" >&2; return 2; }
      local f id="$1" where; shift; where=$(printf '%s' "$*" | lessons-mask)
      f=$(lessons-file)
      { [[ -f "$f" ]] && jq -R -e --arg id "$id" "$LESSONS_JQ"'lesson | select(.id == $id)' "$f" >/dev/null 2>&1; } || { echo "lessons: no such lesson: $id" >&2; return 2; }
      local lk="$f.lock" tmp="$f.tmp.$$"
      lock_acquire "$lk" 60 100 0.1 || { echo "lessons: could not lock" >&2; return 1; }
      jq -R -r --arg id "$id" --arg w "$where" "$LESSONS_JQ"'as_lesson(if .id == $id then .promoted = $w else . end)' "$f" > "$tmp" && chmod 600 "$tmp" && mv "$tmp" "$f" || { unlink "$tmp" 2>/dev/null; lock_release "$lk"; return 1; }
      lock_release "$lk"
      echo "promoted: $id -> $where" ;;
    file) lessons-file; echo ;;
    *) echo "usage: lessons.sh add|from-report|list|promote|file" >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then lessons "$@"; fi
