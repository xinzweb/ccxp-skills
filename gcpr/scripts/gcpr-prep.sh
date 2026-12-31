#!/usr/bin/env bash
# gcpr-prep.sh — the mechanical prep for /pr land (and its alias, the deprecated land skill): assess the
# tree, lint the changed docs, name the branch, flip a task to Review, check for
# secrets, build the PR body. It never commits, pushes or opens a PR: those stay
# with the skill (via git and gh). Judgment (commit grouping,
# message wording, checklist content) stays with the agent and arrives as input.
#
# Usage:
#   gcpr-prep.sh assess [--base <default branch of origin>]
#       Fetches the base and prints BRANCH=, BASE=, AHEAD= (counted from origin/<base>),
#       then PR=<n> for an open pull request of the branch, or MERGED_PR=<n> (with
#       MERGED_HEAD=<oid> when work is left that it did not take), then STATE=, one of
#         dirty              uncommitted changes (go group + commit, steps 2-4)
#         clean-main         on the base branch, nothing to do
#         clean-no-commits   feature branch, no commits ahead of base or all of them merged
#         ahead-no-pr        commits ahead, no PR: jump to push + create PR
#         ahead-pr:<n>       commits ahead and PR <n> exists: hand off to /pr address
#         unknown            could not decide (gh failure): treat as a stop
#       Exit 0 = there is something to do, 3 = nothing to do, 2 = usage/git
#       problem, 4 = the PR lookup failed.
#   gcpr-prep.sh changed md|tasks|refs
#       Changed, non-deleted paths (renames resolved to the new path): all .md
#       (md), dev/TODO|PARKING .md (tasks), dev/TODO|JOURNAL .md (refs).
#   gcpr-prep.sh lint
#       The step 1.5 bundle (lint-docs, lint_paragraphs, lint_refs --fix) over the
#       changed files. Check-then-continue: always exit 0 once it ran. Prints
#       one LINT line with the counts.
#   gcpr-prep.sh branch-name <feat|fix|docs|chore|refactor|test|ci> <text...>
#   gcpr-prep.sh branch-name --check <name> [--base main]
#       First form prints <type>/<slug>; second validates an explicit name
#       (exit 0 ok, 1 invalid or the base branch itself).
#   gcpr-prep.sh review-flip T<id> [--dry-run]
#       Flip dev/TODO/T<id>-*.md from `status: In Progress` to `Review` (step
#       6.5, before the commit). Exit 0 flipped, 3 nothing to flip (no file, or
#       another status), 2 usage/ambiguous.
#   gcpr-prep.sh prepush --base B [--message-file F]...
#       The one gate before anything is published: secrets-check and
#       sensitivity-check over every commit in B..HEAD (added lines and messages),
#       the branch name and each F (PR title and body). The working tree is not read: a push does
#       not publish it. Prints PREPUSH=clean|blocked. Exit 0 clean, 1 findings,
#       2 a check could not run (also a block).
#   gcpr-prep.sh secrets-check [--base B] [--committed] [--text-file F]...
#       Fails closed on the changed files (and, with --base, on the files and
#       commit messages of B..HEAD; a merge: its own changes). --committed judges
#       only what a push adds: the added lines and messages of those commits, not
#       the working tree, the index or what a file already held. --text-file F is
#       scanned too. Prints BLOCK <path>:<line> <rule> lines (never the matched
#       text) and SECRETS=clean|blocked. Exit 0 clean, 1 blocked, 2 could not run
#       (also a block). Binary files other than known media, symlinks and
#       unreadable files are blocked as unscannable.
#   gcpr-prep.sh sensitivity-check [--base B] [--committed] [--message-file F]... [--text-file F]... [--pii]
#       Customer/partner-name check against a private deny-list (env
#       SENSITIVE_NAMES_DENYLIST_FILE path, or SENSITIVE_NAMES_DENYLIST inline;
#       newline-separated, whole-word, case-insensitive; `term => alias` entries
#       suggest the alias; default file ~/.config/ccxp/sensitive-aliases).
#       --pii also flags e-mail addresses and SSN-shaped numbers; --text-file F
#       scans a whole file (context, ledger, Slack draft). Scans added lines
#       (working tree, and every commit in B..HEAD) and commit messages, plus
#       each --message-file (drafted commit/PR text). Prints HIT <file:line>
#       rows and SENSITIVITY=clean|blocked|skipped, never the term. Exit 0
#       clean or no deny-list configured (fail-soft, warns), 1 hits, 2 could
#       not run (a configured list that cannot be read included). Engine:
#       sensitivity_check.py.
#   gcpr-prep.sh body --summary-file F [--pre F] [--post F] [--task-url U] [--footer TEXT]
#       Prints the PR body skeleton: Summary (+ `Task:` line), Test plan with both
#       ### Pre-merge and ### Post-merge (an empty or absent file becomes N/A).
#       Exit 2 on an empty summary or a non-http(s) task URL.
#
# Env: GCPR_GH overrides the gh command (default: gh).
set -uo pipefail

GP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GP_ROOT="$(cd "$GP_DIR/../.." && pwd)"

_gp_die() { echo "gcpr-prep: $*" >&2; exit 2; }

# _gp_changed_all [--for-scan] — changed paths from the working tree (NUL-safe
# parse of porcelain v1 -z), one per line; renames -> new path. By default any
# entry with a delete on either side is skipped (nothing to lint). --for-scan
# keeps entries whose index side still exists (e.g. staged then deleted in the
# worktree, "AD"), so a staged secret is not missed.
_gp_changed_all() {
  local rec xy path skip_next=0 scan=0
  [ "${1:-}" = "--for-scan" ] && scan=1
  # asked once first: the status of the listing below is lost, and no list reads as no change
  git status --porcelain -z --untracked-files=all >/dev/null || return 1
  while IFS= read -r -d '' rec; do
    if [ "$skip_next" = 1 ]; then skip_next=0; continue; fi
    xy="${rec:0:2}"; path="${rec:3}"
    case "$xy" in *R*|*C*) skip_next=1 ;; esac
    if [ "$scan" = 1 ]; then
      case "$xy" in "D "|" D") continue ;; esac
    else
      case "$xy" in *D*) continue ;; esac
    fi
    printf '%s\n' "$path"
  done < <(git status --porcelain -z --untracked-files=all)
}

# the fetched base first: a local branch of that name may be far behind or hold unpushed work
_gp_resolve_base() {
  local base="$1"
  if git rev-parse --verify -q "refs/remotes/origin/$base" >/dev/null; then printf 'origin/%s' "$base"
  elif git rev-parse --verify -q "refs/heads/$base" >/dev/null; then printf '%s' "$base"
  else return 1; fi
}

_gp_default_base() {
  local d
  d="$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)" || d="origin/main"
  printf '%s' "${d#origin/}"
}

_gp_lookup_failed() { echo "STATE=unknown"; echo "gcpr-prep: PR lookup failed; do not guess, stop and report" >&2; }

# _gp_prs <branch> <ref> : sets PR_OPEN, or MERGED_PR and MERGED_HEAD (the part of the branch a
# merged pull request took). A closed one counts for nothing. 4 when gh cannot say.
_gp_prs() {
  local branch="$1" ref="$2" gh_cmd="${GCPR_GH:-gh}" out num head owner ours
  PR_OPEN="" MERGED_PR="" MERGED_HEAD=""
  # --head matches any fork's branch of the same name too. Ours: a branch of the owner this
  # clone pushes to (in a fork clone the queried repository's own branches are not).
  owner="$(git config --get remote.origin.pushurl || git config --get remote.origin.url)" || owner="" # as written: no insteadOf
  owner="${owner%/}"; owner="${owner%/*}"; owner="${owner##*/}"; owner="${owner##*:}"
  owner="$(printf '%s' "$owner" | tr -cd 'A-Za-z0-9_.-' | tr 'A-Z' 'a-z')"
  if [ -n "$owner" ]; then ours="select((.headRepositoryOwner.login // \"\" | ascii_downcase) == \"$owner\")"
  else ours="select(.isCrossRepository | not)"; fi
  # shellcheck disable=SC2086  # the wrapper may be a multi-word command
  out="$($gh_cmd pr list --head "$branch" --state open --json number,isCrossRepository,headRepositoryOwner --jq ".[] | $ours | .number" 2>/dev/null)" || return 4
  PR_OPEN="${out%%$'\n'*}"
  case "$PR_OPEN" in *[!0-9]*) return 4 ;; esac
  [ -z "$PR_OPEN" ] || return 0
  # shellcheck disable=SC2086
  out="$($gh_cmd pr list --head "$branch" --state merged --json number,headRefOid,isCrossRepository,headRepositoryOwner --jq ".[] | $ours | \"\\(.number) \\(.headRefOid)\"" 2>/dev/null)" || return 4
  while read -r num head <&3; do
    [ -n "$head" ] || continue
    git cat-file -e "$head^{commit}" 2>/dev/null || git fetch -q origin "refs/pull/$num/head" 2>/dev/null || continue
    # merged with a merge commit, or an old pull request of a reused name: the base has it
    if git merge-base --is-ancestor "$head" "$ref" 2>/dev/null; then continue; fi
    if git merge-base --is-ancestor HEAD "$head" 2>/dev/null; then
      MERGED_PR="$num" MERGED_HEAD="$(git rev-parse HEAD)"; return 0
    fi
    if git merge-base --is-ancestor "$head" HEAD 2>/dev/null; then
      MERGED_PR="$num" MERGED_HEAD="$head"; return 0
    fi
  done 3<<<"$out"
  return 0
}

gp_assess() {
  local base=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --base) [ $# -ge 2 ] || _gp_die "--base needs a value"; base="$2"; shift 2 ;;
      *) _gp_die "assess: unknown argument: $1" ;;
    esac
  done
  git rev-parse --git-dir >/dev/null 2>&1 || _gp_die "not a git repository"
  local branch dirty ref ahead
  [ -n "$base" ] || base="$(_gp_default_base)"
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || _gp_die "cannot read HEAD (no commits yet?)"
  [ "$branch" != HEAD ] || _gp_die "detached HEAD: check out a branch first"
  dirty="$(git status --porcelain --untracked-files=all)" || _gp_die "git status failed"
  dirty="$(printf '%s' "$dirty" | grep -c '^' || true)"
  # offline, the last fetched base is what there is; the push step fetches again and stops
  git fetch -q origin "$base" 2>/dev/null || true
  ref="$(_gp_resolve_base "$base")" || _gp_die "base branch '$base' not found (local or origin)"
  ahead="$(git rev-list --count "$ref..HEAD")" || _gp_die "git rev-list failed"
  printf 'BRANCH=%s\nBASE=%s\nAHEAD=%s\n' "$branch" "$base" "$ahead"
  PR_OPEN="" MERGED_PR="" MERGED_HEAD=""
  if [ "$branch" != "$base" ] && { [ "$dirty" -gt 0 ] || [ "$ahead" -gt 0 ]; }; then
    _gp_prs "$branch" "$ref" || { _gp_lookup_failed; return 4; }
    [ -z "$PR_OPEN" ] || printf 'PR=%s\n' "$PR_OPEN"
    [ -z "$MERGED_PR" ] || printf 'MERGED_PR=%s\n' "$MERGED_PR"
  fi
  # everything committed is in the merged pull request: nothing left of it to push
  local all_merged=0
  if [ -n "$MERGED_HEAD" ] && [ "$MERGED_HEAD" = "$(git rev-parse HEAD)" ]; then all_merged=1; fi
  if [ "$dirty" -gt 0 ]; then
    [ -z "$MERGED_HEAD" ] || printf 'MERGED_HEAD=%s\n' "$MERGED_HEAD"
    printf 'DIRTY=%s\nSTATE=dirty\n' "$dirty"; return 0
  fi
  if [ "$branch" = "$base" ] && [ "$ahead" -eq 0 ]; then echo "STATE=clean-main"; return 3; fi
  if [ "$ahead" -eq 0 ] || [ "$all_merged" = 1 ]; then echo "STATE=clean-no-commits"; return 3; fi
  [ -z "$MERGED_HEAD" ] || printf 'MERGED_HEAD=%s\n' "$MERGED_HEAD"
  if [ -n "$PR_OPEN" ]; then echo "STATE=ahead-pr:$PR_OPEN"
  else echo "STATE=ahead-no-pr"; fi
  return 0
}

gp_changed() {
  [ $# -eq 1 ] || _gp_die "changed: need md|tasks|refs"
  git rev-parse --git-dir >/dev/null 2>&1 || _gp_die "not a git repository"
  local re all
  case "$1" in
    md)    re='\.md$' ;;
    tasks) re='^dev/(TODO|PARKING)/.*\.md$' ;;
    refs)  re='^dev/(TODO|JOURNAL)/.*\.md$' ;;
    *) _gp_die "changed: unknown kind: $1" ;;
  esac
  all="$(_gp_changed_all)" || _gp_die "git status failed"
  grep -E "$re" <<<"$all" || true
}

gp_lint() {
  local md tasks refs n_md=0 n_t=0 n_r=0 f
  local -a a
  md="$(gp_changed md)" && tasks="$(gp_changed tasks)" && refs="$(gp_changed refs)" || exit 2
  if [ -n "$md" ]; then
    a=(); while IFS= read -r f; do a+=("$f"); done <<<"$md"; n_md=${#a[@]}
    bash "$GP_ROOT/_docs/lint-docs.sh" "${a[@]}" \
      || echo "::warning::lint-docs: markdown issues remain; CI Markdown Lint will gate" >&2
  fi
  if [ -n "$tasks" ]; then
    a=(); while IFS= read -r f; do a+=("$f"); done <<<"$tasks"; n_t=${#a[@]}
    python3 "$GP_ROOT/repo-conventions/scripts/lint_paragraphs.py" --changed "${a[@]}" || true
  fi
  if [ -n "$refs" ]; then
    a=(); while IFS= read -r f; do a+=("$f"); done <<<"$refs"; n_r=${#a[@]}
    python3 "$GP_ROOT/repo-conventions/scripts/lint_refs.py" --fix --changed "${a[@]}" || true
  fi
  printf 'LINT md=%s tasks=%s refs=%s\n' "$n_md" "$n_t" "$n_r"
}

gp_branch_name() {
  if [ "${1:-}" = "--check" ]; then
    [ $# -ge 2 ] || _gp_die "branch-name --check needs a name"
    local name="$2" base=main
    shift 2
    while [ $# -gt 0 ]; do
      case "$1" in
        --base) [ $# -ge 2 ] || _gp_die "--base needs a value"; base="$2"; shift 2 ;;
        *) _gp_die "branch-name: unknown argument: $1" ;;
      esac
    done
    [ "$name" != "$base" ] && [ "$name" != main ] && [ "$name" != master ] || return 1
    git check-ref-format --branch "$name" >/dev/null 2>&1 || return 1
    case "$name" in -*) return 1 ;; esac
    return 0
  fi
  [ $# -ge 2 ] || _gp_die "branch-name: need <type> <text...>"
  local type="$1" slug; shift
  case "$type" in feat|fix|docs|chore|refactor|test|ci) ;; *) _gp_die "branch-name: unknown type: $type" ;; esac
  slug="$(printf '%s' "$*" | tr '[:upper:]' '[:lower:]' | LC_ALL=C sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-40 | sed -E 's/-+$//')"
  [ -n "$slug" ] || _gp_die "branch-name: text has no usable characters"
  printf '%s/%s\n' "$type" "$slug"
}

gp_review_flip() {
  local id="" dry=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) dry=1; shift ;;
      T[0-9]*-[0-9]*) id="$1"; shift ;;
      *) _gp_die "review-flip: unknown argument: $1" ;;
    esac
  done
  printf '%s' "$id" | grep -qE '^T[0-9]{8}-[0-9]{6}$' || _gp_die "review-flip: need a task id like T20000101-000001"
  local -a files=()
  local f
  for f in dev/TODO/"$id"-*.md; do [ -f "$f" ] && files+=("$f"); done
  [ "${#files[@]}" -le 1 ] || _gp_die "review-flip: ambiguous, ${#files[@]} files match $id"
  [ "${#files[@]}" -eq 1 ] || { echo "NOOP no-task-file"; return 3; }
  f="${files[0]}"
  local cur
  cur="$(awk '{l=$0; sub(/\r$/,"",l)} NR==1 && l!="---"{exit} NR>1 && l=="---"{exit} /^status:/{sub(/^status:[ \t]*/,""); sub(/[ \t\r]+$/,""); gsub(/^["\x27]|["\x27]$/,""); print; exit}' "$f")"
  if [ "$cur" != "In Progress" ]; then echo "NOOP status=${cur:-none}"; return 3; fi
  if [ "$dry" = 1 ]; then echo "WOULD-FLIP $f"; return 0; fi
  local tmp="$f.gcpr-tmp.$$"
  awk 'BEGIN{fm=0;done=0}
       {l=$0; sub(/\r$/,"",l)}
       NR==1 && l=="---"{fm=1; print; next}
       fm==1 && l=="---"{fm=2}
       fm==1 && !done && /^status:[ \t]*["\x27]?In Progress["\x27]?[ \t\r]*$/{cr=($0 ~ /\r$/) ? "\r" : ""; print "status: Review" cr; done=1; next}
       {print}' "$f" > "$tmp" && cat "$tmp" > "$f"
  local rc=$?
  rm -f "$tmp" 2>/dev/null || true
  [ "$rc" -eq 0 ] || _gp_die "review-flip: could not rewrite $f"
  echo "FLIPPED $f"
}

# --- secrets-check ---------------------------------------------------------

_gp_name_rule() {
  local base; base="$(basename "$1" | tr '[:upper:]' '[:lower:]')"
  case "/$1" in */.docker/config.json) echo "credential-file"; return 0 ;; esac
  case "$base" in
    .env.tpl|.env.example|.env.sample|.env.template|.env.dist) return 1 ;;
    secret.md|secrets.md|credentials.md) return 1 ;; # a page about secrets; its lines are still read
    .env|.env.*) echo "env-file" ;;
    *.pem|*.key|*.p12|*.pfx|*.jks|*.keystore|*.kdbx|*.tfstate|*.tfstate.*) echo "key-or-state-file" ;;
    id_rsa|id_dsa|id_ecdsa|id_ed25519) echo "ssh-private-key" ;;
    .netrc|.pgpass|.htpasswd|.npmrc|.pypirc|.git-credentials|.dockercfg) echo "credential-file" ;;
    credentials|credentials.*|secret.*|secrets.*|service-account*.json) echo "credential-file" ;;
    *) return 1 ;;
  esac
}

_gp_source_ext() {
  case "$1" in
    *.py|*.sh|*.bats|*.go|*.ts|*.tsx|*.js|*.jsx|*.mjs|*.cjs|*.rs|*.rb|*.java|*.kt|*.swift|*.php|*.cs|*.c|*.cpp|*.h|*.tf) return 0 ;;
  esac
  return 1
}

_gp_media_ext() {
  case "$(basename "$1" | tr '[:upper:]' '[:lower:]')" in
    *.png|*.jpg|*.jpeg|*.gif|*.webp|*.ico|*.pdf|*.woff|*.woff2|*.ttf|*.otf|*.mp4|*.mov) return 0 ;;
  esac
  return 1
}

# Content rules: "<rule><TAB><ERE>". The assigned-secret rule is post-filtered.
_GP_RULES=(
  $'private-key\t-----BEGIN [A-Z ]*PRIVATE KEY( BLOCK)?-----'
  $'github-token\t(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})'
  $'gitlab-token\tglpat-[A-Za-z0-9_-]{20,}'
  $'aws-access-key\t(AKIA|ASIA)[0-9A-Z]{16}'
  $'slack-token\txox[abprs]-[A-Za-z0-9-]{10,}'
  $'slack-webhook\thooks\\.slack\\.com/services/T[A-Z0-9]+/B[A-Z0-9]+/[A-Za-z0-9]+'
  $'api-key\t(^|[^A-Za-z0-9_-])sk-[A-Za-z0-9_-]{20,}'
  $'bearer-token\t[Bb]earer[[:space:]]+[A-Za-z0-9._~+/=-]{20,}'
  $'google-api-key\tAIza[0-9A-Za-z_-]{35}'
  $'jwt\teyJ[A-Za-z0-9_-]{10,}\\.eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}'
  $'url-credentials\t[a-zA-Z][a-zA-Z0-9+.-]*://[^/[:space:]:@]+:[^/[:space:]@$<{]{4,}@'
)
_GP_ASSIGNED='(pass(word)?|passwd|secret|token|api[_-]?key|private[_-]?key|auth)[A-Za-z0-9_]*["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"']?[A-Za-z0-9/+=_.-]{20,}'
# short passwords: 8+ chars that are not a placeholder/identifier (must hold a digit or symbol)
_GP_PASSWORD='(pass(word)?|passwd|pwd)[A-Za-z0-9_]*["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"']?[^[:space:]"'"'"'$<{(]{8,}'

_GP_HITS=0
_GP_OUT=""
_GP_MAP="" # with the label @added: line N of the text read is line N of this "<path> TAB <line>" file
_GP_AT=""
_gp_hit() {
  local label="$1" row
  if [[ "$label" == @added:* ]]; then
    row="$(sed -n "${label#@added:}p" "$_GP_MAP")"
    label="${row%$'\t'*} $_GP_AT:${row##*$'\t'}"
  fi
  printf 'BLOCK %s %s\n' "$label" "$2"; _GP_HITS=$((_GP_HITS + 1))
}

# _gp_grep <label> <rule> <grep-flags> <ERE> <file>: sets _GP_OUT to "line:match"
# rows (no subshell, so hits count); a grep error (exit > 1) is a hit, never silently "no match".
_gp_grep() {
  local label="$1" rule="$2" flags="$3" re="$4" file="$5" rc
  _GP_OUT="$(LC_ALL=C grep "$flags" -- "$re" "$file" 2>/dev/null)"; rc=$?
  if [ "$rc" -gt 1 ]; then _GP_OUT=""; _gp_hit "$label" "unscannable-grep-error:$rule"; fi
}

# _gp_scan_file <file-to-read> <label>
_gp_scan_file() {
  local file="$1" label="$2" entry rule re ln frag val
  local -x LC_ALL=C # bytes, not characters: a tool that stops at a byte that is no UTF-8 reads as no match
  if [ -L "$file" ]; then _gp_hit "$label" "unscannable-symlink"; return; fi
  [ -r "$file" ] || { _gp_hit "$label" "unscannable-unreadable"; return; }
  if [ -s "$file" ] && ! LC_ALL=C grep -Iq '' "$file" 2>/dev/null; then
    _gp_media_ext "${label%% (*}" || _gp_hit "$label" "unscannable-binary"
    return
  fi
  for entry in "${_GP_RULES[@]}"; do
    rule="${entry%%$'\t'*}"; re="${entry#*$'\t'}"
    _gp_grep "$label" "$rule" -nE "$re" "$file"
    while IFS= read -r ln; do
      [ -n "$ln" ] && _gp_hit "$label:${ln%%:*}" "$rule"
    done <<<"$_GP_OUT"
  done
  # assigned secrets: the long rule needs a digit in the value; the password rule
  # needs a digit or a symbol (plain identifiers and prose do not block)
  for entry in "assigned-secret"$'\t'"$_GP_ASSIGNED"$'\t''[0-9]' "assigned-password"$'\t'"$_GP_PASSWORD"$'\t''[0-9!@#%^&*+=?]'; do
    rule="${entry%%$'\t'*}"; re="${entry#*$'\t'}"; frag="${re#*$'\t'}"; re="${re%%$'\t'*}"
    _gp_grep "$label" "$rule" -noiE "$re" "$file"
    while IFS=: read -r ln val; do
      [ -n "$ln" ] || continue
      val="$(printf '%s' "$val" | sed -E 's/^[^:=]*[:=][[:space:]]*["'"'"']?//')"
      if printf '%s' "$val" | grep -q "$frag"; then _gp_hit "$label:$ln" "$rule"; fi
    done <<<"$_GP_OUT"
  done
}

# _gp_scan_added <commit> <tmp>: the lines this commit adds (a merge: its own changes), each at
# its line number. 1 when they could not be read.
_gp_scan_added() {
  local c="$1" tmp="$2" merges=remerge
  local -x LC_ALL=C # bytes: BSD tr and awk stop at a byte that is no UTF-8
  local -a opts=(-U0 --inter-hunk-context=0 -M --text --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/)
  git log -0 --diff-merges=remerge >/dev/null 2>&1 || merges=first-parent # remerge needs git 2.36
  local -x GIT_CONFIG_PARAMETERS="'core.quotepath=false'"
  local -a read=(git log -1 -p "--diff-merges=$merges" --format= "${opts[@]}" "$c")
  # an octopus merge has no remerge diff: compare it with its first parent
  if git rev-parse -q --verify "$c^3" >/dev/null 2>&1; then read=(git diff "${opts[@]}" "$c^1" "$c"); fi
  local map
  map="$(mktemp 2>/dev/null)" || return 1
  # one pass over all the commit adds: the text to read, and beside it where each line came from
  if ! (set -o pipefail; "${read[@]}" | tr -d '\000' |
    (. "$GP_DIR/../../secrets-check/scripts/secrets-check.sh" && secrets-check-rows "") |
    map="$map" awk -F '\t' 'NF {
        printf "%s\t%s\n", $1, $2 > ENVIRON["map"]
        sub(/^[^\t]*\t[^\t]*\t[^\t]*\t/, ""); print
      }' >"$tmp"); then rm -f "$map"; return 1; fi
  _GP_MAP="$map"; _GP_AT="(${c:0:8})"
  _gp_scan_file "$tmp" "@added"
  rm -f "$map"
}

gp_secrets_check() {
  local base="" committed=0
  local -a texts=()
  _GP_HITS=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --base) [ $# -ge 2 ] || _gp_die "--base needs a value"; base="$2"; shift 2 ;;
      --committed) committed=1; shift ;;
      --text-file) [ $# -ge 2 ] || _gp_die "--text-file needs a value"; texts+=("$2"); shift 2 ;;
      *) _gp_die "secrets-check: unknown argument: $1" ;;
    esac
  done
  [ "$committed" = 0 ] || [ -n "$base" ] || _gp_die "secrets-check: --committed needs --base"
  if ! git rev-parse --git-dir >/dev/null 2>&1; then
    echo "SECRETS=blocked reason=not-a-git-repo"; return 2
  fi
  local -a paths=()
  local p rule ref n=0 tmp c blob seenblob=$'\n'
  # a list git could not make is not an empty list: nothing would be scanned and it would read clean
  local changed="" revs=""
  if [ "$committed" = 0 ]; then
    changed="$(_gp_changed_all --for-scan)" || { echo "SECRETS=blocked reason=git-status-failed"; return 2; }
  fi
  while IFS= read -r p; do [ -n "$p" ] && paths+=("$p"); done <<<"$changed"
  local -a commits=()
  if [ -n "$base" ]; then
    ref="$(_gp_resolve_base "$base")" || { echo "SECRETS=blocked reason=base-not-found"; return 2; }
    revs="$(git rev-list "$ref..HEAD")" || { echo "SECRETS=blocked reason=git-rev-list-failed"; return 2; }
    while IFS= read -r c; do [ -n "$c" ] && commits+=("$c"); done <<<"$revs"
  fi
  tmp="$(mktemp 2>/dev/null)" || { echo "SECRETS=blocked reason=no-tempfile"; return 2; }
  # every path any commit on the branch touched, so add-then-remove is still seen.
  # --cc: a merge lists what it changed itself, not what it brought in from the other side.
  for c in ${commits[@]+"${commits[@]}"}; do
    git diff-tree --no-commit-id --name-only -r --cc -z --diff-filter=ACMRT "$c" >"$tmp" \
      || { echo "SECRETS=blocked reason=git-diff-tree-failed"; rm -f "$tmp"; return 2; }
    local -a mine=()
    while IFS= read -r -d '' p; do paths+=("$p"); mine+=("$p"); done <"$tmp"
    if [ "$committed" = 1 ]; then
      _gp_scan_added "$c" "$tmp" || { echo "SECRETS=blocked reason=git-diff-failed"; rm -f "$tmp"; return 2; }
      # a binary file has no lines to read
      for p in ${mine[@]+"${mine[@]}"}; do
        _gp_media_ext "$p" && continue
        git show "$c:$p" >"$tmp" 2>/dev/null || { _gp_hit "$p (${c:0:8})" "unscannable-unreadable"; continue; }
        if [ -s "$tmp" ] && ! LC_ALL=C grep -Iq '' "$tmp" 2>/dev/null; then _gp_hit "$p (${c:0:8})" "unscannable-binary"; fi
      done
    fi
    # a commit message is published with the commit
    git log -1 --format=%B "$c" >"$tmp" \
      || { echo "SECRETS=blocked reason=git-log-failed"; rm -f "$tmp"; return 2; }
    _gp_scan_file "$tmp" "commit ${c:0:8} message"
  done
  for p in ${texts[@]+"${texts[@]}"}; do
    [ -f "$p" ] && [ -r "$p" ] || { echo "SECRETS=blocked reason=text-file-unreadable"; rm -f "$tmp"; return 2; }
    _gp_scan_file "$p" "$p"
  done
  local seen=$'\n'
  for p in ${paths[@]+"${paths[@]}"}; do
    case "$seen" in *$'\n'"$p"$'\n'*) continue ;; esac
    seen+="$p"$'\n'
    n=$((n + 1))
    if rule="$(_gp_name_rule "$p")"; then
      # source code called secrets.* that the base holds is judged by its lines; a data file by its name too
      if [ "$committed" = 0 ] || [ "$rule" != credential-file ] || ! _gp_source_ext "$p" \
        || ! git cat-file -e "$ref:$p" 2>/dev/null; then
        _gp_hit "$p" "$rule"
      fi
    fi
    [ "$committed" = 0 ] || continue # its added lines were read commit by commit above
    if [ -e "$p" ] || [ -L "$p" ]; then
      _gp_scan_file "$p" "$p"
    fi
    # staged and committed versions can differ from the working tree
    if git cat-file -e ":$p" 2>/dev/null; then
      if git show ":$p" > "$tmp" 2>/dev/null; then _gp_scan_file "$tmp" "$p (index)"
      else _gp_hit "$p (index)" "unscannable-unreadable"; fi
    fi
    for c in ${commits[@]+"${commits[@]}"}; do
      blob="$(git rev-parse -q --verify "$c:$p" 2>/dev/null)" || continue
      case "$seenblob" in *$'\n'"$blob"$'\n'*) continue ;; esac
      seenblob+="$blob"$'\n'
      if git show "$c:$p" > "$tmp" 2>/dev/null; then _gp_scan_file "$tmp" "$p (${c:0:8})"
      else _gp_hit "$p (${c:0:8})" "unscannable-unreadable"; fi
    done
  done
  rm -f "$tmp" 2>/dev/null || true
  if [ "$_GP_HITS" -gt 0 ]; then
    printf 'SECRETS=blocked count=%s files=%s\n' "$_GP_HITS" "$n"
    echo "gcpr-prep: do not stage the blocked paths; fix or leave them out, then re-run" >&2
    return 1
  fi
  printf 'SECRETS=clean files=%s\n' "$n"
}

# --- sensitivity-check -----------------------------------------------------

gp_sensitivity_check() {
  local base="" ref=""
  local -a args=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --base) [ $# -ge 2 ] || _gp_die "--base needs a value"; base="$2"; shift 2 ;;
      --committed) args+=(--committed); shift ;;
      --message-file) [ $# -ge 2 ] || _gp_die "--message-file needs a value"; args+=(--message-file "$2"); shift 2 ;;
      --text-file) [ $# -ge 2 ] || _gp_die "--text-file needs a value"; args+=(--text-file "$2"); shift 2 ;;
      --pii) args+=(--pii); shift ;;
      *) _gp_die "sensitivity-check: unknown argument: $1" ;;
    esac
  done
  git rev-parse --git-dir >/dev/null 2>&1 || { echo "SENSITIVITY=blocked reason=not-a-git-repo"; return 2; }
  if [ -n "$base" ]; then
    ref="$(_gp_resolve_base "$base")" || { echo "SENSITIVITY=blocked reason=base-not-found"; return 2; }
    args+=(--base-ref "$ref")
  fi
  command -v python3 >/dev/null 2>&1 || { echo "SENSITIVITY=blocked reason=no-python3"; return 2; }
  python3 "$GP_DIR/sensitivity_check.py" ${args[@]+"${args[@]}"}
}

# --- prepush ---------------------------------------------------------------

# Both checks always run, so one pass shows everything to fix; the worse result counts.
gp_prepush() {
  local base="" rc=0 one=0
  local -a secrets=() names=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --base) [ $# -ge 2 ] || _gp_die "--base needs a value"; base="$2"; shift 2 ;;
      --message-file)
        [ $# -ge 2 ] || _gp_die "--message-file needs a value"
        secrets+=(--text-file "$2"); names+=(--message-file "$2"); shift 2 ;;
      *) _gp_die "prepush: unknown argument: $1" ;;
    esac
  done
  [ -n "$base" ] || base="$(_gp_default_base)"
  # the branch name is published as well
  local branch
  branch="$(mktemp "${TMPDIR:-/tmp}/branch-name.XXXXXX" 2>/dev/null)" \
    && git rev-parse --abbrev-ref HEAD >"$branch" 2>/dev/null \
    || { echo "PREPUSH=blocked"; echo "gcpr-prep: the branch name could not be read: do not push" >&2; return 2; }
  secrets+=(--text-file "$branch"); names+=(--text-file "$branch")
  gp_secrets_check --base "$base" --committed ${secrets[@]+"${secrets[@]}"} || rc=$?
  gp_sensitivity_check --base "$base" --committed ${names[@]+"${names[@]}"} || one=$?
  rm -f "$branch"
  [ "$one" -le "$rc" ] || rc=$one
  if [ "$rc" = 0 ]; then echo "PREPUSH=clean"; return 0; fi
  echo "PREPUSH=blocked"
  echo "gcpr-prep: do not push and do not open the PR; fix the finding, then run prepush again" >&2
  return "$rc"
}

# --- body ------------------------------------------------------------------

_gp_section() {  # <file> -> its content, or N/A when absent or blank
  if [ -n "${1:-}" ] && [ -f "$1" ] && grep -q '[^[:space:]]' "$1"; then
    sed -e :a -e '/^[[:space:]]*$/{$d;N;ba' -e '}' "$1"
  else
    echo "N/A"
  fi
}

gp_body() {
  local summary="" pre="" post="" task="" footer="Generated with [Claude Code](https://claude.com/claude-code)"
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || _gp_die "body: $1 needs a value"
    case "$1" in
      --summary-file) summary="$2" ;;
      --pre) pre="$2" ;;
      --post) post="$2" ;;
      --task-url) task="$2" ;;
      --footer) footer="$2" ;;
      *) _gp_die "body: unknown argument: $1" ;;
    esac
    shift 2
  done
  if ! { [ -f "$summary" ] && grep -q '[^[:space:]]' "$summary"; }; then
    _gp_die "body: --summary-file is required and must not be empty"
  fi
  if [ -n "$task" ]; then
    case "$task" in http://*|https://*) ;; *) _gp_die "body: --task-url must be an http(s) URL" ;; esac
    case "$task" in *[[:space:]]*) _gp_die "body: --task-url must not contain whitespace" ;; esac
  fi
  printf '## Summary\n'
  if [ -n "$task" ]; then printf 'Task: %s\n\n' "$task"; fi
  _gp_section "$summary"
  printf '\n## Test plan\n\n### Pre-merge\n'
  _gp_section "$pre"
  printf '\n### Post-merge\n'
  _gp_section "$post"
  printf '\n%s\n' "$footer"
}

main() {
  local verb="${1:-}"
  [ $# -gt 0 ] && shift
  # paths from git are repo-root-relative; run every verb from the root so a
  # subdirectory cwd cannot make file checks miss (or misplace) anything
  local top
  if top="$(git rev-parse --show-toplevel 2>/dev/null)"; then cd "$top" || _gp_die "cannot enter $top"; fi
  case "$verb" in
    assess) gp_assess "$@" ;;
    changed) gp_changed "$@" ;;
    lint) gp_lint "$@" ;;
    branch-name) gp_branch_name "$@" ;;
    review-flip) gp_review_flip "$@" ;;
    secrets-check) gp_secrets_check "$@" ;;
    sensitivity-check) gp_sensitivity_check "$@" ;;
    prepush) gp_prepush "$@" ;;
    body) gp_body "$@" ;;
    *) _gp_die "usage: gcpr-prep.sh assess|changed|lint|branch-name|review-flip|secrets-check|sensitivity-check|prepush|body (see the header)" ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then main "$@"; fi
