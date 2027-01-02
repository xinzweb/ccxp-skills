#!/usr/bin/env bash
# _session/migrate-isolation.sh — the one-time move from the single profile ledger to one ledger per session
# (T20261212-295227; design T20261212-144625 section 6, Q5, Q12). Run through `session.sh migrate-isolation`.
#
#   session.sh migrate-isolation --dry-run    classify every row, print the table, write <sessions>/migration-review.md
#                                             (the unplaced rows, each with a `slot:` answer to fill in). Writes nothing else.
#   session.sh migrate-isolation --answer <key> <slot|skip>
#                                             record one answer verbatim (thread:<slug>, next:<ref>, parked:<id>, done:<i>:<ref>, running:<job>, queued:<job>),
#                                             under a lock; kept in the review file and <sessions>/migration-answers.tsv, and it wins over the
#                                             classifier on every later dry-run, questions and apply (T20261213-256493)
#   session.sh migrate-isolation --apply      back up, write <sessions>/<label>/ledger.json per slot, write the flag
#                                             <sessions>/.isolation, rename the old ledger to *.migrated-<date>. Refuses (exit 3)
#                                             while an unplaced row has no answer. Idempotent: with the flag on it does nothing.
#   session.sh migrate-isolation --rollback   move the *.migrated-* files back, move the flag (and the slot ledgers this run wrote)
#                                             aside as *.rolled-back-<ts>; nothing is deleted
#
# Which ledger and profile: CCXP_LEDGER_FILE (else <profile>/ccxp-ledger.json), CCXP_PROFILE_DIR, CCXP_SESSIONS_DIR (else
# <profile>/ccxp-sessions), CCXP_REPOS_FILE (else <profile>/ccxp-repos.json). The first stderr line names what it will use.
# Tests set all of them to scratch dirs; the owner runs it on the live profile after reading the review list.
#
# Classifier (no blanket default): a row is PLACED when its evidence names exactly one repo, else UNPLACED.
#   1. the row's `repo` field (or a `session_label` equal to a registered repo name): decisive, confidence high
#   2. content evidence, unioned: the context file (and a job's prompt file) and its file name, the row text, a thread's title,
#      question, linked tasks, PRs and briefing. Looked for: dev/TODO|JOURNAL/T<id> files of a registered repo (ccxp-repos.json),
#      repo paths, owner/repo slugs (incl. PR and issue URLs), repo names, and repo-relative file paths that exist in exactly one repo.
#      One repo named: placed (high when two kinds of source agree, else medium). Two repos, or none: unplaced.
#      None named, but the row text opens with owner/name and name is a known anchor (T20261213-426486): placed to that anchor (medium).
#   3. a running row with a thread inherits the thread's slot when it has no evidence of its own (medium)
#   4. anchors (T20261212-344514; design T20261212-346166 sections 2 and 8): the repo that evidence names maps to the anchor that
#    covers it: a live or known anchor named like the repo wins (exact name beats membership, so reachy-mini stays out of a hub
#    that lists it); else the hub anchor whose dev/HUB.md `## Members` lists the repo (read from the clone's origin/<default> ref, never the lagging working tree unless there is no origin ref; read only, no fetch, a missing or unreadable
#    HUB.md means no members); else the current anchor (CCXP_SESSION), else the repo's own name (no session context to ask).
#    Owner-answer defaults (d98) are pre-filled in the review file's `slot:` for the rows they match, so the owner confirms by
#    applying or edits them first: Synx-Data-Labs repos and k3 skip, personal and Mac rows pointer, n185 reachy-mini.
# Answers in the review file: a label (a new or existing slot) or `skip` (the row stays only in the old *.migrated-* file, Q12).
#
# Apply: the repo slot holding the most rows keeps its refs and counters unchanged (ties: first label); every other slot starts at
# 1 (or after what its folder already holds) and the old ref goes into the row's `aliases`. Threads keep their slug; their refs and
# job links are remapped, links to a job that landed in another slot are dropped. `session`/`session_label` stamps are removed.
# The `d` decision counter already lives in the decisions file (profile-wide), so nothing moves for it.
#
# Sourceable (no side effects at source time); bash 3.2 safe (no associative arrays).
set -uo pipefail

_MIG_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session.sh
. "$_MIG_HERE/session.sh"
_MIG_LEDGER_SH="$_MIG_HERE/../hud/scripts/ledger.sh"

MIG_US=$'\x1f'  # field separator of plan lines (a non-whitespace IFS keeps empty fields)
MIG_PLAN=""      # lines: key<US>kind<TAB>disp<TAB>slot<TAB>conf<TAB>evidence<TAB>snippet<US>default
MIG_REG=""       # lines: path<TAB>name<TAB>slug

# Owner answers baked in as review-file defaults (d98; design T20261212-346166 section 8). Change here, not in a ledger.
MIG_KNOWN_ANCHORS_DEFAULT="ccxp-skills reachy-mini pointer"   # anchors known before any session registered; CCXP_MIGRATE_ANCHORS overrides
MIG_KEY_DEFAULTS=$'next:n185\treachy-mini\nparked:k3\tskip'  # row key -> answer
MIG_KNOWN=""     # lines: anchor slot names (folders, registry labels, defaults)
MIG_HUBS=""      # lines: hub-slot<TAB>member (lowercase owner/repo or repo name)

function mig_err() { echo "migrate-isolation: $*" >&2; }

function mig_init() {
  MIG_SD="$(session_dir)" || { mig_err "no sessions dir (set CCXP_PROFILE_DIR or CCXP_SESSIONS_DIR)"; return 2; }
  [[ -n "${CCXP_PROFILE_DIR:-}" ]] || { mig_err "no profile dir (set CCXP_PROFILE_DIR)"; return 2; }
  MIG_PROFILE="${CCXP_PROFILE_DIR%/}"
  MIG_LEG="${CCXP_LEDGER_FILE:-$MIG_PROFILE/ccxp-ledger.json}"
  MIG_LEGMD="${MIG_LEG%.json}.md"
  MIG_REPOS="${CCXP_REPOS_FILE:-$MIG_PROFILE/ccxp-repos.json}"
  MIG_FLAG="$MIG_SD/.isolation"
  MIG_REVIEW="$MIG_SD/migration-review.md"
  MIG_ANSWERS="$MIG_SD/migration-answers.tsv"
  command -v jq >/dev/null 2>&1 || { mig_err "jq is required"; return 2; }
  echo "migrate-isolation: profile=$MIG_PROFILE ledger=$MIG_LEG sessions=$MIG_SD" >&2
}

# ${CLAUDE_CONFIG_DIR}/x (the stored form of a profile path, d82) -> <profile>/x
function mig_expand() { local p="$1"; case "$p" in '${CLAUDE_CONFIG_DIR}/'*) p="$MIG_PROFILE/${p#'${CLAUDE_CONFIG_DIR}/'}" ;; esac; printf '%s' "$p"; }

function mig_load_registry() {
  MIG_REG=""
  [[ -s "$MIG_REPOS" ]] || return 0
  MIG_REG="$(jq -r '(.repos // [])[] | select(type == "object" and (.path | type) == "string")
    | (.path | rtrimstr("/")) as $p
    | [$p, ((.name | strings // "") | if . == "" then ($p | split("/") | last) else . end), (.slug | strings // "")] | @tsv' "$MIG_REPOS" 2>/dev/null)" || MIG_REG=""
  mig_fill_slugs
}

# A record without a slug gets the owner/name of its git origin, so a row that opens with the owner/repo slug names the repo
# (the name test alone cannot match: the owner's "/" precedes the name). No origin, or one that is not owner/name: stays blank.
function mig_fill_slugs() {
  local out="" path name slug url
  while IFS=$'\t' read -r path name slug; do
    [[ -n "$path" ]] || continue
    if [[ -z "$slug" && -d "$path" ]]; then
      url="$(git -C "$path" config --get remote.origin.url 2>/dev/null || true)"
      url="$(remote-slug "$url")" || url=""
      [[ "$url" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] && slug="$url"
    fi
    out+="$path"$'\t'"$name"$'\t'"$slug"$'\n'
  done <<<"$MIG_REG"
  MIG_REG="${out%$'\n'}"
}

# mig_norm_repo <value>: the slot label a repo name or owner/name slug stands for
function mig_norm_repo() {
  local v="$1" path name slug lv
  lv="$(printf '%s' "$v" | tr 'A-Z' 'a-z')"
  while IFS=$'\t' read -r path name slug; do
    [[ -n "$path" ]] || continue
    if [[ "$lv" == "$(printf '%s' "$name" | tr 'A-Z' 'a-z')" || ( -n "$slug" && "$lv" == "$(printf '%s' "$slug" | tr 'A-Z' 'a-z')" ) ]]; then
      session_slot_name "$name"; return 0
    fi
  done <<<"$MIG_REG"
  session_slot_name "${v##*/}"
}

function mig_is_regname() {
  local path name slug
  while IFS=$'\t' read -r path name slug; do
    [[ -n "$path" && "$name" == "$1" ]] && return 0
  done <<<"$MIG_REG"
  return 1
}

function mig_has_word() { # <text> <word> <preceding-char-class>
  local esc="${2//./\\.}"; esc="${esc//+/\\+}"
  [[ "$1" =~ (^|[^$3])${esc}([^A-Za-z0-9_-]|$) ]]
}

# mig_ev_text <text> <source-tag>: lines "<label><TAB><source>: <how>" for every registered repo the text names
function mig_ev_text() {
  local t="$1" src="$2" path name slug id tok hits n
  [[ -n "$t" ]] || return 0
  while IFS=$'\t' read -r path name slug; do
    [[ -n "$path" ]] || continue
    [[ "$t" == *"$path/"* ]] && printf '%s\t%s: repo path\n' "$name" "$src"
    [[ -n "$slug" ]] && mig_has_word "$t" "$slug" 'A-Za-z0-9_.-' && printf '%s\t%s: slug %s\n' "$name" "$src" "$slug"
    mig_has_word "$t" "$name" 'A-Za-z0-9_./-' && printf '%s\t%s: repo name\n' "$name" "$src"
  done <<<"$MIG_REG"
  for id in $(printf '%s' "$t" | grep -oE '[Tt][0-9]{8}-[0-9]{6}' | sort -u | head -20); do
    id="T${id:1}"
    while IFS=$'\t' read -r path name slug; do
      [[ -n "$path" ]] || continue
      if compgen -G "$path/dev/TODO/*${id}*" >/dev/null 2>&1 || compgen -G "$path/dev/JOURNAL/*${id}*" >/dev/null 2>&1; then
        printf '%s\t%s: task %s\n' "$name" "$src" "$id"
      fi
    done <<<"$MIG_REG"
  done
  for tok in $(printf '%s' "$t" | grep -oE '[A-Za-z0-9_][A-Za-z0-9_.-]*/[A-Za-z0-9_./-]+' | sort -u | head -30); do
    case "$tok" in dev/*|http*|www.*|*//*|*..*) continue ;; esac
    hits=""; n=0
    while IFS=$'\t' read -r path name slug; do
      [[ -n "$path" ]] || continue
      if [[ -e "$path/${tok%/}" ]]; then hits="$name"; n=$((n + 1)); fi
    done <<<"$MIG_REG"
    [[ "$n" == 1 ]] && printf '%s\t%s: path %s\n' "$hits" "$src" "$tok"
  done
  return 0
}

function mig_file_text() { # <path> -> up to 200 KB of a readable regular file
  local f; f="$(mig_expand "$1")"
  [[ -n "$f" && -f "$f" && -r "$f" ]] || return 0
  head -c 200000 "$f" 2>/dev/null | tr -d '\000'
}

# mig_classify_repo <repo-field> <session-label> <ctx1> <ctx2> <text>  -> CL_SLOT (the repo's slot name) CL_CONF CL_EV
function mig_classify_repo() {
  local lab lines="" f body labels n srcs l how
  CL_SLOT=""; CL_CONF=none; CL_EV="no evidence"
  if [[ -n "$1" ]] && lab="$(mig_norm_repo "$1")" && [[ -n "$lab" ]]; then CL_SLOT="$lab"; CL_CONF=high; CL_EV="repo field $1"; return 0; fi
  if [[ -n "$2" ]] && mig_is_regname "$2"; then CL_SLOT="$(session_slot_name "$2")"; CL_CONF=high; CL_EV="session_label $2"; return 0; fi
  for f in "$3" "$4"; do
    [[ -n "$f" ]] || continue
    body="$(mig_file_text "$f")"
    lines+="$(mig_ev_text "$body" "context")"$'\n'
    lines+="$(mig_ev_text "$(mig_expand "$f")" "context name")"$'\n'
  done
  lines+="$(mig_ev_text "$5" "text")"$'\n'
  labels="$(printf '%s' "$lines" | cut -f1 | sed '/^$/d' | sort -u)"
  n="$(printf '%s' "$labels" | grep -c . || true)"
  if [[ "$n" == 1 ]]; then
    srcs="$(printf '%s\n' "$lines" | awk -F'\t' -v l="$labels" '$1 == l { split($2, a, ":"); s[a[1]] = 1 } END { c = 0; for (k in s) c++; print c }')"
    CL_SLOT="$(session_slot_name "$labels")"; CL_CONF=medium; [[ "${srcs:-1}" -ge 2 ]] && CL_CONF=high
    CL_EV="$(printf '%s\n' "$lines" | awk -F'\t' '$1 != "" { print $2 }' | sort -u | head -3 | paste -sd';' - | sed 's/;/; /g')"
  elif [[ "$n" == 0 ]] && lab="$(mig_text_anchor "$5")"; then
    CL_SLOT="$(session_slot_name "$lab")"; CL_CONF=medium; CL_EV="text: opens with owner/$lab, a known anchor"
  elif [[ "$n" -gt 1 ]]; then
    CL_EV="conflict: "
    while IFS= read -r l; do
      how="$(printf '%s\n' "$lines" | awk -F'\t' -v l="$l" '$1 == l { print $2; exit }')"
      CL_EV+="$l ($how) "
    done <<<"$labels"
  fi
  return 0
}

function mig_lc() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# mig_text_anchor <text>: when a row opens with an owner/name slug whose name is a known anchor, print that anchor.
# Covers a repo no registry record names (a profile whose ccxp-repos.json lacks it); the registry tests above come first.
function mig_text_anchor() {
  local o n a
  [[ "$1" =~ ^[[:space:]]*([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)([^A-Za-z0-9_./-]|$) ]] || return 1
  o="${BASH_REMATCH[1]}"; n="${BASH_REMATCH[2]}"
  case "$o" in dev|http|https|www|src|docs|tests|scripts) return 1 ;; esac
  while IFS= read -r a; do
    [[ -n "$a" && "$(mig_lc "$a")" == "$(mig_lc "$n")" ]] && { printf '%s' "$a"; return 0; }
  done <<<"$MIG_KNOWN"
  return 1
}

# mig_load_anchors: MIG_KNOWN (slot folders, registry record labels, baked defaults) and MIG_HUBS (members of every registered
# repo that has a dev/HUB.md, via todo-hub.sh's parser; read only, a failure means no members)
function mig_load_anchors() {
  local d f s p ps r l c path name slug m
  MIG_KNOWN=""; MIG_HUBS=""
  for d in "$MIG_SD"/*/; do [[ -d "$d" ]] && MIG_KNOWN+="$(basename "$d")"$'\n'; done
  while IFS="$SESSION_US" read -r f s p ps r l c _; do
    [[ -n "$f" && -n "$l" && "$l" != unanchored-* ]] && MIG_KNOWN+="$l"$'\n'
  done < <(session_records 2>/dev/null)
  for l in ${CCXP_MIGRATE_ANCHORS:-$MIG_KNOWN_ANCHORS_DEFAULT}; do MIG_KNOWN+="$l"$'\n'; done
  while IFS=$'\t' read -r path name slug; do
    [[ -n "$path" ]] || continue   # hub-source reads origin/<default>:dev/HUB.md (working tree only without an origin ref); no HUB.md = no members
    while IFS= read -r m; do
      [[ -n "$m" ]] || continue
      MIG_HUBS+="$(session_slot_name "$name")"$'\t'"$(mig_lc "$m")"$'\n'
    done < <( ( set +e; . "$_MIG_HERE/../task/scripts/todo-hub.sh" >/dev/null 2>&1 || exit 0
                hub-parse <(hub-source "$path" 0 /dev/stdout 2>/dev/null) 2>/dev/null | awk -F'\t' '$1 == "M" { print $2 }' ) 2>/dev/null )
  done <<<"$MIG_REG"
}

# mig_route <repo-slot>: the anchor a row about that repo belongs to (design section 2)
function mig_route() {
  local r="$1" rlc hub path name slug mslug="" m
  rlc="$(mig_lc "$r")"
  # 1. a live or known anchor named like the repo
  printf '%s' "$MIG_KNOWN" | grep -qixF -- "$r" && { printf '%s' "$r"; return 0; }
  # 2. the hub that lists it (or is it)
  while IFS=$'\t' read -r path name slug; do
    [[ -n "$path" && "$(mig_lc "$(session_slot_name "$name")")" == "$rlc" ]] && { mslug="$slug"; break; }
  done <<<"$MIG_REG"
  while IFS=$'\t' read -r hub m; do
    [[ -n "$hub" ]] || continue
    [[ "$(mig_lc "$hub")" == "$rlc" ]] && { printf '%s' "$hub"; return 0; }
    if [[ "$m" == "$rlc" || "${m##*/}" == "$rlc" || ( -n "$mslug" && "$m" == "$(mig_lc "$mslug")" ) ]]; then printf '%s' "$hub"; return 0; fi
  done <<<"$MIG_HUBS"
  # 3. the current anchor; with no session context the repo's own name
  if [[ -n "${CCXP_SESSION:-}" ]] && session_valid_anchor "$CCXP_SESSION"; then session_slot_name "$CCXP_SESSION"; else printf '%s' "$r"; fi
}

# mig_repo_is_synx <repo-slot>: a registered repo that lives under a synx-data-labs folder or has that owner (d98)
function mig_repo_is_synx() {
  local path name slug
  while IFS=$'\t' read -r path name slug; do
    [[ -n "$path" && "$(mig_lc "$(session_slot_name "$name")")" == "$(mig_lc "$1")" ]] || continue
    [[ "$(mig_lc "$path")" == */synx-data-labs/* || "$(mig_lc "$slug")" == synx-data-labs/* ]] && return 0
  done <<<"$MIG_REG"
  return 1
}

# mig_default <key> <text>: the owner-answer default for a row (a label or skip), blank when none
function mig_key_default() {
  local k a
  while IFS=$'\t' read -r k a; do [[ "$k" == "$1" && -n "$a" ]] && { printf '%s' "$a"; return 0; }; done <<<"$MIG_KEY_DEFAULTS"
  return 0
}
# the text rules apply to rows with no repo evidence only (a placed row is never moved by a word in its text)
function mig_default() {
  local a
  a="$(mig_key_default "$1")"; [[ -z "$a" ]] || { printf '%s' "$a"; return 0; }
  if [[ "$(mig_lc "$2")" == *synx-data-labs* ]]; then printf skip; return 0; fi
  if [[ "$(mig_lc "$2")" =~ (^|[^a-z])personal([^a-z]|$) || "$2" =~ (^|[^A-Za-z])(Mac|macOS|MacBook)([^A-Za-z]|$) ]]; then printf pointer; return 0; fi
  return 0
}

# mig_classify <key> <repo-field> <session-label> <ctx1> <ctx2> <text>  -> CL_SLOT (an anchor) CL_CONF CL_EV CL_DEFAULT
# A row the owner answers cover (see MIG_KEY_DEFAULTS, Synx repos, personal/Mac text) is left unplaced with CL_DEFAULT filled.
function mig_classify() {
  local key="$1" dflt anchor
  shift
  mig_classify_repo "$@"
  CL_DEFAULT=""
  if [[ -n "$CL_SLOT" ]]; then
    dflt="$(mig_key_default "$key")"
    if [[ "$(mig_lc "$1")" == synx-data-labs/* ]] || mig_repo_is_synx "$CL_SLOT"; then dflt=skip; CL_EV="$CL_EV; synx org repo (d98)"; fi
    if [[ -n "$dflt" ]]; then CL_SLOT=""; CL_DEFAULT="$dflt"; return 0; fi
    anchor="$(mig_route "$CL_SLOT")"
    [[ "$anchor" == "$CL_SLOT" ]] || CL_EV="$CL_EV; repo $CL_SLOT -> anchor $anchor"
    CL_SLOT="$anchor"
  else
    dflt="$(mig_default "$key" "$5")"
    CL_DEFAULT="$dflt"
    [[ -z "$dflt" ]] || CL_EV="$CL_EV; default per owner answers"
  fi
  return 0
}

function mig_snip() { printf '%s' "$1" | tr '\t\r\n' '   ' | cut -c1-70; }

# mig_plan: fills MIG_PLAN from the legacy ledger
function mig_plan() {
  local key disp repo sl c1 c2 text thr slot kind
  MIG_PLAN=""
  mig_load_registry
  mig_load_anchors
  jq -e 'type == "object" and ((.schema | numbers // 0) >= 4)' "$MIG_LEG" >/dev/null 2>&1 \
    || { mig_err "$MIG_LEG is missing, not a ledger, or older than schema 4 (run any ledger.sh write on it first)"; return 3; }
  # threads first: a running row can inherit its thread's slot
  while IFS=$MIG_US read -r key disp repo c1 text; do
    [[ -n "$key" ]] || continue
    mig_classify "$key" "$repo" "" "$c1" "" "$text"
    MIG_PLAN+="$key$MIG_US""thread$MIG_US$disp$MIG_US$CL_SLOT$MIG_US$CL_CONF$MIG_US$CL_EV$MIG_US$(mig_snip "$text")$MIG_US$CL_DEFAULT"$'\n'
  done < <(jq -r '(.threads // [])[] | select(type == "object" and (.slug | strings))
    | ["thread:" + .slug, .slug, (.repo // ""), (.briefing // ""),
       ([.title, .question, ((.links // {}).tasks // [] | map(strings) | join(" ")), ((.links // {}).prs // [] | map(strings) | join(" "))] | map(strings) | join(" "))] | map(tostring | gsub("[\n\r\u001f]"; " ")) | join("\u001f")' "$MIG_LEG")
  for kind in running queued next parked "done"; do
    while IFS=$MIG_US read -r key disp repo sl c1 c2 text thr; do
      [[ -n "$key" ]] || continue
      mig_classify "$key" "$repo" "$sl" "$c1" "$c2" "$text"
      if [[ -z "$CL_SLOT" && -z "$CL_DEFAULT" && -n "$thr" ]]; then
        slot="$(printf '%s' "$MIG_PLAN" | awk -F"$MIG_US" -v k="thread:$thr" '$1 == k && $4 != "" { print $4; exit }')"
        [[ -n "$slot" ]] && { CL_SLOT="$slot"; CL_CONF=medium; CL_EV="thread $thr"; }
      fi
      MIG_PLAN+="$key$MIG_US$kind$MIG_US$disp$MIG_US$CL_SLOT$MIG_US$CL_CONF$MIG_US$CL_EV$MIG_US$(mig_snip "$text")$MIG_US$CL_DEFAULT"$'\n'
    done < <(jq -r --arg kind "$kind" '
      if $kind == "running" then (.running // [])[] | select(type == "object")
        | ["running:" + (.job | tostring), "r" + (.job | tostring), (.repo // ""), (.session_label // ""), (.context // ""), (.prompt // ""),
           ([.title, .task, .agent] | map(strings) | join(" ")), (.thread // "")]
      elif $kind == "queued" then (.queued // [])[] | select(type == "object" and (.job | type) == "number")
        | ["queued:" + (.job | tostring), "q" + (.job | tostring), (.repo // ""), (.session_label // ""), (.context // ""), (.prompt // ""),
           ([.title, .task, .agent] | map(strings) | join(" ")), ""]
      elif $kind == "next" then (.next // [])[] | select(type == "object" and (.ref | strings))
        | ["next:" + .ref, .ref, (.repo // ""), "", (.context // ""), "", (.text // ""), ""]
      elif $kind == "parked" then (.parked // [])[] | select(type == "object" and (.id | strings))
        | ["parked:" + .id, .id, (.repo // ""), "", (.context // ""), "", (.title // ""), ""]
      else (.done // []) | to_entries[] | select(.value | type == "object")
        | ["done:" + (.key | tostring) + ":" + (.value.ref // "done"), (.value.ref // "done"), (.value.repo // ""), "", (.value.context // ""), "", (.value.text // ""), ""] end
      | map(tostring | gsub("[\n\r\u001f]"; " ")) | join("\u001f")' "$MIG_LEG")
  done
  return 0
}

# Answers are kept in two places that always agree: the review file (the view the owner may edit) and <sessions>/migration-answers.tsv
# (lines "key<TAB>answer"), which never depends on how a row classifies on a later run (T20261213-256493). An answer is the owner's
# verbatim word: it survives dry-run, questions and apply, even when the row has since become placed or has left the ledger.

# answers typed into the review file: lines "key<TAB>answer" (empty answers left out)
function mig_review_answers() {
  local line key val
  [[ -f "$MIG_REVIEW" ]] || return 0
  while IFS= read -r line; do
    if [[ "$line" =~ ^-\ \[([^]]+)\]\ .*slot:[[:space:]]*(.*)$ ]]; then
      key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
      val="${val%"${val##*[![:space:]]}"}"; val="${val//$'\t'/ }"
      [[ -n "$val" ]] && printf '%s\t%s\n' "$key" "$val"
    fi
  done < "$MIG_REVIEW"
  return 0
}

# stdin "key<TAB>answer" lines, later non-empty lines win -> one line per key, first-seen order
function mig_merge_answers() {
  awk -F'\t' 'NF >= 2 && $1 != "" && $2 != "" { if (!($1 in a)) { n++; k[n] = $1 } a[$1] = $2 } END { for (i = 1; i <= n; i++) print k[i] "\t" a[k[i]] }'
}

# the answers in force: the store, overlaid by what the review file holds (a hand edit wins). A review value that is only the row's
# prefilled default (and not in the store) is no answer: the classifier and the default keep deciding that row.
function mig_answers() {
  local k v d st=""
  [[ -f "$MIG_ANSWERS" ]] && st="$(cat "$MIG_ANSWERS" 2>/dev/null)"
  {
    printf '%s\n' "$st"
    while IFS=$'\t' read -r k v; do
      [[ -n "$k" ]] || continue
      d="$(printf '%s' "${MIG_PLAN:-}" | awk -F"$MIG_US" -v k="$k" '$1 == k { print $8; exit }')"
      if [[ "$v" == "$d" ]] && ! printf '%s\n' "$st" | awk -F'\t' -v k="$k" '$1 == k { f = 1 } END { exit !f }'; then continue; fi
      printf '%s\t%s\n' "$k" "$v"
    done < <(mig_review_answers)
  } | mig_merge_answers
}

function mig_answer_ok() { local v; v="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"; [[ "$v" == skip ]] || [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; }

# mig_write_review: the unplaced rows plus every row that has an answer, keeping all answers given (also MIG_SET_KEY/MIG_SET_VAL,
# an answer being recorded now). Runs under the review lock, so concurrent answers and dry runs lose nothing.
function mig_write_review() {
  local lock="$MIG_SD/.migration-review.lock" rc
  mkdir -p "$MIG_SD" 2>/dev/null || { mig_err "cannot create $MIG_SD"; return 1; }
  lock_acquire "$lock" 60 300 0.1 || { mig_err "could not lock $MIG_REVIEW"; return 1; }
  mig_write_review_locked; rc=$?
  lock_release "$lock"
  return $rc
}

function mig_write_review_locked() {
  local old tmp n=0 shown=0 key kind disp slot _conf ev snip dflt ans keys orphans
  old="$({ mig_answers; [[ -n "${MIG_SET_KEY:-}" ]] && printf '%s\t%s\n' "$MIG_SET_KEY" "${MIG_SET_VAL:-}"; } | mig_merge_answers)"
  keys="$(printf '%s' "$MIG_PLAN" | awk -F"$MIG_US" 'NF >= 7 { print $1 }')"
  tmp="$MIG_REVIEW.tmp$$"
  {
    printf '# Isolation migration review\n\n'
    printf 'Generated %s from %s. Rows below could not be placed by their content (none or several repos named), or are covered by an owner answer (d98), or carry an answer you gave.\n' "$(session_iso)" "$MIG_LEG"
    printf 'A slot already filled in is a default from the owner answers (Synx-Data-Labs and k3 skip, personal and Mac pointer, n185 reachy-mini) or your own answer: confirm or change it.\n'
    printf 'Type a slot label (a repo name such as ccxp-skills) after `slot:` on each line, or `skip` to leave the row in the old\n'
    printf '*.migrated-* file. `--apply` refuses while a line below has an empty answer. Re-running `--dry-run` keeps your answers.\n\n'
    while IFS=$MIG_US read -r key kind disp slot _conf ev snip dflt; do
      [[ -n "$key" ]] || continue
      ans="$(printf '%s\n' "$old" | awk -F'\t' -v k="$key" '$1 == k { print $2; exit }')"
      [[ -z "$slot" ]] && n=$((n + 1))
      [[ -z "$slot" || -n "$ans" ]] || continue
      shown=$((shown + 1))
      [[ -n "$ans" ]] || ans="$dflt"
      [[ -z "$slot" ]] || ev="$ev; placed to $slot unless answered"
      printf -- '- [%s] %s %s | %s | slot: %s\n' "$key" "$kind" "$disp" "$snip (evidence: $ev)" "$ans"
    done <<<"$MIG_PLAN"
    orphans="$(printf '%s\n' "$old" | awk -F'\t' 'NR == FNR { k[$0] = 1; next } NF >= 2 && !($1 in k) { print }' <(printf '%s\n' "$keys") -)"
    if [[ -n "$orphans" ]]; then
      printf '\nAnswers for rows that are no longer in the ledger (kept, not used):\n\n'
      while IFS=$'\t' read -r key ans; do printf -- '- [%s] (no longer in the ledger) | slot: %s\n' "$key" "$ans"; done <<<"$orphans"
    fi
    [[ "$shown" -gt 0 ]] || printf 'No unplaced rows: every row was placed by its content.\n'
  } > "$tmp" || return 1
  chmod 600 "$tmp" 2>/dev/null
  mv "$tmp" "$MIG_REVIEW" || return 1
  # the store follows the review file (never the other way round, so a failed write leaves the newer review answer winning)
  [[ -n "$old" || -f "$MIG_ANSWERS" ]] || { MIG_UNPLACED="$n"; return 0; }
  tmp="$MIG_ANSWERS.tmp$$"
  { printf '%s\n' "$old" | sed '/^$/d'; } > "$tmp" && chmod 600 "$tmp" 2>/dev/null && mv "$tmp" "$MIG_ANSWERS" \
    || { mig_err "cannot write $MIG_ANSWERS"; return 1; }
  MIG_UNPLACED="$n"
}

# mig_answer <key> <value>: record one answer verbatim (any row of the plan: unplaced or placed), serialized with the review writer
function mig_answer() {
  local key="${1:-}" val="${2:-}" rc
  [[ -n "$key" && -n "$val" ]] || { echo "usage: answer <key> <slot|skip>" >&2; return 2; }
  mig_answer_ok "$val" || { mig_err "answer must be skip or a label of letters, digits, . _ -"; return 2; }
  if session_isolation_on; then mig_err "already isolated ($MIG_FLAG exists); answers no longer apply"; return 2; fi
  mig_plan || return $?
  printf '%s' "$MIG_PLAN" | awk -F"$MIG_US" -v k="$key" 'NF >= 7 && $1 == k { f = 1 } END { exit !f }' \
    || { mig_err "no such row: $key"; return 2; }
  MIG_SET_KEY="$key"; MIG_SET_VAL="$val"
  mig_write_review; rc=$?
  MIG_SET_KEY=""; MIG_SET_VAL=""
  return $rc
}

function mig_print_table() {
  { printf 'KIND\tREF\tSLOT\tCONFIDENCE\tEVIDENCE\tTEXT\n'
    printf '%s' "$MIG_PLAN" | awk -F"$MIG_US" 'NF >= 7 { printf "%s\t%s\t%s\t%s\t%s\t%s\n", $2, $3, ($4 == "" ? "UNPLACED" : $4), $5, $6, $7 }'
  } | { if command -v column >/dev/null 2>&1; then column -t -s $'\t'; else cat; fi; }
}

function mig_dry_run() {
  local placed unplaced
  if session_isolation_on; then echo "migrate-isolation: already isolated ($MIG_FLAG exists); nothing to do"; return 0; fi
  mig_plan || return $?
  mig_print_table
  mig_write_review || return 1
  placed="$(printf '%s' "$MIG_PLAN" | awk -F"$MIG_US" 'NF >= 7 && $4 != ""' | wc -l | tr -d ' ')"
  unplaced="$MIG_UNPLACED"
  echo "migrate-isolation: dry run: $placed placed, $unplaced unplaced; review list: $MIG_REVIEW" >&2
  return 0
}

# ---- apply ----

# mig_assignments: JSON {key: slot} from every row: an answer wins over the classifier (verbatim; a hub anchor such as pointer is never
# swapped for a member repo's slot), else the placed slot; skip leaves the row out; sets MIG_MISSING (rows with no slot and no valid answer)
function mig_assignments() {
  local ans key kind disp slot _conf _ev _snip dflt a missing=0 lines=""
  ans="$(mig_answers)"
  while IFS=$MIG_US read -r key kind disp slot _conf _ev _snip dflt; do
    [[ -n "$key" ]] || continue
    a="$(printf '%s\n' "$ans" | awk -F'\t' -v k="$key" '$1 == k { print $2; exit }')"
    [[ -n "$a" || -n "$slot" ]] || a="$dflt"   # an unplaced row with no answer takes its owner-answer default (applying confirms it)
    if [[ -n "$a" ]]; then
      if ! mig_answer_ok "$a"; then mig_err "bad answer for $key: '$a' (a label or skip)"; missing=$((missing + 1)); continue; fi
      [[ "$(printf '%s' "$a" | tr 'A-Z' 'a-z')" == skip ]] && continue
      slot="$(session_slot_name "$a")" || { missing=$((missing + 1)); continue; }
    elif [[ -z "$slot" ]]; then
      missing=$((missing + 1)); continue
    fi
    lines+="$key"$'\t'"$slot"$'\n'
  done <<<"$MIG_PLAN"
  MIG_MISSING="$missing"
  MIG_ASG="$(printf '%s' "$lines" | jq -Rn '[inputs | select(length > 0) | split("\t") | {(.[0]): .[1]}] | add // {}')"
}

# mig_build_slot <slot> <verbatim 0|1> <base-json>: the slot ledger JSON on stdout
function mig_build_slot() {
  jq -c --arg S "$1" --argjson verb "$2" --slurpfile LA "$MIG_LEG" --argjson A "$MIG_ASG" --arg now "$(session_iso)" '
    $LA[0] as $L | . as $base
    | def mine($k): ($A[$k] // "") == $S;
    def strip: del(.session, .session_label);
    def num($s): ($s | ltrimstr("n") | ltrimstr("r") | ltrimstr("k") | ltrimstr("s") | tonumber? // 0);
    ($base.ref_counters // {}) as $bc
    | ([($base.lifetime_jobs // 0)] + [($base.running // [])[].job, ($base.queued // [])[].job] | max) as $j0
    | ([($bc.n // 0)] + [($base.next // [])[].ref | num(.)] | max) as $n0
    | ([($bc.k // 0)] + [($base.parked // [])[].id | num(.)] | max) as $k0
    | ([($L.running // [])[] | select(type == "object" and mine("running:" + (.job | tostring)))]) as $r
    | ([($L.next // [])[] | select(type == "object" and (.ref | strings) and mine("next:" + .ref))]) as $n
    | ([($L.queued // [])[] | select(type == "object" and (.job | type) == "number" and mine("queued:" + (.job | tostring)))]) as $q
    | ([($L.parked // [])[] | select(type == "object" and (.id | strings) and mine("parked:" + .id))]) as $k
    | ([($L.done // []) | to_entries[] | select(.value | type == "object") | select(mine("done:" + (.key | tostring) + ":" + (.value.ref // "done"))) | .value]) as $d
    | ([($L.threads // [])[] | select(type == "object" and (.slug | strings) and mine("thread:" + .slug))]) as $t
    | ([($base.threads // [])[].slug]) as $bslugs
    | ($t | map(.slug)) as $tslugs
    | (if $verb == 1 then ($r | map({old: .job, new: .job, row: .}))
       else ($r | to_entries | map({old: .value.job, new: ($j0 + .key + 1), row: .value})) end) as $rm
    | (if $verb == 1 then ($q | map({old: .job, new: .job, row: .}))
       else ($q | to_entries | map({old: .value.job, new: ($j0 + ($r | length) + .key + 1), row: .value})) end) as $qm
    | (if $verb == 1 then ($n | map({old: .ref, new: .ref, row: .}))
       else ($n | to_entries | map({old: .value.ref, new: ("n" + (($n0 + .key + 1) | tostring)), row: .value})) end) as $nm
    | (if $verb == 1 then ($k | map({old: .id, new: .id, row: .}))
       else ($k | to_entries | map({old: .value.id, new: ("k" + (($k0 + .key + 1) | tostring)), row: .value})) end) as $km
    | ($t | map({old: .slug, new: (if (.slug | IN($bslugs[])) then .slug + "-migrated" else .slug end)})) as $tm
    | def tslug($s): ([$tm[] | select(.old == $s) | .new][0] // "");
    def mapref($ref): (if ($ref | startswith("n")) then ([$nm[] | select(.old == $ref) | .new][0] // "")
        elif ($ref | startswith("r")) then ([$rm[] | select(.old == (($ref | ltrimstr("r")) | tonumber? // -1)) | "r" + (.new | tostring)][0] // "")
        elif ($ref | startswith("k")) then ([$km[] | select(.old == $ref) | .new][0] // "")
        else $ref end);
    def alias($old; $new): if $old == $new then . else .aliases = ((.aliases // []) + [$old]) end;
    ($rm | map(. as $m | $m.row + {job: $m.new} | strip | alias("r" + ($m.old | tostring); "r" + ($m.new | tostring))
        | .thread |= (if . == null or . == "" then "" else tslug(.) end))) as $r1
    | ($nm | map(. as $m | $m.row + {ref: $m.new} | strip | alias($m.old; $m.new))) as $n1
    | ($km | map(. as $m | $m.row + {id: $m.new} | strip | alias($m.old; $m.new))) as $k1
    | ($t | map(
        .slug as $sl
        | strip
        | .slug = tslug($sl)
        | (if (.question_ref // "") != "" then .question_ref = (if $verb == 1 then .question_ref else mapref(.question_ref) end) else . end)
        | .links.jobs = [((.links.jobs // [])[] | numbers | . as $j | ($rm | map(select(.old == $j)) | .[0].new) | select(. != null))]
      )) as $t1
    | ([($L.aliases // {}) | to_entries[] | select(.value as $v | $tslugs | index($v))
        | (if $verb == 1 then .key
           elif (.key | startswith("s")) then .key
           else mapref(.key) end) as $nk
        | select($nk != "")
        | {key: $nk, value: tslug(.value)}] | from_entries) as $al
    | $base
    | .schema = ([($L.schema // 4), 4] | max)
    | .updated_at = $now
    | .running = ((.running // []) + $r1 | sort_by(.job))
    | .next = ((.next // []) + $n1)
    | (if ($qm | length) > 0 then .queued = ((.queued // []) + ($qm | map(. as $m | $m.row + {job: $m.new} | strip))) else . end)
    | .parked = ((.parked // []) + $k1)
    | .done = ((.done // []) + ($d | map(strip)))
    | .threads = ((.threads // []) + $t1)
    | .aliases = ((.aliases // {}) + $al)
    | (((.running // []) + (.queued // [])) | map(.job) | max // 0) as $top
    | .lifetime_jobs = (if $verb == 1 then ([($L.lifetime_jobs // 0), $top] | max) else ([($base.lifetime_jobs // 0), $top] | max) end)
    | .ref_counters = (if $verb == 1 then (($L.ref_counters // {}) | {n: (.n // 0), s: (.s // 0), k: (.k // 0)})
        else {n: ([$n0, ((.next // []) | map(.ref | num(.)) | max // 0)] | max),
              s: ([($bc.s // 0), ((.aliases // {}) | keys | map(select(startswith("s")) | num(.)) | max // 0)] | max),
              k: ([$k0, ((.parked // []) | map(.id | num(.)) | max // 0)] | max)} end)
    | .moved_jobs = (($rm | map({old, new, queued: false})) + ($qm | map({old, new, queued: true, prompt: (.row.prompt // "")})))
  '
}

# A queued job moves only whole: a row this script can read, with its saved prompt on disk. Rows the answers skip stay in the
# old file with their prompts.
function mig_queued_ok() {
  local n p bad=0
  if ! jq -e '(.queued // []) | type == "array" and all(.[]; type == "object" and (.job | type) == "number")' "$MIG_LEG" >/dev/null 2>&1; then
    mig_err "the old ledger has a queued job that cannot be read; fix or remove it in $MIG_LEG first"; return 1
  fi
  while IFS=$'\t' read -r n p; do
    [[ -n "$n" ]] || continue
    jq -e --arg k "queued:$n" 'has($k)' <<<"$MIG_ASG" >/dev/null 2>&1 || continue
    p="$(mig_expand "$p")"
    [[ -f "$p" && -r "$p" ]] || { mig_err "queued r$n has no saved prompt (${p:-none}); restore the file or drop it: CCXP_LEDGER_FILE=$MIG_LEG ledger.sh queue drop $n"; bad=1; }
  done < <(jq -r '(.queued // [])[] | "\(.job)\t\(.prompt // "")"' "$MIG_LEG")
  return "$bad"
}

# The files that hang off a job number go to the slot under the job's new number: a queued job's saved prompt, and each
# job's acceptance checks and local tries. A different file already there is kept aside first. Prints the slot ledger with
# the prompt paths of the copies.
function mig_job_files() { # <slot-ledger-json> <slot-file> <ts>
  local f="$1" old new queued p ext from to stored
  while IFS=$'\t' read -r old new queued p; do
    [[ -n "$old" ]] || continue
    p="$(mig_expand "$p")"
    for ext in prompt checks tries; do
      if [[ "$ext" == prompt ]]; then
        [[ "$queued" == true && "$p" == "$(dirname "$MIG_LEG")/ccxp-prompts/"* ]] || continue
        from="$p"; to="$(dirname "$2")/prompts/$new.md"
      else from="$MIG_LEG.$ext/$old.json"; to="$2.$ext/$new.json"; fi
      [[ -f "$from" ]] || continue
      ( umask 077; mkdir -p "$(dirname "$to")" ) 2>/dev/null || return 1
      [[ ! -e "$to" ]] || cmp -s "$from" "$to" || mv "$to" "$to.bak-$3-$$" || return 1
      cp -p "$from" "$to" || return 1
      [[ "$ext" == prompt ]] || continue
      stored="$to"
      # shellcheck disable=SC2016 # the stored form is the literal text ${CLAUDE_CONFIG_DIR}
      [[ "$to" != "$MIG_PROFILE/"* ]] || stored='${CLAUDE_CONFIG_DIR}/'"${to#"$MIG_PROFILE/"}"
      f="$(jq -c --argjson n "$new" --arg p "$stored" '.queued |= map(if .job == $n then .prompt = $p else . end)' <<<"$f")" || return 1
    done
  done < <(jq -r '.moved_jobs[] | [.old, .new, .queued, (.prompt // "")] | @tsv' <<<"$f")
  jq -c 'del(.moved_jobs)' <<<"$f"
}

function mig_flag_json() { # <complete true|false> <renamed-json> <slots-json> <slotfiles-json>
  jq -nc --arg at "$(session_iso)" --arg leg "$MIG_LEG" --arg bak "$MIG_BACKUP" --argjson complete "$1" --argjson renamed "$2" \
    --argjson slots "$3" --argjson files "$4" --argjson skipped "${MIG_SKIPPED:-0}" \
    '{schema: 1, migrated_at: $at, ledger: $leg, backup: $bak, complete: $complete, renamed: $renamed, slots: $slots, slot_files: $files, skipped: $skipped}'
}

function mig_write_atomic() { # <file> <content>
  local f="$1" tmp="$1.tmp$$"
  ( umask 077; printf '%s\n' "$2" > "$tmp" ) 2>/dev/null && mv "$tmp" "$f"
}

function mig_do_renames() { # <renamed-json> -> mv each from -> to (never overwrites)
  local from to
  while IFS=$'\t' read -r from to; do
    [[ -n "$from" ]] || continue
    [[ -e "$from" ]] || continue
    [[ -e "$to" ]] && { mig_err "$to already exists; not renaming $from"; return 1; }
    mv "$from" "$to" || return 1
  done < <(jq -r '.[] | [.from, .to] | @tsv' <<<"$1")
}

# mig_abort: a failure after slot files were written: put every slot ledger of this run back as it was (the pre-existing copy
# restored, a new file moved aside), so a retry never places the same rows twice. The legacy ledger was never touched.
function mig_abort() { # <ts>
  local f bak
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    bak="$f.bak-$1-$$"
    if [[ -e "$bak" ]]; then cp -p "$bak" "$f" 2>/dev/null; elif [[ -e "$f" ]]; then mv "$f" "$f.aborted-$1" 2>/dev/null; fi
    [[ -e "${f%.json}.md" && ! -e "$bak" ]] && mv "${f%.json}.md" "${f%.json}.md.aborted-$1" 2>/dev/null
  done <<<"$MIG_WRITTEN"
  return 0
}

function mig_fail() { # <ts> <message>
  mig_abort "$1"; mig_err "$2"; return 1
}

function mig_apply() {
  local flagj rc
  if session_isolation_on; then
    # a previous apply that stopped between the flag and the renames: finish them
    flagj="$(cat "$MIG_FLAG" 2>/dev/null)"
    if jq -e '.complete == false' <<<"$flagj" >/dev/null 2>&1; then
      MIG_BACKUP="$(jq -r '.backup // ""' <<<"$flagj")"; MIG_SKIPPED="$(jq -r '.skipped // 0' <<<"$flagj")"
      mig_do_renames "$(jq -c '.renamed' <<<"$flagj")" || return 1
      mig_write_atomic "$MIG_FLAG" "$(mig_flag_json true "$(jq -c '.renamed' <<<"$flagj")" "$(jq -c '.slots' <<<"$flagj")" "$(jq -c '.slot_files' <<<"$flagj")")"
      echo "migrate-isolation: finished the renames of an interrupted apply"; return 0
    fi
    echo "migrate-isolation: already isolated ($MIG_FLAG exists); nothing to do"; return 0
  fi
  # the legacy ledger is read and renamed under its own lock, so no writer's row is lost in between
  lock_acquire "$MIG_LEG.lock" 60 200 0.05 || { mig_err "could not lock $MIG_LEG"; return 1; }
  mig_apply_locked; rc=$?
  lock_release "$MIG_LEG.lock"
  return $rc
}

function mig_apply_locked() {
  local renamed ts day slots slot keeper best cnt verb base slotdir slotf f files="[]" slotsj="{}" nrows
  MIG_WRITTEN=""
  mig_plan || return $?
  mig_assignments
  if [[ "$MIG_MISSING" -gt 0 ]]; then
    mig_write_review || true
    mig_err "$MIG_MISSING unplaced row(s) have no answer; fill in the slot: fields of $MIG_REVIEW (a label or skip), then re-run --apply"
    return 3
  fi
  jq -e . "$MIG_LEG" >/dev/null 2>&1 || { mig_err "cannot read $MIG_LEG"; return 3; }
  mig_queued_ok || return 3
  MIG_SKIPPED="$(printf '%s' "$MIG_PLAN" | awk -F"$MIG_US" 'NF >= 7' | wc -l | tr -d ' ')"
  slots="$(jq -r '[.[]] | unique | .[]' <<<"$MIG_ASG")"
  MIG_SKIPPED=$(( MIG_SKIPPED - $(jq 'length' <<<"$MIG_ASG") ))
  [[ -n "$slots" ]] || { mig_err "nothing to place (every row skipped); not migrating"; return 3; }
  # keeper: the slot with the most rows (ties: first label); it keeps refs and counters when its folder holds no rows yet
  keeper=""; best=-1
  while IFS= read -r slot; do
    cnt="$(jq --arg s "$slot" '[.[] | select(. == $s)] | length' <<<"$MIG_ASG")"
    if [[ "$cnt" -gt "$best" ]]; then best="$cnt"; keeper="$slot"; fi
  done <<<"$slots"
  ts="$(date -u +%Y%m%dT%H%M%SZ)"; day="$(date -u +%Y%m%d)"; MIG_TS="$ts"
  # an interrupt between the first slot file and the flag puts the slot files back too (no duplicate rows on a re-run)
  trap 'mig_abort "$MIG_TS"; lock_release "$MIG_LEG.lock"; exit 130' INT TERM
  MIG_BACKUP="$MIG_LEG.bak-$ts-$$"
  cp -p "$MIG_LEG" "$MIG_BACKUP" || { mig_err "cannot back up $MIG_LEG"; return 1; }
  while IFS= read -r slot; do
    slotdir="$MIG_SD/$slot"; slotf="$slotdir/ledger.json"
    ( umask 077; mkdir -p "$slotdir" ) 2>/dev/null || { mig_fail "$ts" "cannot create $slotdir"; return 1; }
    base='{}'; verb=0
    if [[ -s "$slotf" ]]; then
      jq -e 'type == "object"' "$slotf" >/dev/null 2>&1 || { mig_fail "$ts" "$slotf exists but is not a ledger (corrupt?); move it aside and re-run"; return 1; }
      base="$(jq -c . "$slotf")"
      cp -p "$slotf" "$slotf.bak-$ts-$$" 2>/dev/null || { mig_fail "$ts" "cannot back up $slotf"; return 1; }
    fi
    MIG_WRITTEN+="$slotf"$'\n'
    nrows="$(jq '[(.running // []), (.queued // []), (.next // []), (.parked // []), (.threads // [])] | map(length) | add' <<<"$base")"
    [[ "$slot" == "$keeper" && "$nrows" == 0 && "$(jq '(.lifetime_jobs // 0) + ((.ref_counters // {}) | (.n // 0) + (.s // 0) + (.k // 0))' <<<"$base")" == 0 ]] && verb=1
    f="$(mig_build_slot "$slot" "$verb" <<<"$base")" && [[ -n "$f" ]] \
      || { mig_fail "$ts" "could not build the ledger for slot $slot; every slot file of this run was put back"; return 1; }
    f="$(mig_job_files "$f" "$slotf" "$ts")" && [[ -n "$f" ]] \
      || { mig_fail "$ts" "could not copy the job files of slot $slot; every slot file of this run was put back"; return 1; }
    # every queued job assigned to this slot is in the ledger about to be written
    jq -e --argjson had "$(jq '(.queued // []) | length' <<<"$base")" --argjson want "$(jq --arg s "$slot" '[to_entries[] | select(.value == $s and (.key | startswith("queued:")))] | length' <<<"$MIG_ASG")" \
      '((.queued // []) | length) == $had + $want' <<<"$f" >/dev/null 2>&1 \
      || { mig_fail "$ts" "slot $slot would lose a queued job; every slot file of this run was put back"; return 1; }
    mig_write_atomic "$slotf" "$f" || { mig_fail "$ts" "cannot write $slotf"; return 1; }
    # normalize and render ledger.md through the real writer (a no-op counter set); then check the row counts
    CCXP_LEDGER_FILE="$slotf" bash "$_MIG_LEDGER_SH" set-counter n "$(jq '.ref_counters.n' <<<"$f")" >/dev/null 2>&1 || mig_err "warning: could not render $slotdir/ledger.md"
    jq -e --argjson want "$(jq -c '{r: (.running | length), q: ((.queued // []) | length), n: (.next | length), k: (.parked | length), t: (.threads | length)}' <<<"$f")" \
      '{r: (.running | length), q: ((.queued // []) | length), n: (.next | length), k: (.parked | length), t: (.threads | length)} == $want' "$slotf" >/dev/null 2>&1 \
      || { mig_fail "$ts" "slot $slot failed the row-count check after writing; every slot file of this run was put back (backup: $MIG_BACKUP)"; return 1; }
    files="$(jq -c --arg f "$slotf" --arg b "$slotf.bak-$ts-$$" --arg sum "$(cksum < "$slotf")" '. + [{file: $f, bak: $b, sum: $sum}]' <<<"$files")"
    cnt="$(jq --arg s "$slot" '[.[] | select(. == $s)] | length' <<<"$MIG_ASG")"
    slotsj="$(jq -c --arg s "$slot" --argjson c "$cnt" '. + {($s): $c}' <<<"$slotsj")"
  done <<<"$slots"
  renamed="$(jq -nc --arg a "$MIG_LEG" --arg am "$MIG_LEG.migrated-$day" --arg b "$MIG_LEGMD" --arg bm "$MIG_LEGMD.migrated-$day" \
    '[{from: $a, to: $am}] + (if ($b | length) > 0 then [{from: $b, to: $bm}] else [] end)')"
  [[ ! -e "$MIG_LEG.migrated-$day" && ! -e "$MIG_LEGMD.migrated-$day" ]] \
    || renamed="$(jq -c --arg t "$ts" 'map(.to += "-" + $t)' <<<"$renamed")"
  # the flag goes after every slot is written; the renames after the flag (an interrupted run finishes them on re-run)
  mkdir -p "$MIG_SD" 2>/dev/null
  mig_write_atomic "$MIG_FLAG" "$(mig_flag_json false "$renamed" "$slotsj" "$files")" \
    || { mig_fail "$ts" "cannot write the flag $MIG_FLAG"; return 1; }
  trap - INT TERM
  mig_do_renames "$renamed" || { mig_err "re-run --apply to finish the renames (the flag says complete:false), after moving away whatever sits at the target name"; return 1; }
  mig_write_atomic "$MIG_FLAG" "$(mig_flag_json true "$renamed" "$slotsj" "$files")"
  echo "migrate-isolation: applied. rows placed per slot: $(jq -r 'to_entries | map(.key + "=" + (.value | tostring)) | join(", ")' <<<"$slotsj"); skipped rows: $MIG_SKIPPED"
  echo "migrate-isolation: backup $MIG_BACKUP; old ledger kept as $(jq -r '.[0].to' <<<"$renamed"); rollback: session.sh migrate-isolation --rollback"
}

function mig_rollback() {
  local flagj ts from to n=0 f
  session_isolation_on || { echo "migrate-isolation: isolation is off; nothing to roll back"; return 0; }
  flagj="$(cat "$MIG_FLAG" 2>/dev/null)"
  jq -e 'type == "object" and (.renamed | type) == "array"' <<<"$flagj" >/dev/null 2>&1 \
    || { mig_err "$MIG_FLAG records no migration; move it aside by hand (trash.sh) if isolation should be off"; return 3; }
  while IFS=$'\t' read -r from to; do
    [[ -n "$from" ]] || continue
    if [[ -e "$from" && -e "$to" ]]; then
      mig_err "$from exists next to $to (a stray ledger from an old plugin copy?); inspect it, trash it, then re-run --rollback"; return 4
    fi
  done < <(jq -r '.renamed[] | [.from, .to] | @tsv' <<<"$flagj")
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  while IFS=$'\t' read -r from to; do
    [[ -n "$to" && -e "$to" ]] || continue
    mv "$to" "$from" || { mig_err "cannot restore $from"; return 1; }
    n=$((n + 1))
  done < <(jq -r '.renamed[] | [.from, .to] | @tsv' <<<"$flagj")
  # the slot ledgers this run wrote move aside, so a later --apply does not place the same rows twice; a slot ledger that held rows
  # before the migration gets its pre-apply copy back, and one that changed since (rows added while isolation was on) is named
  local bak sum
  while IFS=$'\t' read -r f bak sum; do
    [[ -n "$f" && -e "$f" ]] || continue
    [[ "$(cksum < "$f")" == "$sum" ]] || echo "migrate-isolation: warning: $f changed since the migration; its newer rows are only in $f.rolled-back-$ts, not in the restored ledger" >&2
    mv "$f" "$f.rolled-back-$ts"
    [[ -e "${f%.json}.md" ]] && mv "${f%.json}.md" "${f%.json}.md.rolled-back-$ts"
    [[ -e "$bak" ]] && cp -p "$bak" "$f"
  done < <(jq -r '.slot_files[]? | [.file, .bak, .sum] | @tsv' <<<"$flagj")
  mv "$MIG_FLAG" "$MIG_FLAG.rolled-back-$ts" || { mig_err "cannot move the flag aside"; return 1; }
  echo "migrate-isolation: rolled back: $n file(s) restored, flag moved to $MIG_FLAG.rolled-back-$ts; slot ledgers kept as *.rolled-back-$ts"
}

function migrate_isolation_main() {
  local mode="" akey="" aval="" usage="usage: session.sh migrate-isolation --dry-run | --apply | --rollback | --answer <key> <slot|skip>"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run|--apply|--rollback) [[ -z "$mode" ]] || { echo "$usage" >&2; return 2; }; mode="$1" ;;
      --answer) [[ -z "$mode" && $# -ge 3 ]] || { echo "$usage" >&2; return 2; }; mode="$1"; akey="$2"; aval="$3"; shift 2 ;;
      *) echo "$usage" >&2; return 2 ;;
    esac
    shift
  done
  [[ -n "$mode" ]] || { echo "$usage" >&2; return 2; }
  mig_init || return $?
  case "$mode" in
    --dry-run) mig_dry_run ;;
    --apply) mig_apply ;;
    --rollback) mig_rollback ;;
    --answer) mig_answer "$akey" "$aval" ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  migrate_isolation_main "$@"
  exit $?
fi
