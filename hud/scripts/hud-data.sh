#!/usr/bin/env bash
# JSON data helper for the ccxp-hud mod (T20261022-345549).
#
# Reads a statusLine-shaped JSON object on stdin ({cwd, session_id, ...}) and
# prints ONE JSON object built from the SAME sl-* functions (hud-lib.sh)
# so there is a single source of truth and the claimant secret never
# leaves bash (the mod only ever sees task id/title, never the claimed_by value):
#
#   {"repo","task_id","task_title","chain","branch","worktree",   # chain: null | {"ids","depth","capped","cycle"} = the claimed task's dependency chain (null without an open dependency)
#    "cwd","repo_slug","repo_root","head","dirty","gh_account",  # repo identity for the session
#                         # cwd. `repo` stays the always-present name (origin's last path part, else
#                         # the folder name). The rest are null outside a git repo: repo_slug =
#                         # owner/name; head = short id when detached ("" otherwise); dirty = changed
#                         # tracked files, capped 99, null when unknown; gh_account from direnv/.envrc
#                         # GH_CONFIG_DIR + hosts.yml (never the token; cached 60 s; no network)
#    "active_repo": null | "<name>",   # set when the `/repo switch` pointer is valid and names another clone: repo, repo_slug, repo_root, branch, worktree, head, dirty, gh_account, behind, task_* and queue then describe THAT clone (read-only: git -C, origin/<default>, plain reads); null = everything describes the cwd clone
#    "autopilot": null | {"status","prefix","elapsed_hr","requested_hr",
#                         "stuck","cycle","last_outcome","last_task",
#                         "stuck_reason","stop_reason","merged",
#                         "next_wake_at",   # epoch secs of the next loop, 0 = none/unknown
#                         "busy","current_task",   # busy: a cycle is running; current_task: its task id ("" = unknown)
#                         "busy_slots",   # parallel cycles running (max_dop > 1), 0 when none, 1 for a single cycle
#                         "busy_routine", # of those, the cycles in routine slots (not marked urgent), the ones counted against max_dop less reserved
#                         "stats"},   # null | {"has_history","approx","merged_24h","cycles_24h","avg_merged_24h","trend"}: rolling 24h vs lifetime avg/day
#    "ap_config": null | {"max_dop","reserved_slots","source","file"},   # the autopilot's EFFECTIVE settings (autopilot-state.sh config-show --json via sl-autopilot-config, cached per repo): null unless the autopilot is on/paused or the repo's autopilot config file exists; reserved_slots is null when the autopilot script does not report it; source = override|default; file = the config file exists
#    "ledger": null | {"running":[{"job","title"}],"queued":<count of jobs the throttle gate refused and ledger.sh queue holds, never counted as running>,"lifetime_jobs","parked":[{"id"}],
#                      "next_job","updated_at","md"},   # ledger.sh file; md = absolute path of this session's ledger.md (shown on the details LEDGER row)
#    "queue": null | {"total","ready","blocked","epic","claimed","apclaimed","needs"[,"source","branch"|"fallback"][,"active_repo"]},   # active_repo (a name) is set when /repo switch points the cell at another clone
#                         # dev/TODO/queue.md breakdown (sl-queue-json in hud-lib.sh: buckets sum to total); null without a queue.
#                         # `source`/`branch` unless stdin `queue_source` is "working-tree" (opt-in): read from origin/<branch>
#                         # (git object reads, no checkout); `source:"working-tree",fallback:true` when origin/<default> was unavailable
#    "ci": null | {"state","at"[,"eta"][,"repo"]},   # last run of the CONFIGURED workflow (hud-ci.sh); eta only while running; repo = the name of the repository it reports (`ci.repo`, else the session's clone)
#    "nightly": null | {"red","green"?,"strip"},   # SynxDB nightly: red and green days in the last 30 UTC days + last-7-days strip (+ - .), cached 30 min (hud-nightly.sh)
#    "kpi": null | {"at","ci_green"?,"backlog"?,"ttfr_h"?,"ttr_h"?},   # ops KPIs from the repo's ccxp-kpi file in the profile dir (hud-kpi.sh): null when the file is missing, unreadable or older than 2 days
#    "usage_mode"?: {"mode":"GREEN|AMBER|RED","windows":[{"label":"DAY|WEEK","known":bool,"used","rate_pct_h","runout_h"?,"p","cell","fill","colour","resets","as_of"?,"since"?,"stuck"?,"unlimited"?}]},   # usage-mode.sh --json (marker cell, colour and mode of each window; used and rate null when unknown; unlimited: DAY of a plan without a five-hour limit); absent when it cannot run
#    "rate_rounds"?: {"five_hour":[{"r":<reset>,"s":[{"t","u"}]}],"seven_day":[..]},   # the newest 3 usage windows of each history log (hud-rate-cache.sh rounds), for the HUD's last-round strip; absent without any log; local files only
#    "rca": null | {"done","total","unhandled","items":[{"ts","run","workflow","state","age"}]},   # RCA progress of the Slack failure alerts of the last 7 days, from the local alert-state file (alerts-due.sh list; hud-rca.sh): total/done counts, unhandled = reported|unhandled older than stdin `rca_grace_minutes` (default 30), items newest first (max 20; age in minutes); null when there is no alert line; local file only, no Slack or network
#    "hub": null | {"hub","open","pins","top"},   # hub cell (hud-hub.sh): open tasks across the members of the hub repo (git config ccxp.hubRepo / CCXP_HUB_REPO, or this repo when its origin default branch carries dev/HUB.md), the pins that name an open task, and the first one as top = null | {"repo","id","title"}; answered from a cache (default 5 min), detached refresh, no network or todo-hub run on a render; null when no hub is configured or nothing is cached yet
#    "issues": null | {"open","undelivered","hwm"?: {"d180","d30","d7"}},   # opt-in customer-issue stats (stdin `issues` {repo,gh_config_dir?}); cached 15 min, detached refresh (hud-issues.sh)
#    "trend": null | {"rows":[{"key","label","short","full"}]},   # weekly trend one-liners for queue / support / AP (hud-trend.sh): Monday-aligned UTC weeks, stock + flow + sparkline; answered from a cache (default 10 min), detached refresh, no network on a render; null when off (stdin `show_trend` false) or nothing is known
#    "bus": null | {"setup","name","label","profile","owner","clash","unread","from","sent","received","delivered","queued","queued_late","window_days","truncated","address","sessions","others"},   # cross-account bus: setup, this session's agent name, who holds the name, counts of notes sent and received in the retention window, unread (live), other agents; local files only, counts and names (hud-bus.sh, _bus/bus.sh info --json); null when off or not set up for this profile
#    "local": null | {"up","model","memory","others","pressure","running","queued","done_today","failed_today","claude_today","tokens_today","failed_recent"},   # the local lane (hud-local.sh): Ollama state from a cache refreshed detached, jobs from the launcher's records; null when off (stdin `show_local` false) or nothing to say
#    "behind": null | {"behind","ahead","base"},   # commits the branch is behind / ahead of its upstream ("base":"upstream") or origin's default branch ("origin"); null when 0/0, detached, or no reference (hud-behind.sh)
#    "plugin": null | {"installed","latest","url"?},   # ccxp-skills version; latest = highest known release, null when unknown (hud-version.sh)
#    "anchor_chip": "pointer · lsc-pa",   # (only when this session has a registry record) anchor, plus ` · <active repo>` after a /repo switch, `unanchored` when refused; one file read (sl-anchor-chip)
#    "last_input_at": 0}        # epoch secs of this session's last prompt (0 = unknown)
#
# stdin also carries the mod's `ci` config ({workflow,branch?,repo?} or null) and
# `ci_ttl` (poll seconds), `show_version` (bool, default true), `show_bus` (bool, default true), `show_local` (bool, default true), `show_trend` (bool, default true),
# `rca_grace_minutes` (number, default 30), `issues` ({repo,gh_config_dir?} or null = off), `queue_source` ("default-branch" default, also for absent or unknown | "working-tree" opt-in). Never exits non-zero: any failure prints "{}" so the mod
# keeps its last good snapshot. The only network use is the detached, cached,
# time-limited CI lookup in hud-ci.sh; the only writes are its cache files (and the rate-limited detached `git fetch origin <default>` unless queue_source is working-tree, and only when a queue exists).

_HD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=hud-lib.sh
. "$_HD_DIR/hud-lib.sh"
# shellcheck source=hud-ci.sh
. "$_HD_DIR/hud-ci.sh"
# shellcheck source=hud-bus.sh
. "$_HD_DIR/hud-bus.sh"
# shellcheck source=hud-version.sh
. "$_HD_DIR/hud-version.sh"
# shellcheck source=hud-behind.sh
. "$_HD_DIR/hud-behind.sh"
# shellcheck source=hud-queue-hwm.sh
. "$_HD_DIR/hud-queue-hwm.sh"
# shellcheck source=../../_repos/active.sh
[ -r "$_HD_DIR/../../_repos/active.sh" ] && . "$_HD_DIR/../../_repos/active.sh"
# shellcheck source=hud-nightly.sh
. "$_HD_DIR/hud-nightly.sh"
# shellcheck source=hud-kpi.sh
. "$_HD_DIR/hud-kpi.sh"
# shellcheck source=hud-issues.sh
. "$_HD_DIR/hud-issues.sh"
# shellcheck source=hud-trend.sh
. "$_HD_DIR/hud-trend.sh"
# shellcheck source=hud-rca.sh
. "$_HD_DIR/hud-rca.sh"
# shellcheck source=hud-hub.sh
. "$_HD_DIR/hud-hub.sh"
# shellcheck source=hud-rate-cache.sh
. "$_HD_DIR/hud-rate-cache.sh"
# shellcheck source=hud-local.sh
. "$_HD_DIR/hud-local.sh"

hud-data() {
  local input cwd session_id ci_cfg ci_ttl show_version queue_source
  input=$(cat)
  cwd=$(printf '%s' "$input" | jq -r '.cwd // .workspace.current_dir // ""' 2>/dev/null) || cwd=""
  session_id=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null) || session_id=""
  [ -n "$cwd" ] || cwd="$PWD"
  ci_cfg=$(printf '%s' "$input" | jq -c '.ci // null' 2>/dev/null) || ci_cfg="null"
  ci_ttl=$(printf '%s' "$input" | jq -r '(.ci_ttl // 0) | floor' 2>/dev/null) || ci_ttl=0

  show_version=$(printf '%s' "$input" | jq -r 'if .show_version == false then 0 else 1 end' 2>/dev/null) || show_version=1

  queue_source=$(printf '%s' "$input" | jq -r 'if .queue_source == "working-tree" then "working-tree" else "default-branch" end' 2>/dev/null) || queue_source="default-branch"

  local repo_root clone_id label task_id="" task_title="" branch rec
  repo_root=$(sl-repo-root "$cwd")
  # The repo this session acts on (`active-resolve`, T20261214-100864: the session record, never the profile pointer file, so
  # another session's `/repo switch` cannot move this HUD): when valid and not the cwd clone, the repo identity
  # cells (name, slug, branch, worktree, dirty, behind, account, task) and the queue describe that
  # clone (`id_root`); ledger and CI stay with the session's own clone, while the autopilot cell, its stats and config and the
  # trend read the data directory of that same repo (T20261214-220182; it is the repo `/autopilot on` binds). Read-only:
  # `git -C`, plain reads, no checkout. A stale or absent pointer leaves id_root = repo_root.
  local id_root="$repo_root" active="" active_name=""
  if declare -F active-resolve >/dev/null 2>&1; then
    # one file read of this session's record (the hook's session_id); the full resolver (a registry lookup by name) only runs
    # when the record names a repo without a usable path. No record = no switch, with no process spawned.
    local arec apath aname
    arec=$(sl-active-record "$session_id" 2>/dev/null) || arec=""
    apath="${arec%%$'\t'*}"; aname="${arec#*$'\t'}"
    if [ -n "$apath" ] && [ -d "$apath/dev/TODO" ] && [ -e "$apath/.git" ]; then active="$apath"
    elif [ -n "$aname" ]; then
      # the cwd fallback of the resolver is the HUD input's repo, not this process's directory
      active=$( cd "$repo_root" 2>/dev/null && active-resolve 2>/dev/null ) || active=""
    fi
    if [ -n "$active" ] && [ "$active" != "$(cd -P "$repo_root" 2>/dev/null && pwd -P)" ]; then id_root="$active"; else active=""; fi
  fi
  # A pointer git cannot read (corrupt .git, unsafe owner) counts as stale: never a marker without an identity.
  if [ -n "$active" ] && ! git -C "$active" rev-parse --show-toplevel >/dev/null 2>&1; then active=""; id_root="$repo_root"; fi
  if [ -n "$active" ]; then
    active_name=$(sl-origin-name "$active"); [ -n "$active_name" ] || active_name=$(basename "$active")
  fi
  clone_id=$(sl-clone-id "$id_root")
  label=$(sl-claimed-task-label "$id_root/dev/TODO" "$clone_id")
  if [ -n "$label" ]; then
    task_id="${label%%:*}"
    [ "$label" = "$task_id" ] || task_title="${label#*: }"
  fi
  local chain="null"
  [ -z "$task_id" ] || chain=$(sl-task-chain-json "$id_root" "$task_id" 2>/dev/null) || chain="null"
  [ -n "$chain" ] || chain="null"
  branch=$(sl-branch-name "$id_root")
  # Linked worktree name ("" in the main checkout): git-dir differs from the
  # shared common dir only inside `git worktree add` checkouts.
  local worktree="" gd cd_
  gd=$(git -C "$id_root" rev-parse --absolute-git-dir 2>/dev/null) || gd=""
  cd_=$(git -C "$id_root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || cd_=""
  if [ -n "$gd" ] && [ -n "$cd_" ] && [ "$gd" != "$cd_" ]; then worktree=$(basename "$id_root"); fi
  local HUD_AP_DATA_DIR_ROOT="$id_root" HUD_AP_DATA_DIR=""
  HUD_AP_DATA_DIR=$(sl-ap-data-dir "$id_root")
  rec=$(sl-autopilot-fields "$id_root")
  local ap_stats=""
  [ -z "$rec" ] || ap_stats=$(sl-autopilot-stats "$id_root" 2>/dev/null) || ap_stats=""
  [ -n "$ap_stats" ] || ap_stats="null"
  local ap_config; ap_config=$(sl-autopilot-config "$id_root" "$rec" 2>/dev/null) || ap_config=""
  [ -n "$ap_config" ] || ap_config="null"

  # Repo identity: only when cwd is really inside a git work tree. Outside one
  # these stay empty and become JSON null (`repo` still names the folder).
  local slug="" top="" head="" dirty="" gh_account="" behind="null"
  if [ -n "$active" ]; then top=$(git -C "$active" rev-parse --show-toplevel 2>/dev/null) || top=""
  else top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || top=""; fi
  if [ -n "$top" ]; then
    slug=$(sl-repo-slug "$top")
    head=$(sl-detached-head "$top")
    dirty=$(sl-dirty-count "$top")
    gh_account=$(sl-gh-account "$top")
    behind=$(hud-behind-json "$top" 2>/dev/null) || behind="null"
    [ -n "$behind" ] || behind="null"
  fi

  local session; session=$(sl-session-json "$session_id" 2>/dev/null) || session=""
  [ -n "$session" ] || session="null"
  local anchor_chip; anchor_chip=$(sl-anchor-chip "$session_id" 2>/dev/null) || anchor_chip=""
  local ledger; ledger=$(sl-ledger-json "$session" "$session_id" "$id_root")
  [ -n "$ledger" ] || ledger="null"

  # The queue cell follows the same pointer, tagged with `active_repo` (its name).
  local queue qroot="$id_root"
  queue=$(sl-queue-json "$qroot" "$queue_source" 2>/dev/null) || queue=""
  [ -n "$queue" ] || queue="null"
  if [ -n "$active" ] && [ "$queue" != "null" ]; then
    queue=$(printf '%s' "$queue" | jq -c --arg a "$active_name" '. + {active_repo: $a}' 2>/dev/null) || queue="null"
  fi
  local repo_name ci
  repo_name=$(sl-origin-name "$id_root")
  [ -n "$repo_name" ] || repo_name=$(basename "$id_root")
  ci=$(hud-ci-json "$repo_root" "$ci_cfg" "$ci_ttl" 2>/dev/null) || ci="null"
  [ -n "$ci" ] || ci="null"
  # CI stays with the session's clone (or the `ci.repo` of the config), which is not the clone the other cells describe after
  # `/repo switch`: name the repository it reports.
  if [ "$ci" != "null" ]; then
    local ci_repo
    ci_repo=$(printf '%s' "$ci_cfg" | jq -r 'if type == "object" and (.repo | type) == "string" then .repo | split("/") | last else "" end' 2>/dev/null) || ci_repo=""
    [ -n "$ci_repo" ] || ci_repo=$(sl-origin-name "$repo_root")
    [ -n "$ci_repo" ] || [ -z "$repo_root" ] || ci_repo=$(basename "$repo_root")
    ci=$(printf '%s' "$ci" | jq -c --arg r "$ci_repo" 'if $r == "" then . else . + {repo: $r} end' 2>/dev/null) || ci="null"
  fi

  local nightly
  nightly=$(hud-nightly-json 2>/dev/null) || nightly="null"
  [ -n "$nightly" ] || nightly="null"

  local kpi
  kpi=$(hud-kpi-json "$repo_name" 2>/dev/null) || kpi="null"
  [ -n "$kpi" ] || kpi="null"

  local rca rca_grace
  rca_grace=$(printf '%s' "$input" | jq -r '.rca_grace_minutes | if type == "number" then . else 30 end' 2>/dev/null) || rca_grace=30
  rca=$(hud-rca-json "$rca_grace" 2>/dev/null) || rca="null"
  [ -n "$rca" ] || rca="null"

  local hub
  hub=$(hud-hub-json "$repo_root" 2>/dev/null) || hub="null"
  [ -n "$hub" ] || hub="null"

  local issues="null" issues_repo issues_gh
  issues_repo=$(printf '%s' "$input" | jq -r '.issues.repo // empty | strings' 2>/dev/null) || issues_repo=""
  issues_gh=$(printf '%s' "$input" | jq -r '.issues.gh_config_dir // empty | strings' 2>/dev/null) || issues_gh=""
  if [ -n "$issues_repo" ]; then issues=$(hud-issues-json "$issues_repo" "$issues_gh" 2>/dev/null) || issues="null"; fi
  [ -n "$issues" ] || issues="null"

  local trend="null" show_trend
  show_trend=$(printf '%s' "$input" | jq -r 'if .show_trend == false then 0 else 1 end' 2>/dev/null) || show_trend=1
  if [ "$show_trend" = 1 ]; then trend=$(hud-trend-json "$id_root" "$issues_repo" "$issues_gh" 2>/dev/null) || trend="null"; fi
  [ -n "$trend" ] || trend="null"

  local bus show_bus
  show_bus=$(printf '%s' "$input" | jq -r 'if .show_bus == false then 0 else 1 end' 2>/dev/null) || show_bus=1
  bus=$(hud-bus-json "$(cd "$_HD_DIR/../.." && pwd)" "$show_bus" "$session_id" 2>/dev/null) || bus="null"
  [ -n "$bus" ] || bus="null"

  local local_lane show_local
  show_local=$(printf '%s' "$input" | jq -r 'if .show_local == false then 0 else 1 end' 2>/dev/null) || show_local=1
  local_lane=$(hud-local-json "$show_local" 2>/dev/null) || local_lane="null"
  [ -n "$local_lane" ] || local_lane="null"

  local plugin
  plugin=$(hud-version-json "$(cd "$_HD_DIR/../.." && pwd)" "$show_version" 2>/dev/null) || plugin="null"
  [ -n "$plugin" ] || plugin="null"

  # The newest usage windows of the history logs: the "last round" behind the DAY and WEEK strips, and the row kept at a rollover.
  local rounds_day rounds_week rate_rounds="null"
  rounds_day=$(hud-rate-rounds-read rate-history five_hour 2>/dev/null) || rounds_day=""
  rounds_week=$(hud-rate-rounds-read rate-history-week seven_day 2>/dev/null) || rounds_week=""
  if [ -n "$rounds_day$rounds_week" ]; then
    rate_rounds=$(jq -nc --argjson d "${rounds_day:-[]}" --argjson w "${rounds_week:-[]}" '{five_hour: $d, seven_day: $w}' 2>/dev/null) || rate_rounds="null"
  fi

  # The throttling mode and the per-window runout marker: the one implementation, agent-pairing/scripts/usage-mode.sh (T20261217-416803).
  local usage_mode
  usage_mode=$(bash "$_HD_DIR/../../agent-pairing/scripts/usage-mode.sh" --json --no-write 2>/dev/null) || usage_mode="null"
  # a bare GREEN (its fail-open output) or anything else that is not a JSON object is no data
  jq -e 'type == "object"' <<<"${usage_mode:-null}" >/dev/null 2>&1 || usage_mode="null"

  local last_input_at
  last_input_at=$(sl-last-input-epoch "$LAST_INPUT_STATE_DIR" "$session_id")
  [[ "$last_input_at" =~ ^[0-9]+$ ]] || last_input_at=0

  jq -n -c \
    --arg task_id "$task_id" --arg task_title "$task_title" \
    --arg branch "$branch" --arg worktree "$worktree" --arg cwd "$cwd" --arg slug "$slug" --arg top "$top" \
    --arg head "$head" --arg dirty "$dirty" --arg gh_account "$gh_account" --arg rec "$rec" --argjson apstats "$ap_stats" --argjson apconfig "$ap_config" --argjson ledger "$ledger" --argjson session "$session" --argjson queue "$queue" --argjson chain "$chain" --argjson ci "$ci" --argjson kpi "$kpi" --argjson bus "$bus" --argjson local_lane "$local_lane" --argjson nightly "$nightly" --argjson rca "$rca" --argjson hub "$hub" --argjson issues "$issues" --argjson trend "$trend" --argjson plugin "$plugin" --argjson behind "$behind" --argjson rate_rounds "$rate_rounds" --argjson usage_mode "$usage_mode" --arg repo "$repo_name" --arg active_repo "$active_name" --arg anchor_chip "$anchor_chip" --argjson last_input_at "$last_input_at" '
    ($rec | split("\u001f")) as $f
    | {repo: $repo, task_id: $task_id, task_title: $task_title, chain: $chain, branch: $branch, worktree: $worktree,
       cwd: $cwd, repo_slug: (if $slug == "" then null else $slug end),
       repo_root: (if $top == "" then null else $top end), head: $head,
       dirty: (if $dirty == "" then null else ($dirty | tonumber? // null) end),
       gh_account: (if $gh_account == "" then null else $gh_account end),
       active_repo: (if $active_repo == "" then null else $active_repo end),
       autopilot: (if $rec == "" then null else {
         status: $f[0], prefix: $f[1],
         elapsed_hr: ($f[2] | tonumber), requested_hr: ($f[3] | tonumber),
         stuck: ($f[4] | tonumber), cycle: ($f[5] | tonumber),
         last_outcome: $f[6], last_task: $f[7],
         stuck_reason: $f[8], stop_reason: $f[9], merged: (($f[10] // "0") | tonumber? // 0),
         next_wake_at: (($f[11] // "") | tonumber? // 0),
         busy: (($f[12] // "") == "1"), current_task: ($f[13] // ""), busy_slots: (($f[14] // "") | tonumber? // 0), busy_routine: (($f[15] // "") | tonumber? // 0), stats: $apstats} end),
       ap_config: $apconfig, ledger: $ledger, queue: $queue, ci: $ci, nightly: $nightly, kpi: $kpi, rca: $rca, hub: $hub, issues: $issues, trend: $trend, bus: $bus, plugin: $plugin, behind: $behind, local: $local_lane,
       last_input_at: $last_input_at}
      + (if $session then {session: {label: $session.label, others: $session.others, other_labels: $session.other_labels}} else {} end)
      + (if $anchor_chip != "" then {anchor_chip: $anchor_chip} else {} end)
      + (if $rate_rounds then {rate_rounds: $rate_rounds} else {} end)
      + (if $usage_mode then {usage_mode: $usage_mode} else {} end)'
}

if [[ "${BASH_SOURCE[0]:-}" == "${0:-}" ]]; then
  _hd_out=$(hud-data "$@" 2>/dev/null) || _hd_out=""
  # Never fail the mod's call: empty/failed output becomes an empty object.
  if [ -n "$_hd_out" ]; then printf '%s\n' "$_hd_out"; else printf '{}\n'; fi
  exit 0
fi
