#!/usr/bin/env bash
# _session/claimant-cache.sh — machine-local reverse lookup for claimant ids
# (T20261012-342180). Sourceable; defines functions only.
#
# A claimed_by value (cc1-<machine-id>:<path-hash>) is opaque by design, so
# nobody can tell which clone holds a claim. This cache remembers, on THIS box,
# what each id this box computed stood for:
#
#   $CCXP_PROFILE_DIR/ccxp/claimants.tsv    mode 600, never in a repo
#   columns: id <TAB> clone_path <TAB> repo_slug <TAB> branch <TAB> last_seen
#
# It is informational only: nothing here feeds claim, reclaim or merge
# decisions. It never stores the claimant secret (only the already-published id
# plus the path the id was computed from). Writes are best-effort: a failure
# returns nonzero and callers ignore it.
#
# Needs claimant-id.sh (claimant_machine_id, CCXP_PROFILE_DIR) and lock.sh
# sourced first; task_claim.sh does both.

_CC_LOCK_MAX_AGE=30
# shellcheck source=../_gh/remote-url.sh
if [ -f "$(dirname "${BASH_SOURCE[0]}")/../_gh/remote-url.sh" ]; then . "$(dirname "${BASH_SOURCE[0]}")/../_gh/remote-url.sh"; fi

claimant_cache_file() {
  if [ -n "${CLAIMANT_CACHE_FILE:-}" ]; then printf '%s' "$CLAIMANT_CACHE_FILE"
  elif [ -n "${CLAIMANT_STATE_DIR:-}" ] && [ "$CLAIMANT_STATE_DIR" != "${CCXP_PROFILE_DIR:-}/state" ]; then
    # State dir overridden (tests, sandboxes): the cache follows it, never the real profile.
    printf '%s/claimants.tsv' "$CLAIMANT_STATE_DIR"
  elif [ -n "${CCXP_PROFILE_DIR:-}" ]; then printf '%s/ccxp/claimants.tsv' "$CCXP_PROFILE_DIR"
  else return 1; fi
}

# $1 clone path -> owner/repo from origin (no network), empty when unknown.
_cc_repo_slug() {
  local url
  url="$(git -C "$1" remote get-url origin 2>/dev/null)" || return 0
  printf '%s' "$(remote-slug "$url" 2>/dev/null)"
}

# claimant_cache_record <id> [clone-path]: idempotent upsert, refreshes last_seen.
claimant_cache_record() {
  local id="${1:-}" path="${2:-}" file dir repo branch now tmp lock
  [ -n "$id" ] || return 64
  [ -n "$path" ] || path="$(claimant_clone_path)"
  case "$id$path" in *$'\t'*|*$'\n'*) return 1 ;; esac
  file="$(claimant_cache_file)" || return 1
  dir="${file%/*}"
  repo="$(_cc_repo_slug "$path")"
  branch="$(git -C "$path" symbolic-ref --short -q HEAD 2>/dev/null || true)"
  case "$repo$branch" in *$'\t'*|*$'\n'*) repo=""; branch="" ;; esac
  repo="${repo:--}"; branch="${branch:--}"   # '-' placeholder: empty fields would collapse on read (tab is IFS whitespace)
  now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  ( umask 077; mkdir -p "$dir" ) 2>/dev/null || return 1
  lock="$file.lock"
  lock_acquire "$lock" "$_CC_LOCK_MAX_AGE" 100 0.1 || return 1
  tmp="$(umask 077; mktemp "$dir/.claimants.XXXXXX")" || { lock_release "$lock"; return 1; }
  {
    [ -f "$file" ] && awk -F'\t' -v id="$id" '$1 != id' "$file"
    printf '%s\t%s\t%s\t%s\t%s\n' "$id" "$path" "$repo" "$branch" "$now"
  } > "$tmp" 2>/dev/null && chmod 600 "$tmp" && mv -f "$tmp" "$file" || { rm -f "$tmp"; lock_release "$lock"; return 1; }
  lock_release "$lock"
}

# hub task id from an ephemeral cross-repo clone basename: <task-id>-<slug>-target
_cc_hub_task() {
  local b="${1##*/}"
  [[ "$b" =~ ^(T[0-9]{8}-[0-9]+)-.*-target$ ]] && printf '%s' "${BASH_REMATCH[1]}"
  return 0
}

# claimant_cache_whois <id|owned:<id>>
# exit 0 hit, 1 same machine but not cached, 2 other host (or malformed id), 64 usage.
claimant_cache_whois() {
  local id="${1:-}" file mine row cpath repo branch seen state hub
  [ -n "$id" ] || return 64
  id="${id#owned:}"
  claimant_is_current_shape "$id" || { printf 'unknown (not a cc1- claimant id)\n'; return 2; }
  mine="$(claimant_machine_id 2>/dev/null)" || mine=""
  [ "${id%%:*}" = "cc1-$mine" ] || { printf 'unknown (other host)\n'; return 2; }
  file="$(claimant_cache_file)" || { printf 'unknown (not in cache)\n'; return 1; }
  row="$([ -f "$file" ] && awk -F'\t' -v id="$id" '$1 == id {print; exit}' "$file")"
  [ -n "$row" ] || { printf 'unknown (not in cache)\n'; return 1; }
  IFS=$'\t' read -r _ cpath repo branch seen <<<"$row"
  state=ok; [ -d "$cpath" ] || state=missing
  hub="$(_cc_hub_task "$cpath")"
  printf 'clone_path=%s repo=%s branch=%s last_seen=%s path=%s%s\n' \
    "$cpath" "${repo:--}" "${branch:--}" "$seen" "$state" "${hub:+ hub_task=$hub}"
}

# claimant_cache_list: one whois-style line per entry, prefixed by the id.
claimant_cache_list() {
  local file id cpath repo branch seen state
  file="$(claimant_cache_file)" || return 0
  [ -f "$file" ] || return 0
  while IFS=$'\t' read -r id cpath repo branch seen; do
    [ -n "$id" ] || continue
    state=ok; [ -d "$cpath" ] || state=missing
    printf '%s clone_path=%s repo=%s branch=%s last_seen=%s path=%s\n' \
      "$id" "$cpath" "${repo:--}" "${branch:--}" "$seen" "$state"
  done < "$file"
}

# claimant_cache_prune: drop entries whose clone path no longer exists; prints the count.
claimant_cache_prune() {
  local file dir tmp lock id cpath rest n=0
  file="$(claimant_cache_file)" || return 0
  [ -f "$file" ] || { printf '0\n'; return 0; }
  dir="${file%/*}"; lock="$file.lock"
  lock_acquire "$lock" "$_CC_LOCK_MAX_AGE" 100 0.1 || return 1
  tmp="$(umask 077; mktemp "$dir/.claimants.XXXXXX")" || { lock_release "$lock"; return 1; }
  while IFS=$'\t' read -r id cpath rest; do
    [ -n "$id" ] || continue
    if [ -d "$cpath" ]; then printf '%s\t%s\t%s\n' "$id" "$cpath" "$rest" >> "$tmp"; else n=$((n + 1)); fi
  done < "$file"
  chmod 600 "$tmp" && mv -f "$tmp" "$file" || { rm -f "$tmp"; lock_release "$lock"; return 1; }
  lock_release "$lock"
  printf '%s\n' "$n"
}
