#!/usr/bin/env bash
# migrate.sh — move a task file from one repo's dev/TODO/ to another's
# (T20260827-201400). See task/verbs/migrate.md for the full design.
#
# All mutating git/gh work runs against fresh /tmp clones — never the
# caller's interactive sibling clones (T20260629-332546's
# feedback_ephemeral_clone_cross_repo guard, mirroring /drive Phase 1.5).
set -euo pipefail

# shellcheck source=../../_queue/queue.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../_queue/queue.sh"
# shellcheck source=../../task/scripts/_lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../task/scripts/_lib.sh"   # todo-dependants (derived, T20261125-361713)

# --- frontmatter helpers (pure — touch only the leading '---' fence) --------

# mt-fm-get <file> <field> — print the field's value, or empty if absent.
mt-fm-get() {
  local file="$1" field="$2"
  awk -v field="$field" '
    NR==1 && $0=="---" { in_fm=1; next }
    in_fm && $0=="---" { exit }
    in_fm && $0 ~ "^"field":" { sub("^"field":[[:space:]]*", ""); print; exit }
  ' "$file"
}

# mt-fm-delete <file> <field> — remove the field's line from the frontmatter
# fence only; body lines (even ones that look like frontmatter) are untouched.
mt-fm-delete() {
  local file="$1" field="$2" tmp
  tmp="$(mktemp)"
  awk -v field="$field" '
    NR==1 && $0=="---" { in_fm=1; print; next }
    in_fm && $0=="---" { in_fm=0; print; next }
    in_fm && $0 ~ "^"field":" { next }
    { print }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}

# --- collision check (T20260827-201400 Solution step 2) ---------------------

# mt-collision-check <target-dev-dir> <task-id> — exit 0 if the id exists
# nowhere under target's TODO/PARKING/JOURNAL, else exit 1 and print the hit.
mt-collision-check() {
  local dev_dir="$1" task_id="$2" dir match
  shopt -s nullglob
  for dir in "$dev_dir/TODO" "$dev_dir/PARKING" "$dev_dir/JOURNAL"; do
    [ -d "$dir" ] || continue
    for match in "$dir"/*"${task_id}"*; do
      echo "collision: $match"
      shopt -u nullglob
      return 1
    done
  done
  shopt -u nullglob
  return 0
}

# --- bidirectional-blocking check (Solution step 3) -------------------------

# mt-blocking-check <source-todo-dir> <task-id> <task-file> — exit 0 if clear
# to migrate, else exit 1 with a reason. Per lifecycle.md's "Blocking:
# Bidirectional Links": neither the migrated task's own blocks: field nor
# another source task's "Blocked by T<id>" pointing at it may be non-empty.
mt-blocking-check() {
  local todo_dir="$1" task_id="$2" task_file="$3" blocks other

  blocks="$(mt-fm-get "$task_file" blocks)"
  if [ -n "$blocks" ] && [ "$blocks" != "[]" ]; then
    echo "blocks: non-empty ($blocks) — migrating would move the blocker out from under what it blocks"
    return 1
  fi

  # Derived dependants (todo-dependants): every source task whose depends_on or
  # `Blocked by` status names the migrated id, plus a legacy blocks: line (above).
  # Replaces the old per-file grep of `Blocked by`; depends_on is now covered too.
  other="$(todo-dependants "$task_id" "$todo_dir" | head -n1)"
  if [ -n "$other" ]; then
    echo "another source task ($other) depends on / is Blocked by $task_id"
    return 1
  fi
  # Fixture-style (non-canonical) ids are invisible to todo-dependants: plain status scan.
  local self_base; self_base="$(basename "$task_file")"
  for other in "$todo_dir"/*.md; do
    [ -f "$other" ] || continue
    [ "$(basename "$other")" = "$self_base" ] && continue
    if grep -qE "^status:[[:space:]]*Blocked by .*\b${task_id}\b" "$other"; then
      echo "another source task ($(basename "$other")) is Blocked by $task_id"
      return 1
    fi
  done
  return 0
}

# --- target-side "blocked by the migrated task" lookup ---------------------

# mt-target-blocked-by <target-todo-dir> <task-id> — print the T<id> of the
# first target-repo task that depends on <task-id> (depends_on, or a legacy
# "Blocked by <task-id>" status), or nothing.
# This is the *legitimate* insert-before trigger: the migrated task becomes
# someone else's blocker once it lands in the target queue. It is distinct
# from (and not hard-failed by) mt-blocking-check, which only rejects a
# still-live dependency on the SOURCE side.
mt-target-blocked-by() {
  local todo_dir="$1" task_id="$2" other base
  # Derived dependants of the migrated id among the target tasks (depends_on or
  # `Blocked by`); the legacy blocks: line lives on the migrated task, which is
  # not in the target dir yet and is hard-failed by mt-blocking-check.
  # Status scan first: it also reads fixture-style ids (T2-*.md), which
  # todo-dependants (canonical ids only) cannot.
  for other in "$todo_dir"/*.md; do
    [ -f "$other" ] || continue
    if grep -qE "^status:[[:space:]]*Blocked by .*\b${task_id}\b" "$other"; then
      base="$(basename "$other")"
      if [[ "$base" =~ ^(T[0-9]{8}-[0-9]{6}) ]]; then echo "${BASH_REMATCH[1]}"; else echo "${base%%-*}"; fi
      return 0
    fi
  done
  # depends_on (and canonical ids): derived dependants of the migrated id.
  other="$(todo-dependants "$task_id" "$todo_dir" 2>/dev/null | head -n1)"
  if [ -n "$other" ]; then printf '%s\n' "$other"; return 0; fi
  return 0
}

# --- queue.md append-or-insert-before (Solution — reuses /task stage's algorithm) -

# mt-queue-insert <queue-file> <task-id> <slug> <title> <blocks-task-id>
# Thin wrapper over the shared _queue/queue.sh: append, unless blocks-task-id
# is non-empty and already queued — then insert immediately before it.
mt-queue-insert() {
  local queue="$1" task_id="$2" slug="$3" title="$4" blocks="$5"
  q_insert_before "$queue" "$task_id" "$slug" "$title" "$blocks"
}

# --- title extraction --------------------------------------------------------

# mt-task-title <task-file> <task-id> — the "# T<id>: <title>" heading text.
mt-task-title() {
  local file="$1" task_id="$2"
  awk -v id="$task_id" -v FS=": " '
    $0 ~ "^# "id":" { sub("^# "id": *", ""); print; exit }
  ' "$file"
}

# --- staged copy (shared by --dry-run and the live push) --------------------

# mt-stage-copy <source-file> <staged-file> — copy the task, strip target-repo:/
# target-path:, then genericize (or refuse on) internal identifiers
# (T20260919-231319). Exit 9 when the identifier check refuses.
#
# --no-own-repo-exclusion is REQUIRED: cwd is the SOURCE repo being migrated
# OUT of, so lint_identifiers.py's default own-slug exclusion would suppress
# the one hit this check exists to catch (found in review of PR #104).
mt-stage-copy() {
  local source_file="$1" staged="$2" lint_id_script
  cp "$source_file" "$staged"
  mt-fm-delete "$staged" target-repo
  mt-fm-delete "$staged" target-path
  lint_id_script="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/repo-conventions/scripts/lint_identifiers.py"
  if command -v python3 >/dev/null 2>&1 && [ -f "$lint_id_script" ]; then
    if ! python3 "$lint_id_script" --changed "$staged" --fix --no-own-repo-exclusion; then
      echo "migrate-task: internal-identifier check refused the staged copy (see output above) — disposition the finding(s), then retry" >&2
      return 9
    fi
  fi
  return 0
}

# --- live destination landing (Solution step 6) -----------------------------

# mt-land-destination <source-file> <target-dir> <id> <slug> <title> <target-blocks>
# Add-before-remove: land the task in the TARGET repo only (branch
# t<id>-migrate-in, commit, push, PR). Works in a fresh ephemeral clone of the
# target's origin, never in <target-dir> itself (it may be a live session's
# working tree; <target-dir> is read only for its origin URL). Prints the PR URL.
# Exit: 0 ok; 9 identifier refusal; 10 no origin / clone failed; 5 collision in
# the fresh clone; 11 destination branch already pushed; 12 lint_tasks rejected;
# 13 push or PR creation failed. Source side (step 7) is NOT touched here.
mt-land-destination() {
  local source_file="$1" target_dir="$2" task_id="$3" slug="$4" title="$5" target_blocks="$6"
  local url branch clone rc=0
  branch="t${task_id#T}-migrate-in"
  url="$(git -C "$target_dir" remote get-url origin 2>/dev/null)" || {
    echo "migrate-task: target $target_dir has no 'origin' remote — cannot push" >&2
    return 10
  }
  # A relative local-path origin is relative to the target clone, not our cwd.
  if [ -e "$target_dir/$url" ] && [ "${url#/}" = "$url" ] && [ -d "$target_dir/$url" ]; then url="$(cd "$target_dir/$url" && pwd)"; fi
  clone="$(mktemp -d "${TMPDIR:-/tmp}/migrate-in-${task_id}.XXXXXX")"
  mt-land-in-clone "$source_file" "$url" "$task_id" "$slug" "$title" "$target_blocks" "$branch" "$clone" || rc=$?
  rm -rf "$clone"
  return "$rc"
}

mt-land-in-clone() {
  local source_file="$1" url="$2" task_id="$3" slug="$4" title="$5" target_blocks="$6" branch="$7" clone="$8"
  local out pr_url lint_tasks
  if ! git clone -q "$url" "$clone/repo" 2>/dev/null; then
    echo "migrate-task: could not clone the target's origin" >&2
    return 10
  fi
  local repo="$clone/repo"
  if out="$(mt-collision-check "$repo/dev" "$task_id")"; then :; else
    echo "migrate-task: $out" >&2
    return 5
  fi
  if git -C "$repo" ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1; then
    echo "migrate-task: branch $branch already exists on target origin — a prior run may have opened the PR; resolve it first" >&2
    return 11
  fi
  git -C "$repo" checkout -q -b "$branch" || return 13
  mkdir -p "$repo/dev/TODO" || return 13
  mt-stage-copy "$source_file" "$repo/dev/TODO/$slug" || return $?
  lint_tasks="$repo/repo-conventions/scripts/lint_tasks.py"
  if [ -f "$lint_tasks" ] && command -v python3 >/dev/null 2>&1; then
    if ! (cd "$repo" && python3 "$lint_tasks" --changed "dev/TODO/$slug"); then
      echo "migrate-task: target's lint_tasks.py rejected the migrated file" >&2
      return 12
    fi
  fi
  [ -f "$repo/dev/TODO/queue.md" ] || : > "$repo/dev/TODO/queue.md"
  mt-queue-insert "$repo/dev/TODO/queue.md" "$task_id" "$slug" "$title" "$target_blocks" || return 13
  git -C "$repo" add dev/TODO || return 13
  if ! git -C "$repo" commit -q -m "docs(tasks): migrate in ${task_id}" -m "Moved from another repo via /task migrate." ; then
    echo "migrate-task: commit failed in the target clone (git identity configured?)" >&2
    return 13
  fi
  if ! git -C "$repo" push -q origin "$branch" 2>/dev/null; then
    echo "migrate-task: push to target origin failed" >&2
    return 13
  fi
  if ! pr_url="$(cd "$repo" && gh pr create --head "$branch" \
      --title "docs(tasks): migrate in ${task_id}" \
      --body "Adds ${task_id} (${title}) to dev/TODO/ and queue.md, migrated via /task migrate.")"; then
    echo "migrate-task: branch $branch pushed but 'gh pr create' failed — open the PR by hand" >&2
    return 13
  fi
  printf '%s\n' "$pr_url"
}

# --- orchestrator ------------------------------------------------------------

# migrate-task <task-id> <target-repo> [--dry-run]
migrate-task() {
  local task_id="" target_arg="" dry_run=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dry-run) dry_run=1; shift ;;
      -*)
        echo "migrate-task: unrecognized flag: $1" >&2
        return 2
        ;;
      *)
        if [ -z "$task_id" ]; then
          task_id="$1"
        elif [ -z "$target_arg" ]; then
          target_arg="$1"
        else
          echo "migrate-task: unexpected extra argument: $1" >&2
          return 2
        fi
        shift
        ;;
    esac
  done
  if [ -z "$task_id" ] || [ -z "$target_arg" ]; then
    echo "usage: migrate-task <task-id> <target-repo> [--dry-run]" >&2
    return 2
  fi

  # Canonical id shape only (T + 8-digit date + '-' + 6-digit random, per
  # _taskid/new.sh) — rejects anything containing a path separator or other
  # traversal-relevant character BEFORE it ever reaches a glob. Without this,
  # a caller-controlled id like "../PARKING/T20260101-000005" resolves the
  # dev/TODO/"$task_id"-*.md glob straight out of dev/TODO/ into an arbitrary
  # file, which the rest of this function would then happily read and print.
  if [[ ! "$task_id" =~ ^T[0-9]{8}-[0-9]{6}$ ]]; then
    echo "migrate-task: '$task_id' is not a canonical task id (T<8 digits>-<6 digits>)" >&2
    return 2
  fi

  # Step 1: resolve source (cwd) and target repo.
  local matches source_file
  matches=(dev/TODO/"${task_id}"-*.md)
  if [ ! -f "${matches[0]:-}" ]; then
    echo "migrate-task: ${task_id} not found under dev/TODO/ in $(pwd)" >&2
    return 3
  fi
  if [ "${#matches[@]}" -gt 1 ]; then
    echo "migrate-task: ${task_id} matches ${#matches[@]} files under dev/TODO/ — expected exactly one: ${matches[*]}" >&2
    return 3
  fi
  source_file="${matches[0]}"
  local slug; slug="$(basename "$source_file")"
  local source_repo_root; source_repo_root="$(pwd)"

  local target_dir
  if [ -d "$target_arg" ]; then
    target_dir="$target_arg"
  elif target_dir="$(todo-resolve-repo "$target_arg")"; then
    echo "migrate-task: target resolved to $target_dir" >&2  # a registry name / alias / owner/name, matched by repo-resolve (T20261101-115518)
  else
    echo "migrate-task: remote target-repo slugs require 'gh' and a real clone — not exercised in this fixture path" >&2
    return 4
  fi

  # Step 2: collision-check against target.
  local collision_out
  if ! collision_out="$(mt-collision-check "$target_dir/dev" "$task_id")"; then
    echo "migrate-task: $collision_out" >&2
    return 5
  fi

  # Step 3: bidirectional-blocking check against source.
  local blocking_out
  if ! blocking_out="$(mt-blocking-check "$source_repo_root/dev/TODO" "$task_id" "$source_file")"; then
    echo "migrate-task: blocked — $blocking_out" >&2
    return 6
  fi

  # claimed_by guard — hard-fail rather than silently drop an in-progress claim.
  local claimed_by; claimed_by="$(mt-fm-get "$source_file" claimed_by)"
  if [ -n "$claimed_by" ]; then
    echo "migrate-task: claimed_by is non-empty ($claimed_by) — release the claim before migrating" >&2
    return 7
  fi

  local title; title="$(mt-task-title "$source_file" "$task_id")"
  # NOTE: the migrated task's own `blocks:` field is always empty by this
  # point — mt-blocking-check above hard-fails on a non-empty one. The
  # legitimate insert-before trigger is the OTHER direction: a task already
  # in the TARGET queue that is itself "Blocked by" the task being migrated.
  local target_blocks; target_blocks="$(mt-target-blocked-by "$target_dir/dev/TODO" "$task_id")"

  if [ "$dry_run" -eq 1 ]; then
    local staged queue_before queue_after
    staged="$(mktemp)"; queue_before="$(mktemp)"; queue_after="$(mktemp)"
    # shellcheck disable=SC2064  # intentional: expand the paths now, not at trap time
    trap "rm -f '$staged' '$queue_before' '$queue_after'" EXIT

    mt-stage-copy "$source_file" "$staged" || return $?

    echo "=== would add to ${target_dir}/dev/TODO/${slug} ==="
    diff -u /dev/null "$staged" || true

    if [ -f "$target_dir/dev/TODO/queue.md" ]; then
      cp "$target_dir/dev/TODO/queue.md" "$queue_before"
    else
      : > "$queue_before"
    fi
    cp "$queue_before" "$queue_after"
    mt-queue-insert "$queue_after" "$task_id" "$slug" "$title" "$target_blocks"
    echo "=== would update ${target_dir}/dev/TODO/queue.md ==="
    diff -u "$queue_before" "$queue_after" || true
    if [ -n "$target_blocks" ]; then
      echo "(inserted immediately before $target_blocks — it is Blocked by $task_id)"
    fi

    echo "=== would git mv source to dev/JOURNAL/<today>-${slug} ==="
    echo "(status: Done; ## Migrated section added; removed from source queue.md)"
    return 0
  fi

  mt-land-destination "$source_file" "$target_dir" "$task_id" "$slug" "$title" "$target_blocks"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  migrate-task "$@"
fi
