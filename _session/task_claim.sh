#!/usr/bin/env bash
# task_claim.sh <verb> <task-id> [args] — durable, main-resident task claim.
#
# Unlike _session/claim.sh (the soft Project-board *visualization* layer), this
# claim lives in the task FILE's frontmatter on `main`. Because every session
# merges to the same `origin/main`, a merge is an atomic cross-machine
# compare-and-swap: two sessions claiming the same task edit the SAME
# `claimed_by:` line, so the second merge conflicts. **The conflict IS the lock.**
# See build-pipeline-repo T20260611-104067 for the full design.
#
# The claim is two fields in the task file's leading `---` frontmatter block:
#   claimed_by:      <machine>:<working-dir>  (empty when unclaimed; the lock —
#                                              already carries the working-dir)
#   status:          In Progress              (board projection; secondary)
#
# The claimant id is the (machine, clone-path) pair, NOT a per-invocation session
# id — so a new /drive or ccxp run in the SAME clone is the SAME claimant and
# supersedes its own prior claim instead of stacking a new one. That clone-stable
# identity is what makes release-on-pickup (the `release-others` verb, formerly
# `release-mine` — still accepted as an alias) reliable.
# See build-pipeline-repo T20260615-169917 (retires the old <sid>@<machine>).
#
# The claim/iteration flow has no GitHub Project board dependency (the optional
# best-effort _session/status.sh mirror remains; T20261005-554581,
# T20261005-639913) — `claimed_by:` in the task file's own frontmatter is the
# sole, durable claim record, not a value projected onto (or read back from)
# any board field. The soft-claim direct writes (_session/claim.sh,
# heartbeat.sh) and the old machine/cc_session_id/clone_path/last_heartbeat
# Project fields are retired; there is no heartbeat in this design
# (liveness comes from git progress).
#
# NOTE: `claimed_by:` is the *session execution lock* and is distinct from the
# informal human-assignee field `owner:` (e.g. "owner: Alex"). This lib never
# touches `owner:`.
#
# CORRECTNESS INVARIANT: the `claimed_by:` line is the canonical single-line
# claim location. For the conflict-guarantee to hold, two concurrent claims MUST
# produce a git merge conflict — which they do iff both edit the same existing
# `claimed_by:` line to different values. Task files should therefore carry a
# `claimed_by:` line (empty) even when unclaimed; see the seed migration slice.
#
# PR OWNERSHIP IS DERIVED, NOT SEPARATELY TRACKED (T20260622-404636). A PR is
# owned by whoever owns the TASK it implements — i.e. that task's `claimed_by`
# on `main`, the single source of truth above. There is no per-PR marker; the
# `pr-owner` verb resolves PR → task → claimed_by so callers (`/pr address`
# §1.6) defer to another agent's live work or proceed on their own / a free
# task. This replaced the old `pr_owner.sh` cc-owned-label/marker mechanism,
# whose stranded markers under dead sessions were the recurring pain — a problem
# that simply does not exist when ownership lives on the task, freed by
# release-on-pickup (same agent) and the reclaim sweep (foreign dead agent).
#
# Verbs:
#   acquire <task-id> [--force] → claim if free. Prints one of:
#                                    "acquired"        (was free, now mine)
#                                    "mine"            (already mine; idempotent)
#                                    "claimed:<by>"    (held by another; exit 3)
#                                    "taken-over:<by>" (held by another and taken; exit 0;
#                                                       <by> recorded in the task's
#                                                       claimed_takeover_from)
#                                  Another's claim is taken in two cases only: `reclaimable`
#                                  (the verb below, same function, default windows) says
#                                  "reclaimable" at that moment (T20261230-324379), or
#                                  --force (loud stderr warning). Both are decided again
#                                  inside the per-file write lock; a holder that changed
#                                  while acquire ran is refused unless --force. A person's
#                                  name as holder is never taken without --force.
#                                  A task file in another repo than the current directory is
#                                  never judged stale from here: run acquire from that repo.
#                                  --force is MANUAL-ONLY (owner words required); no skill
#                                  script passes it. Unknown flag: exit 64.
#                                  LOCAL-ONLY: acquire edits the working-tree file and
#                                  warns on stderr; the lock exists only once the claim
#                                  PR merges to main (T20260826-280188). Check with:
#   verify-landed <id> [--repo <hub>] → landed (0) | not-landed (1) | claimed:<by> (3) | unknown (4)
#                                    reads the claim on `main` via the API; branch on the
#                                    stdout token (acquire also uses exit 1)
#   read    <task-id>            → prints "<status>\t<claimed_by>" (empty if none)
#   desk                         → the clone's claim desk for /task claim and release: the worktree
#                                    .claude/worktrees/tclaim-desk, made or reused, its seat taken, then
#                                    detached at origin/<default>; prints the path. "seat-held:<..>" (exit 4)
#                                    when another live session holds it, exit 1 with uncommitted work in it:
#                                    either way nothing in it is moved.
#   held                         → "<id>\t<status>\t<working tree>" per claim held by any working tree
#                                    of this clone, its claim desk (.claude/worktrees/tclaim-desk) included,
#                                    read on origin/<default> (else the files here); no output when none
#   release <task-id> [status] [--mine] → clear claimed_by (and claimed_role, claimed_session), set status (default Open). Prints "released"
#                                    --mine: exit 3, nothing changed, when somebody else holds the claim
#   release-others [except-id]   → release-on-pickup: clear EVERY task held by this
#                                    identity EXCEPT the optional <except-id> (the
#                                    task about to be acquired), so a session holds
#                                    ≤1 active claim. Prints "released:<id>" per freed
#                                    task. NOTE the inverted argument vs `release`
#                                    above: `release <id>` releases <id> itself;
#                                    `release-others <id>` releases everything BUT
#                                    <id>. Don't confuse the two — this was a real,
#                                    hit-in-production mix-up (T20260720-113930,
#                                    build-pipeline-repo), which is why the verb was
#                                    renamed from `release-mine` (still accepted as a
#                                    backward-compatible alias) to a name that doesn't
#                                    read as a sibling of `release`.
#   pr-owner <pr-number>         → derive PR ownership from its task's claimed_by.
#                                    Prints "mine" | "free" | "new" (T20260918-404944:
#                                    a same-repo PR, e.g. /task queue, introduces the task
#                                    file itself — unclaimed, not yet on `main`; claim
#                                    procedure differs from "free", see address-pr
#                                    SKILL.md §1.6) | "owned:<by>" | "untracked" (PR
#                                    maps to no task, or only amends the journal record
#                                    of an already-closed task: T20261207-165038) | "unknown" (task file
#                                    unresolvable — caller defers).
#   pr-head-claim <pr-number>    → "mine" | "none" | "other" | "unknown": the claim the PR HEAD carries on
#                                    its task file while `main` holds none (entry-gate.sh, T20261217-307599).
#   pr-parked-docs <pr-number>   → "parked-docs" | "no": a docs-only PR on a parked, unclaimed task that
#                                    un-parks nothing (entry-gate.sh, T20261217-307599).
#   reclaimable <task-id> [days] [--hours <n>] [--exclude-pr <n>] → "reclaimable" | "live".
#                                    Stale iff the relevant activity signal exceeds
#                                    the window: commit date on `main` for a no-PR
#                                    task, or the open PR's last activity (updatedAt)
#                                    for an open-PR task. Open PRs no longer
#                                    auto-block reclaim (T20260622-404636).
#                                    The window is in HOURS (T20261215-363036):
#                                    TASK_CLAIM_STALE_HOURS (default 12; the legacy
#                                    TASK_CLAIM_STALE_DAYS and the positional [days]
#                                    still work). What this machine knows about the
#                                    holder (_tc_host_state) changes it: a removed
#                                    clone is reclaimable at once, an ended session
#                                    waits TASK_CLAIM_DEAD_HOURS (1), a verified-live
#                                    session TASK_CLAIM_ALIVE_HOURS (48). The taker's
#                                    own PRs (_tc_own_heads) are not activity.
#   claimant-id                  → prints this session's claimant id (<machine>:<working-dir>)
#
# Frontmatter edits are best-effort-safe: they operate ONLY within the first
# `---`...`---` fence and never touch the body. All operations are idempotent.

set -uo pipefail

_TC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$_TC_DIR/_lib.sh"   # identity helpers: session_machine, session_clone_path
# shellcheck source=/dev/null
source "$_TC_DIR/lock.sh"         # lock_acquire, for the claimant cache
# shellcheck source=/dev/null
source "$_TC_DIR/claimant-cache.sh"  # reverse lookup, T20261012-342180
# shellcheck source=/dev/null
source "$_TC_DIR/clone-lock.sh"  # per-clone agent lock (T20261019-187676)
# shellcheck source=/dev/null
source "$_TC_DIR/lint_probe.sh"  # lint_probe_allows (T20261216-857937)
# shellcheck source=/dev/null
source "$_TC_DIR/claimant-id.sh"  # claimant_id + claimant_is_current_shape — the
                                  # ONE definition of the claimant identity,
                                  # shared with hud-lib.sh

# Where task files live, relative to repo root. Resolved at call time
# (via _tc_task_dir) so tests and other repos can override TASK_CLAIM_DIR.
_tc_task_dir() { printf '%s' "${TASK_CLAIM_DIR:-dev/TODO}"; }

# --- Identity ----------------------------------------------------------------

_tc_claimant_id() {
  # "cc1-<machine-id>:<path-hash>" — see claimant-id.sh for the format and why
  # each half looks the way it does. Still the (machine, clone-path) pair
  # semantically: stable across CC invocations in the SAME clone (one clone =
  # one session), so a new /drive or ccxp run supersedes its OWN prior claim
  # instead of stacking a new one, and globally unique when two machines share
  # a /home/... path.
  #
  # T20260911-698434 replaced the plaintext "<hostname>:<clone-path>" form. Two
  # reasons, in order of severity: `hostname` is not stable on one machine
  # (mDNS/MagicDNS/ComputerName disagree and change under you), which produced
  # false "owned by another agent" verdicts against a task's own live owner;
  # and the value lands on `main`, so it published a machine name, an OS
  # username and a filesystem path into a public repo.
  #
  # Fails CLOSED (empty + nonzero) rather than degrading to a hostname, so a
  # caller can never write a half-formed or PII-bearing claim.
  claimant_id
}

# Where PARKING task files live — derived from the TODO dir so a TASK_CLAIM_DIR
# override (tests, other repos) relocates both in lockstep. release-others (formerly release-mine) scans
# TODO + PARKING because a parked task can still carry this session's claim.
_tc_parking_dir() {
  if [ -n "${TASK_CLAIM_PARKING_DIR:-}" ]; then printf '%s' "$TASK_CLAIM_PARKING_DIR"; return; fi
  # Sibling of the task dir (dev/TODO → dev/PARKING). Always derive from the
  # resolved task dir — never a cwd-relative literal — so a TASK_CLAIM_DIR
  # override (or a non-/TODO layout) can't make release-others (formerly release-mine) scan/mutate an
  # unrelated dev/PARKING in the caller's cwd.
  local td; td="$(_tc_task_dir)"
  printf '%s/PARKING' "$(dirname "$td")"
}

_tc_journal_dir() {
  # Sibling of the task dir (dev/TODO -> dev/JOURNAL), where a closed task lives.
  local td; td="$(_tc_task_dir)"
  printf '%s/JOURNAL' "$(dirname "$td")"
}

# --- Frontmatter get/set (pure; operate only within the first --- fence) -----

_tc_fm_get() {
  # $1 file  $2 field → echo the field's value (trimmed), or empty. First fence only.
  local file="$1" field="$2"
  [ -r "$file" ] || return 1
  awk -v f="$field" '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---"  { exit }
    infm {
      # anchored "field:" at line start; capture the remainder verbatim
      if (index($0, f":") == 1) {
        v = substr($0, length(f) + 2)        # drop "field:"
        sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
        print v; exit
      }
    }
  ' "$file"
}

_tc_fm_set() {
  # $1 file  $2 field  $3 value → set/insert "field: value" within the first
  # fence (replace if present, else insert before the closing ---). An empty
  # value writes a bare "field:" (no trailing space). Atomic.
  #
  # T20260925-383305: a plain YAML scalar can fold across multiple lines when
  # continuation lines are indented more than the key (e.g. a narrated
  # `status: Review — SUPERVISED (needs a human\n  with real access...)`).
  # Once the matched field's FIRST line is replaced, every line immediately
  # following it that is EITHER indented OR blank is a continuation of the
  # OLD value and must be consumed (not printed), or it survives as orphaned
  # garbage under the new value. The `skipping` state below does exactly
  # that; it clears on the first non-blank, non-indented line — a new
  # "key:" at column 0, or the closing fence, neither of which is ever
  # indented or blank — which then falls through to the normal per-line
  # handling for that line. The blank-line case matters: a plain scalar's
  # folded value can legitimately contain a blank line mid-fold, and a
  # whitespace-only skip test (`/^[ \t]/`) would wrongly stop skipping right
  # there, leaking every continuation line AFTER the blank one.
  local file="$1" field="$2" value="$3" line tmp
  [ -w "$file" ] || { _session_log "task_claim: not writable: $file"; return 1; }
  if [ -n "$value" ]; then line="$field: $value"; else line="$field:"; fi
  tmp="$(mktemp "${file}.tc.XXXXXX")" || return 1
  cp -p "$file" "$tmp" || { rm -f "$tmp"; return 1; }   # mktemp's 600 must not become the task file's mode
  # repl travels via ENVIRON, not -v: awk -v interprets backslash escapes, which
  # would mangle a value such as a hand-assigned claimant containing "\\".
  TC_REPL="$line" awk -v f="$field" '
    BEGIN { infm = 0; done = 0; opened = 0; skipping = 0 }
    NR==1 && $0=="---" { infm = 1; opened = 1; print; next }
    {
      if (skipping) {
        if ($0 == "" || $0 ~ /^[ \t]/) { next }  # continuation (indented OR blank) — consume
        skipping = 0                             # first non-blank, non-indented line — stop
      }
      if (infm && $0=="---") {              # closing fence
        if (!done) { print ENVIRON["TC_REPL"]; done = 1 }
        infm = 0; print; next
      }
      if (infm && !done && index($0, f":") == 1) {
        print ENVIRON["TC_REPL"]; done = 1; skipping = 1; next   # replace existing; consume its continuation lines
      }
      print
    }
    END {
      # No frontmatter fence at all → do not fabricate one (task files must
      # have frontmatter). opened guards that pathological case.
      if (!opened) exit 0
    }
  ' "$file" > "$tmp" || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$file"
}

# --- scheduled: reality-stamp helpers ----------------------------------------

_tc_current_monday() {
  # Print the ISO date (YYYY-MM-DD) of the Monday that starts the current week.
  # Respects SESSION_TODAY env var for testability (same hook as iteration.sh).
  local today
  today="${SESSION_TODAY:-$(date +%F)}"
  python3 -c "
import datetime, sys
try:
    d = datetime.date.fromisoformat('${today}')
    print((d - datetime.timedelta(days=d.weekday())).isoformat())
except Exception:
    sys.exit(1)
"
}

_tc_stamp_scheduled_if_needed() {
  # Stamp scheduled: = current Monday iff the field is empty/missing OR set to
  # a future Monday (early-pickup — task was scheduled ahead but work starts now).
  # A past scheduled: is a historical record and is left untouched.
  # Idempotent: calling twice with the same current Monday is a no-op.
  local file="$1" cur_monday existing
  cur_monday="$(_tc_current_monday)" || return 1
  existing="$(_tc_fm_get "$file" scheduled)"
  if [ -z "$existing" ] || [[ "$existing" > "$cur_monday" ]]; then
    _tc_fm_set "$file" scheduled "$cur_monday" || return 1
  fi
}

# --- The own-or-defer decision (the anti-steal core) -------------------------

_tc_legacy_claimant_id() {
  # This clone's pre-6.2.1 identity, or empty (see claimant_legacy_id).
  claimant_legacy_id 2>/dev/null || true
}

_tc_decide() {
  # $1 current-claimant (may be empty)  $2 my-id → "none" | "mine" | "other".
  local cur="$1" mine="$2"
  if [ -z "$cur" ] || [ "$cur" = "none" ]; then printf 'none'; return 0; fi
  if [ "$cur" = "$mine" ]; then printf 'mine'; return 0; fi
  # Same clone, identity derived under plugin <= 6.2.0 (T20261109-274750).
  # Only a current-shape value can be a legacy-derived id, so skip the derivation
  # (file reads + sha) for human overrides and plaintext legacy claims.
  if claimant_is_current_shape "$cur" && [ "$cur" = "$(_tc_legacy_claimant_id)" ]; then printf 'mine'; return 0; fi
  printf 'other'
}

# --- The reclaim decision (pure; git/gh facts gathered by the caller) --------

_tc_reclaim_decide() {
  # $1 status  $2 claimed_by  $3 commit_days  $4 pr_days  $5 stale_days
  # $6 (optional) live_signal — "1" if the caller observed an in-progress
  #    GH Actions run or a live local PID for this claim, else empty/"0".
  #   → "reclaimable" | "live"
  #
  # A claim is reclaimable only when actively-claimed (In Progress/Review
  # with a claimant) AND BOTH activity signals
  # exceed the window (a gone clone needs neither; see host_state below):
  #   - commit_days: days since the last commit mentioning the id on `main`
  #     (large when none — incl. an open-PR task whose work sits on an unmerged
  #     branch, invisible to `git log` on main);
  #   - pr_days: days since the open PR's last activity (updatedAt — captures
  #     pushes, comments, reviews), or large when there is NO open PR.
  #
  # An open PR no longer auto-blocks reclaim. The old `has_pr=1 -> live` rule was
  # too conservative: it leaked a dead session's open-PR task forever, which was
  # the recurring pain (T20260622-404636). Now the PR's OWN activity gates it —
  # a PR touched within the window is live, an abandoned one is reclaimable.
  # Because the irrelevant signal is large (no-PR task -> pr_days large; open-PR
  # work-on-branch -> commit_days large), the AND reduces to "the RELEVANT signal
  # is stale", so the no-PR behaviour is unchanged and open-PR tasks gain a
  # PR-activity-gated reclaim path.
  #
  # Two pre-checks (T20260724-312324) run BEFORE the staleness window, either
  # one short-circuiting straight to "live":
  #   1. Non-session claimant format — a claimed_by that matches NEITHER the
  #      current "<host>:<path>" shape (_tc_claimant_id, contains ':/') NOR
  #      the legacy "<sid>@<machine>" shape (contains '@', pre-T20260615-169917
  #      — ages out via this same staleness window, see
  #      "legacy <sid>@<machine> claim still parses, defers, and clears" in
  #      tests/task_claim.bats) is a deliberate human override
  #      (e.g. `claimed_by: Alex`) and is NEVER auto-reclaimable, regardless of
  #      activity staleness.
  #   2. Caller-observed liveness signal — an in-progress GH Actions run or a
  #      live local PID referencing this claim. Gathering it is impure
  #      (gh/ps I/O), so the caller (_tc_reclaimable) computes it and passes
  #      the verdict in as $6, keeping this function pure/unit-testable.
  #
  # $7..$9 (T20261215-363036, all optional): what the caller knows about the
  # holder on THIS machine, from _tc_host_state, and the windows that go with it.
  # The numbers are in whatever unit $3..$5 use (hours in production).
  #   $7 host_state — gone | dead | alive | unknown (empty reads unknown)
  #   $8 dead window  (default: the base window $5)
  #   $9 alive window (default: the base window $5)
  # gone: the claimant clone no longer exists, so no session can act under the
  # id: reclaimable with no wait. dead: the holder's session is over, so the
  # dead window replaces the base one. alive: a verified live session keeps
  # the longer alive window. The pre-checks and live_signal still run first.
  local status="$1" claimed_by="$2" commit_days="$3" pr_days="$4" stale="$5" live_signal="${6:-}"
  local host_state="${7:-}" dead_stale="${8:-}" alive_stale="${9:-}"
  # Prefix match, not exact match (T20260925-244717): a narrated status
  # (e.g. "Review — implementation complete, PR #3416 open", per the /task
  # convention of appending free-form narration after the leading token)
  # must still enter the staleness window below, not fall straight to the
  # "live" default the way an unrecognized status does.
  case "$status" in
    "In Progress"|"In Progress "*|Review|Review\ *) : ;;
    # A gone clone (T20261219-379897) is reclaimable in ANY status, but only
    # after the pre-checks below (empty claim, human override, live signal)
    # have run; anything else in another status stays live.
    *) [ "$host_state" = "gone" ] || { printf 'live'; return 0; } ;;
  esac
  if [ -z "$claimed_by" ] || [ "$claimed_by" = "none" ]; then printf 'live'; return 0; fi
  case "$claimed_by" in
    *:/*) : ;;  # session-shaped: current "<host>:<path>"
    *)
      # Legacy "<sid>@<machine>" shape (pre-T20260615-169917) — a hex session
      # id of 6+ chars before the '@' (every real example is 8 hex chars,
      # e.g. deadbeef@buildhost, 8d907ecf@buildhost; 6 is a conservative
      # floor). A bare
      # '*@*' match is too loose: a human override that happens to contain
      # '@' (an email address, an '@'-mention) would misclassify as
      # session-shaped and lose its "never auto-reclaimable" protection —
      # caught in code review, T20260724-312324.
      if [[ "$claimed_by" =~ ^cc1-[0-9a-f]{8}:[0-9a-f]{16}$ ]]; then
        # Current "cc1-<machine-id>:<path-hash>" shape (T20260911-698434).
        # ONE-WAY DOOR: this arm must survive a revert of the code that
        # WRITES the shape. Reverting both would leave every live cc1-
        # claim matching neither arm, falling through to the
        # human-override branch below, and becoming permanently
        # unreclaimable — a silent repo-wide stranding. Reader landed
        # before the writer for exactly this reason; drop it only after
        # no cc1- claim exists anywhere.
        # Anchored rather than a `cc1-*` glob so a real hostname that
        # merely begins "cc1-" can never be mistaken for this shape,
        # independently of arm ordering (a legacy plaintext claim like
        # `cc1-box:/home/x` still matches the `*:/*` arm above first).
        : # session-shaped — subject to the staleness window
      elif [[ "$claimed_by" =~ ^[0-9a-fA-F]{6,}@ ]]; then
        : # session-shaped — subject to the staleness window
      else
        printf 'live'; return 0  # non-session claimant — human-assigned, never auto-reclaimable
      fi
      ;;
  esac
  if [ "$live_signal" = "1" ]; then printf 'live'; return 0; fi
  case "$host_state" in
    gone) printf 'reclaimable'; return 0 ;;
    orphan)
      # The clone lock says the holder's agent is gone (crash, kill, reboot). Reclaimable
      # at once, but only when nothing is in flight: an "In Progress" status and no recent
      # PR activity. Review or a live PR keeps the base window (never the shorter dead one).
      case "$status" in
        "In Progress"|"In Progress "*) [ "${pr_days:-0}" -ge "$stale" ] 2>/dev/null && { printf 'reclaimable'; return 0; } ;;
      esac ;;
    dead)  [ -z "$dead_stale" ] || stale="$dead_stale" ;;
    alive) [ -z "$alive_stale" ] || stale="$alive_stale" ;;
  esac
  if [ "${commit_days:-0}" -ge "$stale" ] 2>/dev/null && [ "${pr_days:-0}" -ge "$stale" ] 2>/dev/null; then
    printf 'reclaimable'
  else
    printf 'live'
  fi
}

# --- File lookup -------------------------------------------------------------

_tc_find_file() {
  # $1 task-id → echo path to the task file under the task dir, or empty (+ nonzero).
  local id="$1" dir m
  dir="$(_tc_task_dir)"
  for m in "$dir/$id"*.md; do
    [ -e "$m" ] && { printf '%s' "$m"; return 0; }
  done
  return 1
}

_tc_find_file_anydir() {
  # $1 task-id → echo path under TODO **or PARKING**, or empty (+ nonzero).
  # release-others' except-id resolution needs this: the task about to be picked
  # may be a PARKED task being resumed, and a TODO-only lookup would fail to
  # protect it — release-others would then clear the very claim it was told to keep.
  local id="$1" dir m
  for dir in "$(_tc_task_dir)" "$(_tc_parking_dir)"; do
    for m in "$dir/$id"*.md; do
      [ -e "$m" ] && { printf '%s' "$m"; return 0; }
    done
  done
  return 1
}

# --- I/O: git-progress liveness ---------------------------------------------

_tc_hours_since_last_commit() {
  # $1 task-id → whole hours since the most recent commit mentioning the id on
  # the current branch, or a large number if none. Uses committer date.
  # (Hours since T20261215-363036; the window used to be days.)
  local id="$1" last now
  last="$(git log -1 --format=%ct --grep="$id" 2>/dev/null || true)"
  [ -n "$last" ] || { printf '99999'; return 0; }
  now="$(date +%s)"
  printf '%d' $(( (now - last) / 3600 ))
}

_tc_iso_to_epoch() {
  # $1 ISO-8601 UTC → epoch seconds, or empty. GNU date then BSD date.
  local iso="$1" e
  e="$(date -u -d "$iso" +%s 2>/dev/null)" && { printf '%s' "$e"; return 0; }
  e="$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$iso" +%s 2>/dev/null)" && { printf '%s' "$e"; return 0; }
  printf ''
}

_tc_pick_pr_field() {
  # $1 task-id  $2 field-name  $3 open-PRs JSON (array of {updatedAt, headRefName, body, title})
  #   → the <field-name> value off the most-recently-updated PR that references
  #     the id by HEAD BRANCH (`t<digits>-…`), body, or title — or empty. Pure
  #     (no I/O), unit-tested. Shared matcher behind _tc_pick_pr_updated_at and
  #     _tc_pick_pr_head_ref (T20260724-312324) — same match set, each caller
  #     just picks a different field off the winning PR.
  #
  # Why match the BRANCH locally (T20260622-404636): a task-tracked PR can carry
  # its id only in the branch name, and `gh ... --search "<id>"` does NOT index
  # headRefName — a bare-term search returns nothing, the PR reads as "no open
  # PR" (99999 -> stale -> FALSE reclaim of a live PR). The branch is the
  # load-bearing signal: `/drive` Phase 4 and `/pr land` ALWAYS name the branch
  # `t<id>-…`, so every conventionally-created PR is matched here.
  #
  # BY DESIGN — agreement with session_pr_task_id holds on every task-tracked PR
  # (T20260625-733429, resolving T20260622-404636's HIGH finding). session_pr_task_id
  # (the pr-owner resolver) has a THIRD signal this picker does not replicate — a
  # commit-messageHeadline scan — so on paper a PR carrying its id ONLY in commit
  # subjects (non-`t<id>-…` branch AND no id in body/title) resolves there but is
  # missed here. That asymmetry is UNREACHABLE in the reclaim path, this picker's
  # only consumers: _tc_reclaimable (via reclaim_sweep.sh) and _tc_has_live_run
  # run solely against `claimed_by:` task files, and a claimed task's PR is created
  # by /drive Phase 4 or /pr land, which ALWAYS name the branch `t<id>-…` — signal #1,
  # keyed by BOTH session_pr_task_id and this picker. So every task-tracked PR a
  # claim could have is matched here; a commit-only-id PR is non-task-tracked by
  # construction (no convention created it) and so is never a claimed task's live
  # PR. Replicating signal #3 would need a per-PR commits fetch (N+1 gh calls over
  # every open PR, every reclaim tick) to protect a PR type no tooling produces —
  # the wrong tradeoff. Both halves of the invariant are pinned in
  # tests/task_claim.bats ("matches a BRANCH-named PR (id only in headRefName)" +
  # "commit-only-id PR is by-design unmatched").
  # $4 (optional, T20261215-363036): head branches to leave out, one per line:
  # the taker's own PRs are not the holder's activity (see _tc_own_heads).
  local id="$1" field="$2" json="$3" skip="${4:-}" head_token
  head_token="$(printf '%s' "$id" | sed 's/^T/t/')"
  printf '%s' "$json" | python3 -c '
import json, sys
tid, h, field, skip = sys.argv[1], sys.argv[2], sys.argv[3], set(sys.argv[4].split("\n"))
try:
    arr = json.load(sys.stdin)
except Exception:
    sys.exit(0)
m = [p for p in arr
     if (p.get("headRefName") or "") not in skip
     and ((p.get("headRefName") or "").startswith(h)
          or tid in (p.get("body") or "")
          or tid in (p.get("title") or ""))]
m.sort(key=lambda p: p.get("updatedAt") or "")
print((m[-1].get(field) or "") if m else "")
' "$id" "$head_token" "$field" "$skip" 2>/dev/null
}

_tc_own_heads() {
  # $1 task-id → head branches of the TAKER's own work on this task, one per
  # line (T20261215-363036): the claim branch t<id>-claim (claim bookkeeping,
  # never the holder's work) and the branch checked out in the calling
  # worktree when it is a t<id>- branch. A GitHub login cannot tell the taker
  # from the holder (one account serves every session), so ownership is by branch.
  local id="$1" head cur
  head="$(printf '%s' "$id" | sed 's/^T/t/')"
  printf '%s\n' "${head}-claim"
  cur="$(git symbolic-ref --short -q HEAD 2>/dev/null || true)"
  case "$cur" in "$head"*) printf '%s\n' "$cur" ;; esac
  return 0
}

_tc_pick_pr_updated_at() {
  # $1 task-id  $2 open-PRs JSON  [$3 heads to skip] → updatedAt of the matched PR. See
  # _tc_pick_pr_field for the match semantics (T20260622-404636/T20260625-733429).
  _tc_pick_pr_field "$1" updatedAt "$2" "${3:-}"
}

_tc_pick_pr_head_ref() {
  # $1 task-id  $2 open-PRs JSON → headRefName of the same matched PR (see
  # _tc_pick_pr_field) — the branch _tc_has_live_run checks GH Actions run
  # status against (T20260724-312324).
  _tc_pick_pr_field "$1" headRefName "$2" "${3:-}"
}

_tc_host_state() {
  # $1 claimed_by  $2 claimed_session (last 8 characters of the holder's session
  # id, may be empty) → gone | orphan | dead | alive | unknown (T20261215-363036;
  # orphan and the clone-lock lookup: T20261019-187676).
  # What THIS machine knows about the holder; every doubt says unknown, which the
  # decision treats as no information (the base window). Read-only.
  #   gone    the claimant clone no longer exists. The id is a hash of the clone
  #           path, so no session can act under it: wins over a live record. The
  #           parent directory must exist and not be empty (an unmounted volume
  #           leaves an empty mount point).
  #   alive   a live record in the plugin's session registry (session.sh) carries
  #           the suffix as its id or one of its aliases (a /clear rotates the
  #           id), or works in the clone (cwd or active repo).
  #   dead    only a dead record carries the suffix AND its heartbeat stopped at
  #           least TASK_CLAIM_DEAD_HOURS ago: positive evidence the session
  #           ended (a missing record is unknown, not dead; a record whose pid
  #           is dead but still heartbeats was registered under the wrong pid).
  # The registry is trusted only when it knows the CALLING session, so a broken
  # or empty registry can never read as "everyone is dead".
  local by="${1:-}" sfx="${2:-}" mid cpath parent file list me hit key deadsec="${TASK_CLAIM_DEAD_HOURS:-1}"
  [[ "$deadsec" =~ ^[0-9]+$ ]] || deadsec=1
  deadsec=$(( 10#$deadsec * 3600 ))
  claimant_is_current_shape "$by" || { printf 'unknown'; return 0; }
  mid="$(claimant_machine_id 2>/dev/null)" || { printf 'unknown'; return 0; }
  [ "${by%%:*}" = "cc1-$mid" ] || { printf 'unknown'; return 0; }
  file="$(claimant_cache_file 2>/dev/null)" || file=""
  cpath=""
  if [ -n "$file" ] && [ -f "$file" ]; then
    cpath="$(awk -F'\t' -v id="$by" '$1 == id {print $2; exit}' "$file" 2>/dev/null)"
  fi
  if [ -n "$cpath" ] && [ ! -d "$cpath" ]; then
    parent="${cpath%/*}"
    if [ -n "$parent" ] && [ -d "$parent" ] && [ -n "$(ls -A "$parent" 2>/dev/null | head -n 1)" ]; then
      printf 'gone'
    else
      printf 'unknown'
    fi
    return 0
  fi
  # The clone lock (T20261019-187676): the exact answer to "is that clone's agent alive?".
  # Needs no cache row (the key is the path-hash half of the id). Skipped without peer mode.
  if [ "${CCXP_PEER_MODE:-1}" != 0 ] && key="$(clone_lock_key_of "$by")"; then
    case "$(clone_lock_state "$key" 2>/dev/null)" in
      held|mine) printf 'alive'; return 0 ;;
      stale:*)   printf 'orphan'; return 0 ;;
    esac
  fi
  [ -n "$cpath" ] || { printf 'unknown'; return 0; }
  command -v jq >/dev/null 2>&1 || { printf 'unknown'; return 0; }
  me="${CLAUDE_CODE_SESSION_ID:-}"
  [ -n "$me" ] || { printf 'unknown'; return 0; }
  list="$(bash "$_TC_DIR/session.sh" list --all --json 2>/dev/null)" || { printf 'unknown'; return 0; }
  [ -n "$list" ] || { printf 'unknown'; return 0; }
  hit="$(jq -r --arg me "$me" --arg sfx "$sfx" --arg cp "$cpath" --argjson dsec "$deadsec" --argjson now "$(date +%s)" '
    def ids: [.session] + (.aliases // []);
    def known: ([.[] | select(.live) | ids[] | select(. == $me)] | length) > 0;
    def inclone(p): (p // "") as $q | $q == $cp or ($q | startswith($cp + "/"));
    if (type != "array") or (known | not) then "unknown"
    elif ([.[] | select(.live) | select(
            ($sfx != "" and (ids | map(endswith($sfx)) | any)) or inclone(.cwd) or inclone(.active_repo_path))] | length) > 0 then "alive"
    elif $sfx != "" and ([.[] | select(.live == false) | select((.last_seen_ts // 0) > 0 and ($now - .last_seen_ts) >= $dsec)
            | select(ids | map(endswith($sfx)) | any)] | length) > 0 then "dead"
    else "unknown" end' <<<"$list" 2>/dev/null)" || { printf 'unknown'; return 0; }
  case "$hit" in alive|dead) printf '%s' "$hit" ;; *) printf 'unknown' ;; esac
}

_tc_origin_is_github() {
  # 0 when this clone has a hosted origin, so a PR list that cannot be read means
  # "unknown", not "no PRs". Any remote that is not a local path counts: an ssh
  # alias (git@github-work:org/repo.git) never contains "github.com" itself.
  local url
  url="$(git remote get-url origin 2>/dev/null)" || return 1
  case "$url" in ""|/*|.*|file:*) return 1 ;; *) return 0 ;; esac
}

_tc_json_array() {
  # stdin is a JSON array (an unparseable answer is an unreadable one, not "no PRs")
  python3 -c 'import json, sys; sys.exit(0 if isinstance(json.load(sys.stdin), list) else 1)' 2>/dev/null
}

_tc_has_live_run() {
  # $1 task-id → "1" if there is an in-progress/queued/pending-approval GH
  # Actions run on the branch of this task's open PR, else empty.
  # Cross-host-safe (no PID/host assumptions — works regardless of which box
  # the claim was made from); this is the "always-available" liveness signal
  # T20260724-312324 calls out over a same-host PID check. Best-effort: any
  # gh/network failure resolves to "not live" — fails toward the pre-existing
  # staleness-window behavior, never toward blocking a genuinely dead claim
  # from reclaim.
  local id="$1" pr_json head statuses
  # In a GitHub repo an unreadable PR list reads as live (see _tc_pr_activity_hours).
  local unreadable=""
  _tc_origin_is_github && unreadable=1
  pr_json="$(_session_gh pr list --state open --limit 200 \
             --json headRefName,body,title,updatedAt 2>/dev/null)" || { printf '%s' "$unreadable"; return 0; }
  [ -n "$pr_json" ] || { printf '%s' "$unreadable"; return 0; }
  _tc_json_array <<<"$pr_json" || { printf '%s' "$unreadable"; return 0; }
  head="$(_tc_pick_pr_head_ref "$id" "$pr_json" "$(_tc_own_heads "$id")")"
  [ -n "$head" ] || { printf ''; return 0; }
  statuses="$(_session_gh run list --branch "$head" --limit 5 \
              --json status --jq '.[].status' 2>/dev/null || true)"
  # requested/pending cover a run awaiting environment approval — still live,
  # not just in_progress/queued/waiting (code review, T20260724-312324).
  if grep -qE '^(in_progress|queued|waiting|requested|pending)$' <<<"$statuses"; then
    printf '1'
  else
    printf ''
  fi
}

_tc_pr_activity_hours() {
  # $1 task-id → whole hours since the most-recently-active OPEN PR referencing the
  # id was last touched (updatedAt: push / comment / review), or a large number
  # when there is NO open PR. Lets an actively-driven PR read as live even with
  # no NEW commits, while an abandoned open PR ages into reclaimability.
  # The taker's own PRs (_tc_own_heads) are not the holder's activity
  # (T20261215-363036).
  local id="$1" json ts last now
  # In a GitHub repo an unreadable list (gh failed, no answer) is NOT "no open
  # PR": it reads as activity right now, so an offline sweep frees nothing
  # (T20261215-363036: the shorter window made the old fail-open reading
  # dangerous). A repo with no GitHub origin never has PRs, so there it stays "none".
  local unreadable=99999
  _tc_origin_is_github && unreadable=0
  json="$(_session_gh pr list --state open --limit 200 \
          --json updatedAt,headRefName,body,title 2>/dev/null)" || { printf '%s' "$unreadable"; return 0; }
  [ -n "$json" ] || { printf '%s' "$unreadable"; return 0; }
  _tc_json_array <<<"$json" || { printf '%s' "$unreadable"; return 0; }
  ts="$(_tc_pick_pr_updated_at "$id" "$json" "$(_tc_own_heads "$id")")"
  [ -n "$ts" ] || { printf '99999'; return 0; }
  last="$(_tc_iso_to_epoch "$ts")"
  [ -n "$last" ] || { printf '99999'; return 0; }
  now="$(date +%s)"
  printf '%d' $(( (now - last) / 3600 ))
}

# --- Verbs -------------------------------------------------------------------

# $1 claimed_by  $2 my-clone-path → 0 when $1 is a LEGACY "<host>:<path>" claim
# written by this very clone before T20260911-698434 changed the format.
#
# Migration path for claims already on `main`. _tc_acquire only overwrites
# claimed_by in the `none` branch; a legacy self-claim looks like `other` (a
# value is present and does not string-match the new id), so without this it
# would refuse forever and a human would have to hand-edit every claimed task.
#
# Deliberately narrow: LEGACY SHAPE ONLY (contains ':/' — a current cc1- value
# can never reach here) and the path half must be exactly this clone. It does
# NOT compare the host half, because the whole bug being fixed is that the host
# half drifts on one machine — requiring it to match would fail precisely the
# case this exists to rescue.
#
# Residual risk, accepted knowingly: two machines sharing an identical clone
# path (say /home/ci/repo on two CI boxes) can each read the other's legacy
# claim as their own during the migration window. The merge-to-`main` still
# arbitrates the real lock — both would re-stamp different cc1- ids and the
# second merge conflicts — so this changes who wins a race, not whether the
# lock holds. The window closes as soon as each claim is re-stamped.
_tc_is_legacy_self_claim() {
  local claimed_by="$1" my_path="$2"
  [ -n "$claimed_by" ] && [ -n "$my_path" ] || return 1
  case "$claimed_by" in *:/*) : ;; *) return 1 ;; esac
  [ "${claimed_by#*:}" = "$my_path" ]
}

# "ccxp" | "interactive" for THIS clone. Written alongside claimed_by because
# the claimant id's path half is now a hash: attribution used to recover the
# clone path from claimed_by and test it against ATTRIBUTION_CRONTAB_CCXP_PATHS, which a
# hash makes impossible (T20260911-698434). A coarse role token is all
# attribution ever consumed, carries no PII, and — unlike a path hash — stays
# comparable from another machine at standup time.
#
# Resolution order mirrors _attribution_load_env: an exported value wins, then
# $ENV_FILE, then <profile>/.env; skipped under BATS unless ENV_FILE points at a
# fixture, to keep tests hermetic.
_tc_claimed_role() {
  local path="${1:-}" list p
  [ -n "$path" ] || path="$(claimant_clone_path)"
  list="${ATTRIBUTION_CRONTAB_CCXP_PATHS:-${ATTRIBUTION_CCXP_PATHS:-}}"
  if [ -z "$list" ]; then
    if [ -n "${ENV_FILE:-}" ]; then
      # shellcheck disable=SC1090
      [ -f "$ENV_FILE" ] && source "$ENV_FILE"
    elif [ -z "${BATS_TEST_TMPDIR:-}" ] && _tc_envf="$(ccxp_first_env_file 2>/dev/null)"; then
      # shellcheck disable=SC1090
      source "$_tc_envf"
    fi
    list="${ATTRIBUTION_CRONTAB_CCXP_PATHS:-${ATTRIBUTION_CCXP_PATHS:-}}"
  fi
  local IFS=':'
  for p in $list; do
    [ -n "$p" ] || continue
    [ "$path" = "$p" ] && { printf 'ccxp'; return 0; }
  done
  printf 'interactive'
}

_tc_warn_local_only() {
  # $1 task-id. `acquire` only edits the working-tree file; the lock exists once
  # the claim merges to `main` (T20260826-280188). stderr, so stdout parsers keep working.
  [ -z "${TASK_CLAIM_QUIET:-}" ] || return 0   # test hook: keeps older `run` assertions on $output exact
  _session_log "task_claim: local-only: the claim on $1 is not held until the claim PR merges to main (already merged? then ignore; verify with: task_claim.sh verify-landed $1 [--repo <hub-owner/repo>])"
}

# claimed_session (T20261215-363036): the last 8 characters of the holder's session
# id, written beside claimed_by so any reader on this machine can ask the session
# registry whether that session is still alive. claimed_by itself never carries it:
# the identity must stay equal across restarts of the same clone.
_tc_session_suffix() {
  # Only 8 lowercase hex characters are written: the takeover verifier accepts
  # nothing else, and a non-hex id (the pid-based fallback of session.sh) says nothing.
  local s="${CLAUDE_CODE_SESSION_ID:-}"
  [ "${#s}" -ge 8 ] || { printf ''; return 0; }
  s="${s: -8}"
  [[ "$s" =~ ^[0-9a-f]{8}$ ]] || { printf ''; return 0; }
  printf '%s' "$s"
}

_tc_fm_set_runtime() {
  # $1 file  $2 key  $3 value → _tc_fm_set, but only when the target repo's task lint allows the
  # key (T20261216-857937): a consumer pinned to an older lint would reject it and turn the claim
  # PR red. A skipped key is simply absent, which every reader already tolerates.
  lint_probe_allows "$1" "$2" || return 0
  _tc_fm_set "$1" "$2" "$3"
}

_tc_stamp_session() {
  # $1 file → set claimed_session from this session; with no session id, clear a stale value
  # but never insert an empty key.
  local sfx; sfx="$(_tc_session_suffix)"
  if [ -n "$sfx" ]; then _tc_fm_set_runtime "$1" claimed_session "$sfx"
  else _tc_clear_session "$1"; fi
}

_tc_clear_session() {
  [ -z "$(_tc_fm_get "$1" claimed_session)" ] || _tc_fm_set "$1" claimed_session ""
}

_tc_clear_takeover_record() {
  # Clear claimed_takeover_from only when present, so an ordinary release never
  # inserts an empty key into tasks that never had a forced takeover.
  [ -z "$(_tc_fm_get "$1" claimed_takeover_from)" ] || _tc_fm_set "$1" claimed_takeover_from ""
}

_tc_acquire() {
  local _rc
  _tc_acquire_inner "$@"; _rc=$?
  # Remember what this id stands for on this box (informational, best-effort).
  [ "$_rc" -eq 0 ] && claimant_cache_record "$(_tc_claimant_id 2>/dev/null)" >/dev/null 2>&1 || true
  return "$_rc"
}

_tc_take_seat() {
  # $1 this clone's claimant id. Takes the clone lock (_session/clone-lock.sh): one live
  # agent per clone. rc 4 when another live session holds this clone (T20261019-187676);
  # rc 1 when this agent cannot be identified (fail closed, like the claimant id).
  # Skipped with CCXP_PEER_MODE=0 and for a claimant id that is not the current shape.
  local key out rc
  [ "${CCXP_PEER_MODE:-1}" != 0 ] || return 0
  key="$(clone_lock_key_of "$1")" || return 0
  out="$(clone_lock_acquire "$key" 2>/dev/null)"; rc=$?
  case "$rc" in
    0) return 0 ;;
    3) _session_log "task_claim: seat-held:${out#held:} — another live session already works in this clone; use /task claim from a different clone or worktree, or 'task_claim.sh unlock <T<id>|key> --force' if that session is frozen"; printf 'seat-held:%s\n' "${out#held:}"; return 4 ;;
    2) _session_log "task_claim: cannot identify this agent (no CLAUDE_PID and no claude ancestor) — refusing to claim"; return 1 ;;
    *) _session_log "task_claim: could not take the clone lock — refusing to claim"; return 1 ;;
  esac
}

_tc_unlock() {
  # unlock <T<id>|key> [--force]: show the holder of a clone lock; with --force remove it
  # (human override for a frozen live holder). A task id resolves to its claimant's clone.
  local arg="${1:-}" force=0 key file cur
  [ $# -eq 0 ] || shift
  [ "${1:-}" = "--force" ] && force=1
  [ -n "$arg" ] || { _session_log "usage: task_claim.sh unlock <T<id>|key> [--force]"; return 64; }
  if [[ "$arg" =~ ^[0-9a-f]{16}$ ]]; then key="$arg"; else
    file="$(_tc_find_file "$arg")" || { _session_log "task_claim: no task file for $arg"; return 2; }
    cur="$(_tc_fm_get "$file" claimed_by)"
    key="$(clone_lock_key_of "$cur")" || { _session_log "task_claim: $arg has no current-shape claim"; return 3; }
  fi
  if [ "$force" = 1 ]; then clone_lock_force_unlock "$key"; return $?; fi
  clone_lock_holder "$key" || { _session_log "task_claim: no lock for $key"; return 1; }
  _session_log "task_claim: lock state $(clone_lock_state "$key"); add --force to remove it"
}

# The lock file of one task file's claim writes: in the git directory (never in dev/TODO, where
# `git add` would pick it up), else in the temp directory.
_tc_claim_lock_path() { # <task-file>
  local file="$1" dir
  dir="$(git -C "$(dirname "$file")" rev-parse --absolute-git-dir 2>/dev/null)" || dir="${TMPDIR:-/tmp}"
  printf '%s/ccxp-claim-%s.lock' "$dir" "$(printf '%s' "$file" | cksum | awk '{ print $1 }')"
}

# `reclaimable` reads commits, PRs and runs from the current repo: its answer says nothing about a task
# file that lives in another one.
_tc_judgeable_here() { # <task-file>
  local theirs
  theirs="$(git -C "$(dirname "$1")" rev-parse --show-toplevel 2>/dev/null)" || return 0
  [ "$theirs" = "$(git rev-parse --show-toplevel 2>/dev/null)" ]
}

_tc_acquire_inner() {
  # acquire <task-id> [--force]. --force (T20261109-745828) is a MANUAL override
  # the owner asked for: take the task even when another claimant holds it, live
  # or not. It is never implied and no skill script passes it
  # (tests/task_claim.bats pins that). Free or already-mine tasks ignore it.
  local id="${1:-}" force=0 file cur mine lock rc
  case "$id" in
    ""|-*) _session_log "usage: task_claim.sh acquire <task-id> [--force] (the task id comes first)"; return 64 ;;
  esac
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1; shift ;;
      *) _session_log "task_claim: acquire: unknown argument $1 (usage: acquire <task-id> [--force])"; return 64 ;;
    esac
  done
  file="$(_tc_find_file "$id")" || { _session_log "task_claim: no task file for $id under $(_tc_task_dir)"; return 2; }
  cur="$(_tc_fm_get "$file" claimed_by)"
  mine="$(_tc_claimant_id)" || { _session_log "task_claim: cannot resolve claimant id — refusing to claim $id"; return 1; }
  _tc_take_seat "$mine" || return $?
  # read, judge and write under the file's lock, so the judgment holds for what is overwritten
  lock="$(_tc_claim_lock_path "$file")"
  lock_acquire "$lock" 300 300 0.2 || { _session_log "task_claim: another session is writing the claim on $id (lock $lock); try again"; printf 'claimed:%s\n' "$(_tc_fm_get "$file" claimed_by)"; return 3; }
  rc=0; _tc_acquire_locked "$id" "$file" "$cur" "$mine" "$force" || rc=$?
  lock_release "$lock"
  return "$rc"
}

_tc_acquire_locked() {
  # <id> <file> <holder as first read> <my claimant id> <force>: the decision and the write
  local id="$1" file="$2" seen="$3" mine="$4" force="$5" cur decision verdict
  cur="$(_tc_fm_get "$file" claimed_by)"
  decision="$(_tc_decide "$cur" "$mine")"
  if [ "$decision" = "other" ] && _tc_is_legacy_self_claim "$cur" "$(claimant_clone_path)"; then
    # Our own pre-migration claim: re-stamp in place, keep status untouched.
    _session_log "task_claim: migrating legacy claim on $id to the current format"
    _tc_fm_set "$file" claimed_by "$mine" || return 1
    _tc_fm_set_runtime "$file" claimed_role "$(_tc_claimed_role)" || return 1
    _tc_stamp_session "$file" || return 1
    _tc_warn_local_only "$id"
    printf 'mine\n'; return 0
  fi
  case "$decision" in
    mine)
      # Claim stamped under this clone's pre-6.2.1 identity: re-stamp it to the
      # current one so every reader agrees from now on (T20261109-274750).
      if [ "$cur" != "$mine" ]; then
        _session_log "task_claim: re-stamping $id from the pre-6.2.1 identity to the current one"
        _tc_fm_set "$file" claimed_by "$mine" || return 1
      fi
      _tc_stamp_session "$file" || return 1   # a resumed or restarted session in this clone has a new id
      _tc_warn_local_only "$id"; printf 'mine\n'; return 0 ;;
    other)
      # Taken without --force only when `reclaimable` says so now; a holder that changed while
      # we ran is somebody who just claimed, never judged stale here.
      if [ "$force" != 1 ]; then
        [ "$cur" = "$seen" ] || { printf 'claimed:%s\n' "$cur"; return 3; }
        _tc_judgeable_here "$file" || { _session_log "task_claim: $id is held by '$cur' and its task file is in another repo than this directory: run acquire from that repo"; printf 'claimed:%s\n' "$cur"; return 3; }
        verdict="$(_tc_reclaimable "$id")" || verdict=live
        [ "$verdict" = reclaimable ] || { printf 'claimed:%s\n' "$cur"; return 3; }
        _session_log "task_claim: taking over $id from '$cur', whose claim is reclaimable. Suggested claim commit message: docs(claim): claim $id (reclaimed from $cur)"
      else
        _session_log "task_claim: WARNING: FORCED TAKEOVER of $id — it was held by '$cur' (live or not); that claimant is displaced. Manual override only. Suggested claim commit message: docs(claim): claim $id (FORCED takeover from $cur)"
      fi
      # A takeover still edits the SAME claimed_by: line, so a concurrent
      # claim collides at merge and the race rule applies unchanged.
      _tc_fm_set "$file" claimed_by "$mine" || return 1
      _tc_fm_set_runtime "$file" claimed_role "$(_tc_claimed_role)" || return 1
      _tc_fm_set_runtime "$file" claimed_takeover_from "$cur" || return 1
      _tc_stamp_session "$file" || return 1
      _tc_fm_set "$file" status "In Progress" || return 1
      _tc_stamp_scheduled_if_needed "$file" || return 1
      _tc_warn_local_only "$id"
      printf 'taken-over:%s\n' "$cur"; return 0 ;;
    none)
      _tc_fm_set "$file" claimed_by "$mine" || return 1
      _tc_fm_set_runtime "$file" claimed_role "$(_tc_claimed_role)" || return 1
      _tc_stamp_session "$file" || return 1
      _tc_fm_set "$file" status "In Progress" || return 1
      _tc_stamp_scheduled_if_needed "$file" || return 1
      _tc_warn_local_only "$id"
      printf 'acquired\n'; return 0 ;;
  esac
}

_tc_read() {
  local id="$1" file
  file="$(_tc_find_file "$id")" || { _session_log "task_claim: no task file for $id"; return 2; }
  printf '%s\t%s\n' "$(_tc_fm_get "$file" status)" "$(_tc_fm_get "$file" claimed_by)"
}

_tc_held() {
  # Every working tree is its own claimant (one worktree per task), so "what this clone holds" is the
  # claims of all of them; the claim desk counts even after its worktree was removed (T20261230-160769).
  local root base tree id trees ids="" f by name text
  root="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  [ -n "$root" ] || { _session_log "task_claim: held: not a git repository"; return 2; }
  trees="$(git worktree list --porcelain | sed -n 's/^worktree //p'; printf '%s\n' "$root/.claude/worktrees/tclaim-desk")"
  while IFS= read -r tree; do
    id="$(claimant_id "$tree")" || return 1
    ids="$ids$id"$'\t'"$tree"$'\n'
  done < <(printf '%s\n' "$trees" | awk '!seen[$0]++')
  git fetch -q origin 2>/dev/null || true
  base="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
  git rev-parse -q --verify "$base" >/dev/null 2>&1 || base=""
  if [ -n "$base" ]; then
    trees="$(git ls-tree --full-tree -r --name-only "$base" -- dev/TODO dev/PARKING)"
  else
    trees="$(cd "$(git rev-parse --show-toplevel)" && ls dev/TODO/*.md dev/PARKING/*.md 2>/dev/null)"
  fi
  while IFS= read -r f; do
    name="${f##*/}"
    [[ "$name" =~ ^(T[0-9]+-[0-9]+|T[0-9]+)[-.] ]] || continue
    name="${BASH_REMATCH[1]}"
    if [ -n "$base" ]; then text="$(git show "$base:$f" 2>/dev/null)"; else text="$(cat "$(git rev-parse --show-toplevel)/$f")"; fi
    by="$(awk 'NR==1 && $0=="---" {m=1; next} m && $0=="---" {exit} m && index($0,"claimed_by:")==1 {sub(/^claimed_by:[ \t]*/,""); sub(/[ \t\r]+$/,""); print; exit}' <<<"$text")"
    [ -n "$by" ] || continue
    tree="$(awk -F'\t' -v id="$by" '$1==id {print $2; exit}' <<<"$ids")"
    [ -n "$tree" ] || continue
    printf '%s\t%s\t%s\n' "$name" "$(awk 'NR==1 && $0=="---" {m=1; next} m && $0=="---" {exit} m && index($0,"status:")==1 {sub(/^status:[ \t]*/,""); sub(/[ \t\r]+$/,""); print; exit}' <<<"$text")" "$tree"
  done <<<"$trees"
}

_tc_desk() {
  # One desk per clone: the same path, so the same claimant, on every run (T20261230-160769).
  local work mine def rc=0
  work="$(bash "$_TC_DIR/../_worktree/self-isolate.sh" acquire claim desk)" || return 1
  mine="$(cd "$work" && _tc_claimant_id)" || return 1
  ( cd "$work" && _tc_take_seat "$mine" ) || return $?
  [ -z "$(git -C "$work" status --porcelain --untracked-files=no)" ] \
    || { _session_log "task_claim: desk: uncommitted work in $work: commit or restore it there first"; return 1; }
  git -C "$work" fetch -q origin || { _session_log "task_claim: desk: fetch failed"; return 1; }
  def="$(git -C "$work" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)"
  git -C "$work" checkout -q --detach "$def" || { rc=1; _session_log "task_claim: desk: cannot move $work to $def"; }
  [ "$rc" -eq 0 ] || return "$rc"
  printf '%s\n' "$work"
}

# Is this claimant one of this clone's: the current tree, any of its worktrees, or its claim desk?
_tc_mine() {
  local root tree
  [ "$(_tc_decide "$1" "$(_tc_claimant_id)")" = mine ] && return 0
  root="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  [ -n "$root" ] || return 1
  while IFS= read -r tree; do
    [ "$(claimant_id "$tree" 2>/dev/null)" = "$1" ] && return 0
    _tc_is_legacy_self_claim "$1" "$tree" && return 0   # the older formats, of any of its trees
    [ -d "$tree" ] && [ "$(cd "$tree" && _tc_legacy_claimant_id)" = "$1" ] && return 0
  done < <(git worktree list --porcelain | sed -n 's/^worktree //p'; printf '%s\n' "$root/.claude/worktrees/tclaim-desk")
  return 1
}

# release <id> [status] [--mine]: --mine refuses (exit 3) a claim somebody else holds.
_tc_release() {
  local id="" final="" mine=0 a file holder
  for a in "$@"; do
    if [ "$a" = --mine ]; then mine=1; elif [ -z "$id" ]; then id="$a"; else final="$a"; fi
  done
  final="${final:-Open}"
  [ -n "$id" ] || { _session_log "usage: task_claim.sh release <task-id> [status] [--mine]"; return 64; }
  file="$(_tc_find_file_anydir "$id")" || { _session_log "task_claim: no task file for $id"; return 2; }
  if [ "$mine" = 1 ]; then
    holder="$(_tc_fm_get "$file" claimed_by)"
    case "$holder" in
      ""|null|none|"~") ;;
      *) _tc_mine "$holder" || { _session_log "task_claim: $id is held by $holder, not by this clone: nothing released (without --mine only when the owner says so)"; return 3; } ;;
    esac
  fi
  _tc_fm_set "$file" claimed_by "" || return 1
  _tc_fm_set "$file" claimed_role "" || return 1   # same clear-on-close contract as claimed_by
  _tc_clear_session "$file" || return 1
  _tc_clear_takeover_record "$file" || return 1
  _tc_fm_set "$file" status "$final" || return 1
  printf 'released\n'
}

_tc_release_others() {
  # Release-on-pickup: free EVERY task currently claimed by THIS identity across
  # TODO + PARKING, EXCEPT $1 if given, so a session holds ≤1 active claim. The
  # pick step (/drive Phase 1, /task claim, /ccxp) calls this before acquiring a new
  # task; the clone-stable claimant id (_tc_claimant_id) is what makes "mine"
  # recognizable across CC invocations — without it a live session never
  # releases its prior task and claims accumulate until the backlog reads
  # fully-claimed.
  #
  # Named release-OTHERS (not release-mine, T20260720-113930) so its argument
  # can't be misread as "the task to release" — it's the opposite: the one
  # task to KEEP. `release-mine` is kept as a dispatcher-level alias for any
  # existing caller; both invoke this same function.
  #
  # $1 (optional) except-id — keep this task's claim (the one about to be
  # acquired / re-picked), so re-picking the same task is a no-op. Resolved by
  # FILE across TODO **and PARKING** (_tc_find_file_anydir) so a parked task being
  # resumed is protected, and so the short task-ids used in tests work too.
  #
  # Status handling: only an actively-claimed-but-now-abandoned task
  # (In Progress) is returned to the pickable pool (→ Open). Every other status
  # is PRESERVED, just shorn of its claim:
  #   - `Design`: a completed design pass is durable progress and the IPM
  #     eligibility marker (T20260730-256265).
  #   - `Review` (a live PR drives it), and the terminal Done/Closed/Parked.
  # Prints "released:<id>" per freed task (nothing if none).
  local except="${1:-}" mine dir f status b id except_file=""
  mine="$(_tc_claimant_id)"
  [ -n "$mine" ] || return 0
  if [ -n "$except" ]; then except_file="$(_tc_find_file_anydir "$except" 2>/dev/null || true)"; fi
  for dir in "$(_tc_task_dir)" "$(_tc_parking_dir)"; do
    [ -d "$dir" ] || continue
    for f in "$dir"/*.md; do
      [ -e "$f" ] || continue
      if [ -n "$except_file" ] && [ "$f" -ef "$except_file" ]; then continue; fi
      [ "$(_tc_decide "$(_tc_fm_get "$f" claimed_by)" "$mine")" = "mine" ] || continue
      status="$(_tc_fm_get "$f" status)"
      case "$status" in "In Progress") status="Open" ;; *) : ;; esac
      _tc_fm_set "$f" claimed_by ""        || return 1
      _tc_fm_set "$f" claimed_role ""      || return 1   # same clear-on-close contract as _tc_release
      _tc_clear_session "$f"               || return 1
      _tc_clear_takeover_record "$f"       || return 1
      _tc_fm_set "$f" status "$status"     || return 1
      b="$(basename "$f")"
      if [[ "$b" =~ (T[0-9]{8}-[0-9]{6}) ]]; then id="${BASH_REMATCH[1]}"; else id="${b%.md}"; fi
      printf 'released:%s\n' "$id"
    done
  done
  return 0
}

_tc_reclaim_windows() {
  # $1 (optional) base window in hours → "<base> <dead> <alive>" on stdout.
  # base: $1, else TASK_CLAIM_STALE_HOURS, else the legacy TASK_CLAIM_STALE_DAYS
  # times 24, else 12. dead (default 1, TASK_CLAIM_DEAD_HOURS) is never longer
  # than the base, alive (default 48, TASK_CLAIM_ALIVE_HOURS) never shorter.
  # A value that is not a whole number falls back to its default.
  # (T20261215-363036)
  local stale="${1:-}" dead="${TASK_CLAIM_DEAD_HOURS:-1}" alive="${TASK_CLAIM_ALIVE_HOURS:-48}"
  if [ -z "$stale" ]; then
    if [[ "${TASK_CLAIM_STALE_HOURS:-}" =~ ^[0-9]+$ ]]; then stale="$TASK_CLAIM_STALE_HOURS"
    elif [[ "${TASK_CLAIM_STALE_DAYS:-}" =~ ^[0-9]+$ ]]; then stale=$(( 10#$TASK_CLAIM_STALE_DAYS * 24 ))
    else stale=12; fi
  fi
  [[ "$dead" =~ ^[0-9]+$ ]] || dead=1
  [[ "$alive" =~ ^[0-9]+$ ]] || alive=48
  stale=$(( 10#$stale )); dead=$(( 10#$dead )); alive=$(( 10#$alive ))   # a leading zero is decimal, not octal
  [ "$dead" -le "$stale" ] || dead="$stale"
  [ "$alive" -ge "$stale" ] || alive="$stale"
  printf '%s %s %s' "$stale" "$dead" "$alive"
}

# `reclaimable --exclude-pr <n>` (T20261214-375954): the same decision, for the
# claim takeover PR <n> itself. The plain form cannot answer there: PR <n> is
# fresh activity, and it reads the local file and `git log`, which on the PR
# branch hold the takeover. Here every fact comes from the API (status and
# claimant from the default branch, commits of the longest window, open PRs and
# runs without <n>), and any failed or unreadable answer reads `live`.
_tc_reclaimable_remote() {
  local id="$1" stale="$2" dead="$3" alive="$4" skip="$5" why
  why="$(_tc_reclaim_remote_facts "$id" "$stale" "$dead" "$alive" "$skip")" || { _session_log "task_claim: reclaimable: cannot read $why: live"; printf 'live\n'; return 0; }
  printf '%s\n' "$why"
}

_tc_reclaim_remote_facts() {
  # $1 id  $2 base hours  $3 dead hours  $4 alive hours  $5 PR to leave out → the
  # verdict on stdout, or (rc 1) the name of the read that failed.
  local id="$1" stale="$2" dead="$3" alive="$4" skip="$5" json repo branch path status claimed_by claimed_session host commits dates d
  local commit_hours=99999 pr_hours=99999 live="" prs head ts last runs since newest ec own
  [[ "$stale" =~ ^[0-9]+$ ]] || { echo "the stale-hours value"; return 1; }
  json="$(_session_gh repo view --json nameWithOwner,defaultBranchRef 2>/dev/null)" || { echo "the repo"; return 1; }
  repo="$(jq -r '.nameWithOwner // empty' <<<"$json" 2>/dev/null)"
  branch="$(jq -r '.defaultBranchRef.name // empty' <<<"$json" 2>/dev/null)"
  [ -n "$repo" ] && [ -n "$branch" ] || { echo "the repo"; return 1; }

  path="$(_session_gh api "repos/$repo/contents/$(_tc_task_dir)?ref=$branch" --jq '.[].name' 2>/dev/null)" \
    || { echo "the task list"; return 1; }
  path="$(_tc_filter_task_filename "$id" <<<"$path" | head -1)"
  [ -n "$path" ] || { echo "the task file"; return 1; }
  path="$(_tc_task_dir)/$path"
  status="$(_tc_fetch_fm_field "$repo" "$path" status "$branch" raw)" || { echo "the task file"; return 1; }
  claimed_by="$(_tc_fetch_fm_field "$repo" "$path" claimed_by "$branch" raw)" || { echo "the task file"; return 1; }
  claimed_session="$(_tc_fetch_fm_field "$repo" "$path" claimed_session "$branch" raw 2>/dev/null)" || claimed_session=""

  # The commit list covers the LONGEST window (a verified-alive holder keeps it),
  # and the age is read from the newest commit that names the task.
  since="$(jq -rn --argjson h "$alive" 'now - $h * 3600 | todate')" || { echo "the date"; return 1; }
  commits="$(_session_gh api --paginate "repos/$repo/commits?sha=$branch&since=$since&per_page=100" 2>/dev/null)" \
    || { echo "the commits"; return 1; }
  # jq reads an empty answer as "nothing found": every list must be really there.
  [ -n "$commits" ] || { echo "the commits"; return 1; }
  commits="$(jq -cs 'if all(.[]; type == "array") then add // [] else error("not a list") end' <<<"$commits" 2>/dev/null)" \
    || { echo "the commits"; return 1; }
  dates="$(jq -r --arg id "$id" '.[] | select((.commit.message // "") | contains($id)) | (.commit.committer.date // "-")' <<<"$commits" 2>/dev/null)" \
    || { echo "the commits"; return 1; }
  if [ -n "$dates" ]; then
    commit_hours=0; newest=""
    while IFS= read -r d; do
      [ "$d" = "-" ] && continue
      ec="$(_tc_iso_to_epoch "$d")"
      [ -n "$ec" ] || continue
      if [ -z "$newest" ] || [ "$ec" -gt "$newest" ]; then newest="$ec"; fi
    done <<<"$dates"
    [ -z "$newest" ] || commit_hours=$(( ($(date +%s) - newest) / 3600 ))
  fi

  prs="$(_session_gh pr list --state open --limit 200 --json number,updatedAt,headRefName,body,title 2>/dev/null)" \
    || { echo "the open PRs"; return 1; }
  [ -n "$prs" ] || { echo "the open PRs"; return 1; }
  # 200 is the limit asked for: a full page may hide the PR that matters.
  prs="$(jq -c --argjson n "$skip" 'if type == "array" and length < 200 then map(select(.number != $n)) else error("unusable") end' <<<"$prs" 2>/dev/null)" \
    || { echo "the open PRs"; return 1; }
  own="$(_tc_own_heads "$id")"
  head="$(_tc_pick_pr_head_ref "$id" "$prs" "$own")"
  if [ -n "$head" ]; then
    ts="$(_tc_pick_pr_updated_at "$id" "$prs" "$own")"
    last="$(_tc_iso_to_epoch "$ts")"
    [ -n "$last" ] || { echo "a PR's last activity"; return 1; }
    pr_hours=$(( ($(date +%s) - last) / 3600 ))
    runs="$(_session_gh run list --branch "$head" --limit 5 --json status 2>/dev/null)" || { echo "the runs"; return 1; }
    [ -n "$runs" ] || { echo "the runs"; return 1; }
    runs="$(jq -r 'if type == "array" then .[].status else error("not a list") end' <<<"$runs" 2>/dev/null)" \
      || { echo "the runs"; return 1; }
    if grep -qE '^(in_progress|queued|waiting|requested|pending)$' <<<"$runs"; then live=1; fi
  fi
  host="$(_tc_host_state "$claimed_by" "$claimed_session")"
  _tc_reclaim_decide "$status" "$claimed_by" "$commit_hours" "$pr_hours" "$stale" "$live" "$host" "$dead" "$alive"
}

_tc_reclaimable() {
  # reclaimable <id> [days] [--hours <n>] [--exclude-pr <n>]. The window is in hours
  # (TASK_CLAIM_STALE_HOURS, default 12); the positional number is the legacy form
  # and still means DAYS. See _tc_reclaim_windows (T20261215-363036).
  local id="${1:-}" base="" skip="" file status claimed_by claimed_session host commit_hours pr_hours live_signal w stale dead alive
  [ $# -eq 0 ] || shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --exclude-pr) [[ "${2:-}" =~ ^[0-9]+$ ]] || { _session_log "task_claim: reclaimable: --exclude-pr needs a PR number"; return 64; }; skip="$2"; shift 2 ;;
      --hours) [[ "${2:-}" =~ ^[0-9]+$ ]] || { _session_log "task_claim: reclaimable: --hours needs a whole number"; return 64; }; base="$2"; shift 2 ;;
      --*) _session_log "task_claim: reclaimable: unknown argument $1"; return 64 ;;
      *) if [[ "$1" =~ ^[0-9]+$ ]]; then base=$(( 10#$1 * 24 )); else _session_log "task_claim: reclaimable: bad window $1 (days, or --hours <n>)"; return 64; fi; shift ;;
    esac
  done
  w="$(_tc_reclaim_windows "$base")"; read -r stale dead alive <<<"$w"
  if [ -n "$skip" ]; then _tc_reclaimable_remote "$id" "$stale" "$dead" "$alive" "$skip"; return; fi
  file="$(_tc_find_file "$id")" || { _session_log "task_claim: no task file for $id"; return 2; }
  status="$(_tc_fm_get "$file" status)"
  claimed_by="$(_tc_fm_get "$file" claimed_by)"
  claimed_session="$(_tc_fm_get "$file" claimed_session)"
  commit_hours="$(_tc_hours_since_last_commit "$id")"
  pr_hours="$(_tc_pr_activity_hours "$id")"
  live_signal="$(_tc_has_live_run "$id")"
  host="$(_tc_host_state "$claimed_by" "$claimed_session")"
  _tc_reclaim_decide "$status" "$claimed_by" "$commit_hours" "$pr_hours" "$stale" "$live_signal" "$host" "$dead" "$alive"
  printf '\n'
}

# --- PR ownership, DERIVED from the task claim (T20260622-404636) ------------

_tc_filter_task_filename() {
  # $1 id; reads candidate filenames on stdin (one per line), prints only
  # those matching "$id-*.md" or "$id.md".
  #
  # Pulled out into its own top-level function rather than inlined as
  # `... | while IFS= read -r nm; do case "$nm" in ...; esac; done` directly
  # inside a `$(...)` command substitution: macOS's stock `/bin/bash`
  # (3.2.57 — the last GPLv2 release Apple ships, still the default `bash`
  # on `$PATH` ahead of a Homebrew install) cannot parse a `case` statement
  # embedded inside a `$()` command substitution at all — it misparses the
  # pattern-terminating `)` as closing the substitution early, regardless of
  # whether the pattern uses `|` alternation (reproduced and confirmed for
  # T20260925-407025: even a bare single-pattern `case` inside `$()` fails
  # under that build; backtick substitutions are unaffected). Defining the
  # `case` in a separately-parsed function and only *calling* it from within
  # the `$()` pipeline keeps the literal "case" text out of the substitution
  # bash is scanning, which sidesteps the bug entirely.
  local id="$1" nm
  while IFS= read -r nm; do
    case "$nm" in
      "$id"-*.md|"$id".md) printf '%s\n' "$nm" ;;
    esac
  done
}

_tc_filter_url_by_task_basename() {
  # $1 id; reads candidate URLs on stdin (one per line), prints only those
  # whose basename matches "$id-*.md" or "$id.md". Same bash-3.2 `case`-
  # inside-`$()` rationale as `_tc_filter_task_filename` above — kept as a
  # separate function (rather than reused) because this one matches on
  # `basename "$u"` while printing the full `$u`, not the matched name.
  local id="$1" u
  while IFS= read -r u; do
    [ -n "$u" ] || continue
    case "$(basename "$u")" in
      "$id"-*.md|"$id".md) printf '%s\n' "$u" ;;
    esac
  done
}

_tc_resolve_task_location() {
  # $1 pr  $2 task-id → echo "<owner/repo>\t<path-to-task-file>" or empty (+ nonzero).
  #
  # Cross-repo PRs carry an explicit `Task:` LINE in the body (a hub URL); the
  # task file then lives in THAT repo, not the PR's repo. Two hardening rules
  # the resolution MUST hold (T20260622-404636 verification):
  #   - parse only the link on the `Task:` line, NOT the first blob link anywhere
  #     in the body — a decoy `Spec:`/`Plan:`/`Builds-on:` cross-link that precedes
  #     it must not redirect us to the wrong file; and
  #   - the resolved filename must belong to THIS task id (basename startswith id),
  #     so a mislinked URL forces the caller's fail-safe `unknown` (defer).
  # A body-fetch FAILURE is not an empty body: fail closed (return 1 -> unknown)
  # rather than silently degrading to the same-repo lookup against the wrong
  # (target) clone — gh always resolves against $PWD's origin.
  local pr="$1" id="$2" body rc links matched n url repo path own_repo cross_links u u_repo
  body="$(_session_gh pr view "$pr" --json body --jq '.body // ""' 2>/dev/null)"; rc=$?
  [ "$rc" -eq 0 ] || return 1
  # Resolved once, up front — both branches below need it: the cross-repo
  # branch to repo-match-first (T20260922-324422), the same-repo branch to
  # know which repo it's even looking in (unchanged from before).
  own_repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  # All blob links on `Task:` lines (a cross-repo PR carries exactly one; a prose
  # "Task:" mention without a link contributes nothing).
  links="$(printf '%s' "$body" | grep -iE '^[[:space:]]*Task:' \
           | grep -oE 'github\.com/[^/]+/[^/]+/blob/[^ )]+\.md')"
  # Repo-match-first (T20260922-324422): drop any link that names THIS PR's
  # own repo BEFORE the id-token match below — a same-repo close PR can carry
  # a `Task:` link pointing at the file's post-move JOURNAL path (e.g.
  # `dev/JOURNAL/2026-09-23-<id>-<slug>.md`, drive/SKILL.md Phase 4 cross-repo
  # step 3's convention, applied here to a same-repo close) while the task
  # file is still at its pre-move `dev/TODO/` path on `main`. That link is
  # NOT a genuine cross-repo signal, and its date-prefixed basename would
  # fail the token-boundary id match below anyway (`2026-09-23-<id>-...`
  # does not start with `<id>`) — so filtering it out HERE, before that
  # match, is what lets a genuinely cross-repo link still resolve normally
  # while a same-repo one correctly falls through to the same-repo lookup
  # instead of being rejected as a mismatched/foreign link. An unresolvable
  # own_repo fails closed to the pre-fix behavior (keep every link as a
  # cross-repo candidate) rather than guessing same-repo.
  if [ -n "$own_repo" ] && [ -n "$links" ]; then
    cross_links="$(printf '%s\n' "$links" | while IFS= read -r u; do
      [ -n "$u" ] || continue
      u_repo="$(printf '%s' "$u" | sed -E 's#.*github\.com/([^/]+/[^/]+)/blob/.*#\1#')"
      [ "$u_repo" != "$own_repo" ] && printf '%s\n' "$u"
    done)"
    links="$cross_links"
  fi
  if [ -n "$links" ]; then
    # Keep only links to THIS task's file via a TOKEN-BOUNDARY id match
    # (`<id>-<slug>.md` or bare `<id>.md`) — a string-prefix test would let a
    # longer colliding id through (T…404636 vs T…4046369) — then dedupe. Resolve
    # only if EXACTLY ONE distinct hub link remains: zero (all mislinks) or >1
    # (ambiguous / a same-id decoy line in another repo) → fail closed → defer.
    matched="$(printf '%s\n' "$links" | _tc_filter_url_by_task_basename "$id" | sort -u)"
    n="$(printf '%s' "$matched" | grep -c .)"
    [ "$n" -eq 1 ] || return 1
    url="$matched"
    repo="$(printf '%s' "$url" | sed -E 's#.*github\.com/([^/]+/[^/]+)/blob/.*#\1#')"
    path="$(printf '%s' "$url" | sed -E 's#.*/blob/[^/]+/##')"
    { [ -n "$repo" ] && [ -n "$path" ]; } && { printf '%s\t%s' "$repo" "$path"; return 0; }
    return 1
  fi
  # Same-repo: the task file is in this repo under the task dir, falling back
  # to the PARKING dir when TODO has no match — a same-repo PR can revive AND
  # claim a parked task in one commit (the standard "resume a parked task"
  # pattern), and until that PR merges the file only exists in dev/PARKING on
  # `main` (T20260805-345509). Mirrors _tc_find_file_anydir's existing
  # dual-directory search, same token-boundary id match as the cross-repo path
  # above.
  repo="$own_repo"
  [ -n "$repo" ] || return 1
  local dir name
  for dir in "$(_tc_task_dir)" "$(_tc_parking_dir)"; do
    name="$(_session_gh api "/repos/$repo/contents/$dir?ref=main" \
            --jq ".[] | select(.name | startswith(\"$id\")) | .name" 2>/dev/null \
            | _tc_filter_task_filename "$id" \
            | head -1)"
    [ -n "$name" ] && { printf '%s\t%s/%s' "$repo" "$dir" "$name"; return 0; }
  done
  return 1
}

_tc_fetch_fm_field() {
  # $1 owner/repo  $2 path  $3 field  [$4 ref, default "main"]  [$5 "raw"] → echo the
  # frontmatter field from that file at $4 (`main` is the source of truth for
  # the common case), or nonzero on any fetch/decode failure. $4 exists so a
  # caller can read a file that only exists on a PR's own head ref and not yet
  # on `main` — see _tc_resolve_task_location_head (T20260918-404944).
  local repo="$1" path="$2" field="$3" ref="${4:-main}" mode="${5:-}" b64 tmp val
  tmp="$(mktemp "${TMPDIR:-/tmp}/tc-fm.XXXXXX")" || return 1
  if [ "$mode" = raw ]; then
    _session_gh api -H 'Accept: application/vnd.github.raw+json' "repos/$repo/contents/$path?ref=$ref" > "$tmp" 2>/dev/null \
      && [ -s "$tmp" ] || { rm -f "$tmp"; return 1; }
  else
    b64="$(_session_gh api "/repos/$repo/contents/$path?ref=$ref" --jq '.content // ""' 2>/dev/null || true)"
    [ -n "$b64" ] || { rm -f "$tmp"; return 1; }
    printf '%s' "$b64" | base64 -d > "$tmp" 2>/dev/null || { rm -f "$tmp"; return 1; }
  fi
  val="$(_tc_fm_get "$tmp" "$field")"
  rm -f "$tmp"
  printf '%s' "$val"
}

_tc_resolve_task_location_head() {
  # $1 pr  $2 task-id → echo "<owner/repo>\t<path>\t<head-sha>" for a task
  # file that exists on THIS PR's own head ref but is absent from `main` —
  # the /task queue "commit queue.md + the new task file in the same PR" case
  # (T20260918-404944): the file legitimately doesn't exist on `main` yet at
  # the moment `/pr address` is asked to drive the very PR that will put it
  # there. Same-repo only — a cross-repo PR's `Task:` body link (when it
  # carries a real blob-link URL) always names a file already ON the hub
  # repo's `main`, so that case can't hit this gap; see
  # _tc_pr_has_cross_repo_task_link, which the caller uses to gate this
  # fallback so it is only ever reached for the genuine same-repo case.
  # Deliberately a SEPARATE function with a 3-field return — never shares
  # _tc_resolve_task_location's 2-field contract, so every existing caller
  # and test of that function is untouched. Nonzero + empty if the head ref
  # can't be resolved or the file isn't found in either dir.
  local pr="$1" id="$2" repo head dir name
  repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  [ -n "$repo" ] || return 1
  head="$(_session_gh pr view "$pr" --json headRefOid --jq '.headRefOid' 2>/dev/null || true)"
  [ -n "$head" ] || return 1
  for dir in "$(_tc_task_dir)" "$(_tc_parking_dir)"; do
    name="$(_session_gh api "/repos/$repo/contents/$dir?ref=$head" \
            --jq ".[] | select(.name | startswith(\"$id\")) | .name" 2>/dev/null \
            | _tc_filter_task_filename "$id" \
            | head -1)"
    [ -n "$name" ] && { printf '%s\t%s/%s\t%s' "$repo" "$dir" "$name" "$head"; return 0; }
  done
  return 1
}

_tc_pr_has_cross_repo_task_link() {
  # $1 pr → 0 (the body has a `Task:`-prefixed line naming a github blob-link
  # URL to a DIFFERENT repo than this PR's own) | 1 (no such line, or every
  # matched line names this PR's OWN repo — not a genuine cross-repo signal,
  # T20260922-324422). The Task:-prefix/blob-URL extraction mirrors
  # _tc_resolve_task_location's OWN two-stage gate at
  # _session/task_claim.sh:653-654 EXACTLY (Task:-prefix grep piped into a
  # blob-URL grep) so this can never disagree with which branch that function
  # actually takes — see T20260918-404944 design review findings (a
  # presence-only check on the `Task:` prefix alone was too broad: it fired
  # even for a Task:-worded line with no link, which never sends
  # _tc_resolve_task_location down its cross-repo branch in the first place).
  #
  # Fails CLOSED on its own body-fetch failure, or on an unresolvable own
  # repo: prints/returns as if a genuinely cross-repo link WERE present
  # (blocking the same-repo head-ref fallback) rather than as "no link"
  # (which would wrongly allow it) — mirrors _tc_resolve_task_location's own
  # fetch-failure fail-closed behavior (_session/task_claim.sh:649,
  # tests/task_claim.bats "resolve_task_location: body-fetch FAILURE fails
  # closed").
  local pr="$1" body rc links own_repo repo url
  body="$(_session_gh pr view "$pr" --json body --jq '.body // ""' 2>/dev/null)"; rc=$?
  [ "$rc" -eq 0 ] || return 0   # fetch failed -> fail closed -> "link present"
  links="$(printf '%s' "$body" | grep -iE '^[[:space:]]*Task:' \
           | grep -oE 'github\.com/[^/]+/[^/]+/blob/[^ )]+\.md')"
  [ -n "$links" ] || return 1
  own_repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  [ -n "$own_repo" ] || return 0   # unresolvable -> fail closed (pre-fix behavior)
  while IFS= read -r url; do
    [ -n "$url" ] || continue
    repo="$(printf '%s' "$url" | sed -E 's#.*github\.com/([^/]+/[^/]+)/blob/.*#\1#')"
    [ "$repo" != "$own_repo" ] && return 0
  done <<<"$links"
  return 1   # every matched link names this PR's own repo -> not cross-repo
}

_tc_is_own_cross_repo_clone() {
  # $1 task-id  $2 claimed_by  $3 my-claimant-id  $4 my-clone-path (optional;
  # defaults to this clone) → 0 (yes) | 1 (no). The cross-repo counterpart to
  # _tc_decide's exact-path match.
  #
  # $4 exists because of T20260911-698434: the claimant id's path half is now a
  # HASH, so the ephemeral-target-directory check below can no longer read the
  # path back out of $3. It takes the real local path instead — which is safe,
  # since that value is only compared locally and never written anywhere. Pass
  # it explicitly to keep this pure string logic (the unit tests do).
  #
  # T20260626-195977: a cross-repo task's claim is written from the HUB clone
  # (/drive Phase 1), but /pr address's cross-repo mode runs from an ephemeral
  # TARGET clone (Phase 1.5: `/tmp/<task-id>-<slug>-target`) — a different path
  # on the SAME host. _tc_decide's exact `<host>:<path>` match can never say
  # "mine" for that legitimate case, so pr-owner always deferred (`owned:`) on
  # the session's own cross-repo PRs. This recognizes exactly that one
  # additional case, without loosening the anti-steal guarantee for anything
  # else: both the machine must match (a foreign machine is never "mine") AND
  # the current clone's path must be the ephemeral ${task-id}-*-target directory
  # Phase 1.5 itself creates for THIS task — a same-host clone working a
  # DIFFERENT task, or any clone that isn't this exact naming convention,
  # still falls through to _tc_decide's "other".
  local id="$1" claimed_by="$2" mine="$3" my_clone_path="${4:-}"
  local claim_host claim_path my_host my_path base
  [ -n "$claimed_by" ] && [ -n "$mine" ] || return 1
  [ -n "$my_clone_path" ] || my_clone_path="$(claimant_clone_path)"
  # The machine half is everything before the first ':'. Under the current
  # format that is "cc1-<machine-id>", which still differs per machine — the
  # whole reason the version marker rides inside this field instead of being a
  # ":"-separated field of its own. Had it been "cc1:<id>:<hash>", this would
  # evaluate to the literal "cc1" for EVERY claim and the foreign-machine guard
  # below would silently pass for everyone.
  claim_host="${claimed_by%%:*}"; claim_path="${claimed_by#*:}"
  my_host="${mine%%:*}";          my_path="${mine#*:}"
  [ -n "$claim_host" ] && [ "$claim_host" = "$my_host" ] || return 1
  [ "$claim_path" != "$my_path" ] || return 1   # exact match is _tc_decide's job, not this one
  base="$(basename "$my_clone_path")"
  case "$base" in
    "$id"-*-target) return 0 ;;
    *) return 1 ;;
  esac
}

_tc_pr_is_journal_amendment() {
  # $1 pr  $2 task-id -> 0 only when the task is CLOSED (its file is in the
  # journal dir on `main`) AND every file the PR changes is under that journal
  # dir: a docs-only amendment of a closed task's record (T20261207-165038).
  # Nothing is left to claim, so the caller answers "untracked". Fail closed:
  # any API failure, an empty file list, or one path outside the journal dir
  # returns 1 (the caller keeps `unknown`, so a code PR on a closed task still defers).
  local pr="$1" id="$2" repo jd names paths p total
  repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  [ -n "$repo" ] || return 1
  jd="$(_tc_journal_dir)"   # repo-relative (TASK_CLAIM_DIR must be too, like the TODO lookup)
  names="$(_session_gh api "/repos/$repo/contents/$jd?ref=main" --jq '.[].name' 2>/dev/null)" || return 1
  printf '%s\n' "$names" | grep -qE -- "-${id}(-.*)?\.md$" || return 1
  # `--json files` may be capped (100): require the listed count to equal changedFiles,
  # else a long journal-only prefix could hide a code file (fail closed).
  paths="$(_session_gh pr view "$pr" --json files --jq '.files[].path' 2>/dev/null)" || return 1
  [ -n "$paths" ] || return 1
  total="$(_session_gh pr view "$pr" --json changedFiles --jq '.changedFiles' 2>/dev/null)" || return 1
  [ "$total" = "$(printf '%s\n' "$paths" | grep -c .)" ] || return 1
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$p" in "$jd"/*) ;; *) return 1 ;; esac
  done <<<"$paths"
  return 0
}

_tc_pr_own_on_closed_task() {
  # $1 pr  $2 task-id -> 0 only when the task is CLOSED (its file is in the
  # journal dir on `main`) AND the PR author is the current gh user
  # (T20261213-175629): a closed task has no claim to defer to, so our own PR
  # that still references it (e.g. a follow-up edit) proceeds as untracked.
  # Fail closed: any API failure, an empty login/author, or another author
  # returns 1 (the caller keeps `unknown`).
  local pr="$1" id="$2" repo jd names me author
  repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  [ -n "$repo" ] || return 1
  jd="$(_tc_journal_dir)"
  names="$(_session_gh api "/repos/$repo/contents/$jd?ref=main" --jq '.[].name' 2>/dev/null)" || return 1
  printf '%s\n' "$names" | grep -qE -- "-${id}(-.*)?\.md$" || return 1
  # who acts is gh's own login, not the board token's; a runner's token may not ask, then the old answer
  me=""
  [ -z "${SESSION_TOKEN:-}${PROJECT_PAT:-}" ] || me="$(gh api user --jq .login 2>/dev/null)" || me=""
  [ -n "$me" ] || me="$(_session_gh api user --jq .login 2>/dev/null)" || return 1
  author="$(_session_gh pr view "$pr" --json author --jq '.author.login' 2>/dev/null)" || return 1
  [ -n "$me" ] && [ -n "$author" ] && [ "$me" = "$author" ]
}

_tc_task_is_closed() {
  # $1 task-id -> 0 only when the task's file is in the journal dir on `main`.
  # Fail closed toward "not closed" (1) on any API failure: the caller then
  # takes the pre-existing head-ref path, unchanged.
  local id="$1" repo jd names
  repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  [ -n "$repo" ] || return 1
  jd="$(_tc_journal_dir)"
  names="$(_session_gh api "/repos/$repo/contents/$jd?ref=main" --jq '.[].name' 2>/dev/null)" || return 1
  printf '%s\n' "$names" | grep -qE -- "-${id}(-.*)?\.md$"
}

_tc_pr_owner() {
  # $1 pr → "mine" | "free" | "new" | "owned:<by>" | "untracked" | "unknown".
  # Derive PR ownership from the claim on the task the PR implements. The task's
  # claimed_by on `main` (the hub repo) is the single source of truth; fetched
  # over the API so it works cross-repo and reads the AUTHORITATIVE main value
  # (not a possibly-edited branch copy). Fail-safe: an unresolvable task file
  # returns "unknown" so the caller defers, never silently proceeds on a PR it
  # cannot prove is free.
  #
  # "new" (T20260918-404944): a same-repo PR (e.g. `/task queue`) that introduces
  # the task file itself, unclaimed — the file legitimately doesn't exist on
  # `main` yet. Distinct from "free" because its claim procedure differs (see
  # pr/verbs/address.md §1.6) — "free"'s claim-on-a-branch-off-main procedure
  # can't see a file that only exists on this PR's own branch.
  local pr="$1" id loc repo path claimed_by mine decision ref="main" via_head=0
  id="$(session_pr_task_id "$pr")" || { printf 'unknown\n'; return 0; }
  [ -n "$id" ] || { printf 'untracked\n'; return 0; }
  if ! loc="$(_tc_resolve_task_location "$pr" "$id")"; then
    # Not on `main` yet. Only fall back to the same-repo head-ref search when
    # _tc_resolve_task_location's failure genuinely came from "no cross-repo
    # Task: link at all" — never when a Task: link WAS present but failed to
    # resolve (fetch error / ambiguous / mismatched / wrong-id), which must
    # stay `unknown` exactly as today (see _tc_pr_has_cross_repo_task_link's
    # own header comment and the T20260918-404944 design review).
    if _tc_pr_has_cross_repo_task_link "$pr"; then
      printf 'unknown\n'; return 0
    fi
    # T20261213-112469: a task journaled on `main` is closed; the head branch's
    # TODO copy is a stale pre-close snapshot whose claimed_by must never be
    # read. The head fallback is only for tasks genuinely absent from `main`.
    if _tc_task_is_closed "$id" || ! loc="$(_tc_resolve_task_location_head "$pr" "$id")"; then
      # A closed task's file lives in the journal: a docs-only journal amendment
      # has no claim to defer to (T20261207-165038); anything else stays unknown.
      if _tc_pr_is_journal_amendment "$pr" "$id" || _tc_pr_own_on_closed_task "$pr" "$id"; then printf 'untracked\n'; else printf 'unknown\n'; fi
      return 0
    fi
    ref="${loc##*$'\t'}"
    loc="${loc%$'\t'*}"
    via_head=1
  fi
  [ -n "$loc" ] || { printf 'untracked\n'; return 0; }
  repo="${loc%%$'\t'*}"; path="${loc#*$'\t'}"
  claimed_by="$(_tc_fetch_fm_field "$repo" "$path" claimed_by "$ref")" || { printf 'unknown\n'; return 0; }
  mine="$(_tc_claimant_id)"
  decision="$(_tc_decide "$claimed_by" "$mine")"
  if [ "$decision" = "other" ] && _tc_is_own_cross_repo_clone "$id" "$claimed_by" "$mine" "$(claimant_clone_path)"; then
    decision="mine"
  fi
  # T20260914-293476: our own pre-migration "<host>:<path>" claim reads as mine
  # here too (acquire and verify-landed already do), else a legitimate close-out
  # PR stalls as owned:<legacy> until someone re-acquires.
  if [ "$decision" = "other" ] && _tc_is_legacy_self_claim "$claimed_by" "$(claimant_clone_path)"; then
    decision="mine"
  fi
  case "$decision" in
    none)  if [ "$via_head" = 1 ]; then printf 'new\n'; else printf 'free\n'; fi ;;
    mine)  printf 'mine\n' ;;
    other) printf 'owned:%s\n' "$claimed_by" ;;
  esac
}

# --- Entry-gate helpers (T20261217-307599): read-only facts about one PR -----

_tc_fetch_file() {
  # $1 owner/repo  $2 path  $3 ref  $4 out-file → the raw file at that ref, or nonzero.
  _session_gh api -H 'Accept: application/vnd.github.raw+json' "repos/$1/contents/$2?ref=$3" > "$4" 2>/dev/null && [ -s "$4" ]
}

_tc_fm_has() {
  # $1 file  $2 field → 0 when the first frontmatter fence has a line "field:" (empty value included).
  [ -r "$1" ] || return 1
  awk -v f="$2" '
    NR==1 && $0=="---" { infm=1; next }
    infm && $0=="---"  { exit }
    infm && index($0, f":") == 1 { found=1; exit }
    END { exit found ? 0 : 1 }
  ' "$1"
}

_tc_pr_changed() {
  # $1 pr  $2 owner/repo → one "<status>\t<path>" line per changed file (a rename lists both paths).
  # Nonzero when the list is unreadable or shorter than changedFiles (fail closed).
  local pr="$1" repo="$2" json total n
  json="$(_session_gh api --paginate "repos/$repo/pulls/$pr/files?per_page=100" 2>/dev/null)" || return 1
  [ -n "$json" ] || return 1
  total="$(_session_gh pr view "$pr" --json changedFiles --jq '.changedFiles' 2>/dev/null)" || return 1
  n="$(printf '%s' "$json" | jq -rs 'add | if type == "array" then length else "bad" end' 2>/dev/null)" || return 1
  [ -n "$total" ] && [ "$n" = "$total" ] || return 1
  # @tsv escapes a tab or newline inside a name, so one file is always one line
  printf '%s' "$json" | jq -rs 'add | .[] | ([.status, .filename] | @tsv), (if .previous_filename then ([.status, .previous_filename] | @tsv) else empty end)' 2>/dev/null
}

_tc_is_doc_path() {
  # $1 path → 0 for a markdown file under the PARKING, JOURNAL, EPICS or docs dirs of dev/, or under
  # docs/: records, never something an agent or a script executes or the gate reads. SKILL.md, CLAUDE.md
  # and AGENTS.md are not (they steer an agent). The caller refuses other files of the parking dir itself.
  local p="$1" dev d
  case "$p" in *..*|*SKILL.md|*CLAUDE.md|*AGENTS.md) return 1 ;; *.md) : ;; *) return 1 ;; esac
  dev="$(dirname "$(_tc_task_dir)")"
  for d in "$(_tc_parking_dir)" "$(_tc_journal_dir)" "$dev/EPICS" "$dev/docs" docs; do
    case "$p" in "$d"/*) return 0 ;; esac
  done
  return 1
}

_tc_holder_ended() {
  # $1 claimed_by  $2 claimed_session (may be empty) → 0 when that holder is a clone of THIS machine whose
  # session is over: _tc_host_state says gone (the clone is removed) or dead (positive registry evidence).
  # Not orphan: a stale clone lock outranks the registry there, so a live session that never took the lock
  # would read ended. Alive, unknown (another machine, a human name, a doubt) and a malformed id are all 1
  # (T20261217-895005).
  local by="${1:-}"
  [[ "$by" =~ ^cc1-[0-9a-f]{8}:[0-9a-f]{16}$ ]] || return 1
  case "$(_tc_host_state "$by" "${2:-}")" in gone|dead) return 0 ;; *) return 1 ;; esac
}

_tc_pr_head_claim() {
  # $1 pr → "mine" | "none" | "other" | "unknown": the claim the PR's HEAD carries on its task file,
  # for entry-gate.sh's `free` verdict only (the caller has established that main holds no claim).
  # "mine" needs all of: a same-repo task (no cross-repo Task: link), the task file at the same path on
  # `main` and on the head, a claimed_by line on the head, nothing claimed on `main` (the line may be
  # absent there: two racing claim PRs of one base insert different claim lines at the same place, so the
  # second still conflicts), this clone's claim on the head, and no other file under the task or parking
  # dirs changed (queue.md aside). "dead-clone" (T20261217-895005) is the same with the claim of another
  # clone of this machine whose session is over (_tc_holder_ended). Any doubt reads "unknown".
  local pr="$1" id loc head repo path td pd claimed_by mine decision tmp changed st p out="unknown"
  id="$(session_pr_task_id "$pr")"
  [ -n "$id" ] || { printf 'unknown\n'; return 0; }
  if _tc_pr_has_cross_repo_task_link "$pr"; then printf 'unknown\n'; return 0; fi
  loc="$(_tc_resolve_task_location_head "$pr" "$id")" || { printf 'unknown\n'; return 0; }
  head="${loc##*$'\t'}"; loc="${loc%$'\t'*}"; repo="${loc%%$'\t'*}"; path="${loc#*$'\t'}"
  td="$(_tc_task_dir)"; pd="$(_tc_parking_dir)"
  case "$path" in "$td"/*) : ;; *) printf 'unknown\n'; return 0 ;; esac
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/tc-head.XXXXXX")" || { printf 'unknown\n'; return 0; }
  if _tc_fetch_file "$repo" "$path" main "$tmp/base" \
     && claimed_by="$(_tc_fm_get "$tmp/base" claimed_by)" && { [ -z "$claimed_by" ] || [ "$claimed_by" = none ]; } \
     && _tc_fetch_file "$repo" "$path" "$head" "$tmp/head" && _tc_fm_has "$tmp/head" claimed_by \
     && changed="$(_tc_pr_changed "$pr" "$repo")"; then
    # exactly one claimed_by line on the head: readers take the first, and a second one could be added
    # elsewhere by a racing claim PR that merges cleanly beside this one
    [ "$(awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm && index($0, "claimed_by:") == 1 {n++} END {print n+0}' "$tmp/head")" = 1 ] || { rm -rf "$tmp"; printf 'unknown\n'; return 0; }
    claimed_by="$(_tc_fm_get "$tmp/head" claimed_by)"
    mine="$(_tc_claimant_id)"
    decision="$(_tc_decide "$claimed_by" "$mine")"
    if [ "$decision" = "other" ] && _tc_is_legacy_self_claim "$claimed_by" "$(claimant_clone_path)"; then decision="mine"; fi
    # T20261217-895005: the claim of another clone of this machine whose session is over (its clone is
    # removed, or its lock or heartbeat is dead) is the claim of a PR the owner's own clones left behind.
    if [ "$decision" = "other" ] && _tc_holder_ended "$claimed_by" "$(_tc_fm_get "$tmp/head" claimed_session)"; then decision="dead-clone"; fi
    out="$decision"
    if [ "$decision" = mine ] || [ "$decision" = dead-clone ]; then
      while IFS=$'\t' read -r st p; do
        [ -n "$p" ] || continue
        case "$p" in
          "$td/queue.md") ;;
          "$td"/*|"$pd"/*) [ "$p" = "$path" ] || out="unknown" ;;
        esac
      done <<<"$changed"
    fi
  fi
  rm -rf "$tmp"
  printf '%s\n' "$out"
}

_tc_pr_parked_docs() {
  # $1 pr → "parked-docs" | "no": the PR is a docs-only change to a PARKED task that nobody holds, and
  # un-parks nothing (T20261217-307599). It needs all of: a same-repo task found in the parking dir on
  # `main` (the task dir is searched first, so a same id there refuses), no claim there or on the head,
  # a complete changed-file list, and every changed path a doc (_tc_is_doc_path) that is not another file of
  # the parking dir. Any doubt reads "no".
  local pr="$1" id loc repo own_repo path claimed_by head changed st p ok=1 tmp=""
  id="$(session_pr_task_id "$pr")"
  [ -n "$id" ] || { printf 'no\n'; return 0; }
  if _tc_pr_has_cross_repo_task_link "$pr"; then printf 'no\n'; return 0; fi
  loc="$(_tc_resolve_task_location "$pr" "$id")" || { printf 'no\n'; return 0; }
  repo="${loc%%$'\t'*}"; path="${loc#*$'\t'}"
  own_repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  [ -n "$own_repo" ] && [ "$repo" = "$own_repo" ] || { printf 'no\n'; return 0; }
  case "$path" in "$(_tc_parking_dir)"/*) : ;; *) printf 'no\n'; return 0 ;; esac
  claimed_by="$(_tc_fetch_fm_field "$repo" "$path" claimed_by main)" || { printf 'no\n'; return 0; }
  { [ -z "$claimed_by" ] || [ "$claimed_by" = none ]; } || { printf 'no\n'; return 0; }
  changed="$(_tc_pr_changed "$pr" "$repo")" || { printf 'no\n'; return 0; }
  [ -n "$changed" ] || { printf 'no\n'; return 0; }
  while IFS=$'\t' read -r st p; do
    [ -n "$p" ] || continue
    _tc_is_doc_path "$p" || ok=0
    # another parked task's file may carry a claim change: only the task's own file of the parking dir
    case "$p" in "$(_tc_parking_dir)"/*) [ "$p" = "$path" ] || ok=0 ;; esac
    # the task file itself, still there on the head: it must not have gained a claim
    if [ "$p" = "$path" ] && [ "$st" != removed ]; then
      head="$(_session_gh pr view "$pr" --json headRefOid --jq '.headRefOid' 2>/dev/null)" || ok=0
      [ -n "$head" ] || ok=0
      tmp="$(mktemp "${TMPDIR:-/tmp}/tc-parked.XXXXXX")" || ok=0
      if [ "$ok" = 1 ]; then
        if _tc_fetch_file "$repo" "$path" "$head" "$tmp"; then
          claimed_by="$(_tc_fm_get "$tmp" claimed_by)"
          { [ -z "$claimed_by" ] || [ "$claimed_by" = none ]; } || ok=0
        else ok=0; fi
      fi
      [ -z "$tmp" ] || rm -f "$tmp"
    fi
  done <<<"$changed"
  if [ "$ok" = 1 ]; then printf 'parked-docs\n'; else printf 'no\n'; fi
}

_tc_resolve_task_location_by_id() {
  # $1 owner/repo  $2 task-id → echo "<path>" of the task file on `main` (TODO,
  # then PARKING), or empty (+ nonzero). Id-only counterpart of the same-repo
  # branch of _tc_resolve_task_location, for callers with no PR.
  local repo="$1" id="$2" dir name
  for dir in "$(_tc_task_dir)" "$(_tc_parking_dir)"; do
    name="$(_session_gh api "/repos/$repo/contents/$dir?ref=main" \
            --jq ".[] | select(.name | startswith(\"$id\")) | .name" 2>/dev/null \
            | _tc_filter_task_filename "$id" \
            | head -1)"
    [ -n "$name" ] && { printf '%s/%s' "$dir" "$name"; return 0; }
  done
  return 1
}

_tc_verify_landed() {
  # $1 task-id  [--repo <owner/repo>] → verdict on stdout, exit code:
  #   landed          0  our claim is on `main`
  #   not-landed      1  task absent on `main`, or claimed_by empty there
  #   claimed:<by>    3  another agent holds it on `main`
  #   unknown         4  the API call failed (fail closed)
  # `--repo` names the hub repo (cross-repo callers: a `*-target` clone's origin
  # is the target repo, not the hub). Default: $PWD's origin.
  local id="${1:-}" repo="" claimed_by mine decision path
  [ -n "$id" ] || { _session_log "usage: task_claim.sh verify-landed <task-id> [--repo <owner/repo>]"; return 64; }
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --repo) repo="${2:-}"; [ -n "$repo" ] || { _session_log "task_claim: verify-landed: --repo needs a value"; return 64; }; shift 2 ;;
      *) _session_log "task_claim: verify-landed: unknown argument $1"; return 64 ;;
    esac
  done
  if [ -z "$repo" ]; then
    repo="$(_session_gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
  fi
  [ -n "$repo" ] || { printf 'unknown\n'; return 4; }
  mine="$(_tc_claimant_id)" || { printf 'unknown\n'; return 4; }
  if ! path="$(_tc_resolve_task_location_by_id "$repo" "$id")"; then
    # Distinguish "absent" from "API down": a listing of the task dir must work.
    if _session_gh api "/repos/$repo/contents/$(_tc_task_dir)?ref=main" --jq 'length' >/dev/null 2>&1; then
      printf 'not-landed\n'; return 1
    fi
    printf 'unknown\n'; return 4
  fi
  claimed_by="$(_tc_fetch_fm_field "$repo" "$path" claimed_by)" || { printf 'unknown\n'; return 4; }
  decision="$(_tc_decide "$claimed_by" "$mine")"
  if [ "$decision" = "other" ] && _tc_is_own_cross_repo_clone "$id" "$claimed_by" "$mine" "$(claimant_clone_path)"; then
    decision="mine"
  fi
  if [ "$decision" = "other" ] && _tc_is_legacy_self_claim "$claimed_by" "$(claimant_clone_path)"; then
    decision="mine"
  fi
  case "$decision" in
    mine)  printf 'landed\n'; return 0 ;;
    none)  printf 'not-landed\n'; return 1 ;;
    other) printf 'claimed:%s\n' "$claimed_by"; return 3 ;;
  esac
}

_tc_main() {
  local verb="${1:-}"; shift || true
  case "$verb" in
    acquire)        _tc_acquire "$@" ;;
    read)           _tc_read "$@" ;;
    held)           _tc_held ;;
    desk)           _tc_desk ;;
    release)        _tc_release "$@" ;;
    release-others) _tc_release_others "$@" ;;
    release-mine)   _tc_release_others "$@" ;;  # deprecated alias, T20260720-113930
    pr-owner)       _tc_pr_owner "$@" ;;
    pr-head-claim)  _tc_pr_head_claim "$@" ;;
    pr-parked-docs) _tc_pr_parked_docs "$@" ;;
    host-state)     _tc_host_state "$@"; printf '\n' ;;
    is-doc-path)    _tc_is_doc_path "$@" ;;
    verify-landed)  _tc_verify_landed "$@" ;;
    reclaimable)    _tc_reclaimable "$@" ;;
    unlock)         _tc_unlock "$@" ;;
    claimant-id)    _tc_claimant_id; printf '\n'; claimant_cache_record "$(_tc_claimant_id 2>/dev/null)" >/dev/null 2>&1 || true ;;
    whois)          claimant_cache_whois "$@" ;;
    claimants)      if [ "${1:-}" = "--prune" ]; then claimant_cache_prune; else claimant_cache_list; fi ;;
    *) _session_log "usage: task_claim.sh <acquire [--force]|read|release|release-others|held|desk|pr-owner|pr-head-claim|pr-parked-docs|host-state|is-doc-path|verify-landed|reclaimable|unlock|claimant-id|whois|claimants> [task-id|pr-number] [args]"; return 64 ;;
  esac
}

# Dispatch only when executed directly; sourcing (tests) is side-effect-free.
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  _tc_main "$@"
fi
