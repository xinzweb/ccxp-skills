#!/usr/bin/env bash
# _gh/git.sh — git wrapper that authenticates as the gh account with access
# to the current repo, for git operations that need GitHub auth over HTTPS
# (push, most commonly).
#
# Usage (drop-in for `git`):
#   bash git.sh push -u origin <branch>
#   bash git.sh fetch origin
#
# Why a separate wrapper from gh.sh: `git push` isn't a `gh` subcommand, but
# on a repo whose `credential.helper` routes through `gh auth git-credential`
# (the default `gh auth setup-git` leaves, and what this wrapper's own
# `_git_wire_credentials()` wires per-repo, self-contained, on every call —
# T20260925-219021), that credential helper honors a process-scoped
# `GH_TOKEN` override exactly like the `gh` CLI itself does — so the same
# account-picking machinery applies. This retires the ad-hoc pattern of
# manually running `GH_TOKEN="$(gh auth token --user <name>)" git push ...`
# with a hardcoded account name; this wrapper auto-detects the right account
# the same way gh.sh does (T20260911-140914).
#
# Alias-host origins (T20261211-329948). An origin such as
# `git@github-<alias>:owner/repo` names an SSH host alias whose key is the
# owner's deliberate account choice. Decision: the wrapper runs for these
# clones (the PATH shim routes them) but only as a best-effort token
# provider: it picks an account for the slug and exports GH_TOKEN, and never
# rewrites the remote or wires a credential helper, so git keeps going over
# the alias key. If no gh account can see the repo it execs plain git
# instead of failing (the alias key may be a deploy key unrelated to any
# gh account). For github.com origins nothing changes: HTTPS rewrite plus
# credential helper, as above.
#
# Global options (T20261211-329948): `git -C dir push`, `git -c k=v push`,
# `--git-dir`, `--work-tree` select the repo, so the slug lookup and the
# credential wiring run with those same options (via _GH_GIT_PRE), not
# against $PWD. All original arguments are still passed to git unchanged.
#
# Shares its account-picking logic with gh.sh by sourcing it — gh.sh's own
# `main()` is BASH_SOURCE-guarded, so sourcing it is side-effect-free (see
# its own header comment).

set -uo pipefail

_gh_git_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./gh.sh
source "$_gh_git_dir/gh.sh"

_git_wire_credentials() {
  # Repo-LOCAL only (`git config --local`, i.e. this repo's `.git/config`)
  # — never touches `~/.gitconfig` or any global/system config, and never
  # touches the SSH agent or `~/.ssh/config`. Idempotent: unset-all before
  # add, so re-running on every git.sh invocation (the normal case) doesn't
  # pile up duplicate entries. Ported verbatim from the retired
  # `_gh/auto-switch.sh`'s `_auto_switch_wire_git_credentials()`
  # (T20260925-219021) — this used to run once per SessionStart hook, only
  # after confirming some account could reach the repo; now it runs on
  # every main_git() call instead (no hook needed), still gated the same
  # way — called only once `_gh_pick_account` below has confirmed an
  # account can actually see this repo. Wiring credentials when NO account
  # has access would only make things worse (e.g. silently breaking a
  # repo that was authenticating over SSH via a deploy key unrelated to
  # any `gh auth` account, by force-rewriting it to HTTPS) with no
  # compensating benefit, since the push/pull is going to fail either way
  # — this mirrors `_auto_switch_run()`'s own "no account can see the
  # repo: git config left untouched" behavior exactly.
  #
  # credential.helper: reset the inherited helper chain for this repo
  # (empty string is git's documented way to clear it, gitcredentials(1))
  # then point it at `gh auth git-credential`, which authenticates as
  # whichever account this wrapper picks below.
  #
  # url.<...>.insteadOf: rewrite SSH-style GitHub remotes to HTTPS at the
  # transport level so `credential.helper` actually gets consulted — a
  # credential helper is never invoked for SSH transport, only HTTP(S).
  local g=(git ${_GH_GIT_PRE[@]+"${_GH_GIT_PRE[@]}"})
  "${g[@]}" config --local --unset-all credential.helper 2>/dev/null
  "${g[@]}" config --local --add credential.helper '' 2>/dev/null
  "${g[@]}" config --local --add credential.helper '!gh auth git-credential' 2>/dev/null
  "${g[@]}" config --local --unset-all 'url.https://github.com/.insteadOf' 2>/dev/null
  "${g[@]}" config --local --add 'url.https://github.com/.insteadOf' 'git@github.com:' 2>/dev/null
  "${g[@]}" config --local --add 'url.https://github.com/.insteadOf' 'ssh://git@github.com/' 2>/dev/null
  return 0
}

# Fill _GH_GIT_PRE from the leading git global options of "$@" (stops at the
# first non-option word, i.e. the subcommand). Only repo-selecting options
# are kept; other flags (-p, --no-pager, ...) are skipped.
_git_parse_global_opts() {
  _GH_GIT_PRE=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -C|-c|--git-dir|--work-tree|--namespace|--config-env|--super-prefix)
        [[ $# -ge 2 ]] || return 0
        case "$1" in -C|-c|--git-dir|--work-tree) _GH_GIT_PRE+=("$1" "$2") ;; esac
        shift 2 ;;
      --git-dir=*|--work-tree=*) _GH_GIT_PRE+=("$1"); shift ;;
      -*) shift ;;
      *) return 0 ;;
    esac
  done
}

# 0 if the origin URL's host is not github.com (an SSH host alias).
_git_origin_is_alias() {
  local url host
  url="$(git ${_GH_GIT_PRE[@]+"${_GH_GIT_PRE[@]}"} remote get-url origin 2>/dev/null)" || return 1
  host="$(printf '%s' "$url" | sed -E -e 's|^[a-z+]+://([^@/]+@)?||' -e 's|^[^/:@]+@||' -e 's|[:/].*$||')"
  [[ -n "$host" && "$host" != "github.com" ]]
}

main_git() {
  _gh_go_shim git "$@"
  local slug user tok alias=0
  _git_parse_global_opts "$@"
  _git_origin_is_alias && alias=1
  slug="$(_gh_repo_slug)" || _gh_die "no github 'origin' remote in $PWD"
  [[ -n "$slug" && "$slug" == */* ]] || _gh_die "could not parse owner/repo from origin URL"
  if [[ $alias -eq 1 ]]; then
    # Alias host: best-effort token only, remote and config untouched.
    if user="$(_gh_pick_account "$slug")" && tok="$(_gh_token_for "$user")" && [[ -n "$tok" ]]; then
      GH_TOKEN="$tok" exec git "$@"
    fi
    exec git "$@"
  fi
  user="$(_gh_pick_account "$slug")" \
    || _gh_die "no authenticated gh account has access to $slug (try: gh auth login)"
  _git_wire_credentials
  tok="$(_gh_token_for "$user")" || _gh_die "could not read token for account $user"
  GH_TOKEN="$tok" exec git "$@"
}

# Run only if executed directly (not sourced) — same convention as gh.sh.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main_git "$@"
fi
