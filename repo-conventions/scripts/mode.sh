#!/usr/bin/env bash
# mode.sh <solo|team> [--repo OWNER/NAME] [--doc PATH] [--skip-ci-check] [--yes] [--remove-protection]
# mode.sh detect [--doc PATH]
#
# Switches a repo between "solo" (direct-to-main, no CI) and "team"
# (feature-branch + PR + CI required) branch policy: rewrites the target
# repo's `## Branch and Merge Policy` section to the canonical wording for
# that mode, and matches GitHub protection on `main` to it.
#
# The mode a doc declares is read from ONE marker line inside that section,
# `<!-- branch-policy: solo -->` or `<!-- branch-policy: team -->`, never
# guessed from the wording (T20261230-383356). `detect` prints
# `solo|team|unknown <doc>` or `none` (no section); `unknown` = no marker (or
# two that disagree): leave protection as it is and ask the owner.
#
# Protection is read (classic and rulesets) before any write, and never
# removed or replaced on a guess:
#   team: classic protection is created only where `main` has none; what is
#         already there is left as it is. Where that asks for no pull request (a
#         force-push block, say) the one requirement is added and read back:
#         team is reported only when a pull request is required.
#   solo: classic protection is deleted only with --remove-protection; a
#         ruleset is never changed, so one that blocks direct pushes stops.
#
# The GitHub API call runs BEFORE the doc rewrite, deliberately: live branch
# protection is the harder side to recover from, so a failed API call must
# never leave the doc claiming a mode reality doesn't match (T20260915-315552).
#
# Exit: 0 done, 1 error, 3 not done, the owner must decide or act (nothing was
# changed), 64 usage.
set -uo pipefail

GH_SH="${GH_SH:-gh}"

usage() {
  echo "usage: mode.sh <solo|team> [--repo OWNER/NAME] [--doc PATH] [--skip-ci-check] [--yes] [--remove-protection]" >&2
  echo "       mode.sh detect [--doc PATH]" >&2
}

MODE="${1:-}"
case "$MODE" in
  solo|team|detect) ;;
  *) usage; exit 64 ;;
esac
shift

REPO=""
DOC=""
SKIP_CI_CHECK=0
YES=0
REMOVE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO="${2:?--repo requires a value}"; shift 2 ;;
    --doc) DOC="${2:?--doc requires a value}"; shift 2 ;;
    --skip-ci-check) SKIP_CI_CHECK=1; shift ;;
    --yes) YES=1; shift ;;
    --remove-protection) REMOVE=1; shift ;;
    *) echo "mode.sh: unknown argument: $1" >&2; usage; exit 64 ;;
  esac
done

# --- resolve the target doc ---------------------------------------------------
if [ -z "$DOC" ]; then
  if [ -f "dev/guidelines.md" ] && grep -q '^## Branch and Merge Policy$' "dev/guidelines.md"; then
    DOC="dev/guidelines.md"
  elif [ -f "CLAUDE.md" ] && grep -q '^## Branch and Merge Policy$' "CLAUDE.md"; then
    DOC="CLAUDE.md"
  elif [ "$MODE" = detect ]; then
    echo none; exit 0
  else
    echo "mode.sh: no '## Branch and Merge Policy' section found in dev/guidelines.md or CLAUDE.md — run /repo conventions sync first" >&2
    exit 1
  fi
elif ! grep -q '^## Branch and Merge Policy$' "$DOC" 2>/dev/null; then
  if [ "$MODE" = detect ]; then echo none; exit 0; fi
  echo "mode.sh: $DOC has no '## Branch and Merge Policy' section" >&2
  exit 1
fi

# --- the declared mode: the marker inside the policy section, nothing else ----
CURRENT="$(tr -d '\r' < "$DOC" | awk '
  /^## / { inside = ($0 == "## Branch and Merge Policy"); next }
  inside && /^<!-- branch-policy: (solo|team) -->[ \t]*$/ { print $3 }' | sort -u)"
case "$CURRENT" in solo|team) ;; *) CURRENT=unknown ;; esac
if [ "$MODE" = detect ]; then echo "$CURRENT $DOC"; exit 0; fi

# --- resolve repo slug (moved earlier than the historical position: the
# live-state check just below, and the normal apply path further down, both
# need it) --------------------------------------------------------------------
if [ -z "$REPO" ]; then
  REPO="$("$GH_SH" repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)"
fi
if [ -z "$REPO" ]; then
  echo "mode.sh: could not determine repo. Pass --repo OWNER/NAME or run from inside a gh-recognized repo." >&2
  exit 1
fi

# --- team: verify CI is plausibly configured before enabling protection -----
function ci_check() {
  if [ "$MODE" = team ] && [ "$SKIP_CI_CHECK" -ne 1 ]; then
    if ! ls .github/workflows/*.yml >/dev/null 2>&1 && ! ls .github/workflows/*.yaml >/dev/null 2>&1; then
      echo "mode.sh: team mode assumes CI is configured — no .github/workflows/*.yml found. Add CI first, or pass --skip-ci-check if CI lives elsewhere." >&2
      exit 1
    fi
  fi
}
# a switch is refused before GitHub is asked anything; a possible no-op after it
[ "$CURRENT" = "$MODE" ] || ci_check

# --- read what protects main, before anything is written -----------------------
# CLASSIC: present|none. Only "Branch not protected" means none: a bare 404 is
# also what a token without admin rights gets, so it is an error, not a fact.
if CLASSIC_OUT=$("$GH_SH" api "repos/$REPO/branches/main/protection" 2>&1); then
  CLASSIC=present
elif grep -qi "branch not protected" <<<"$CLASSIC_OUT"; then
  CLASSIC=none
else
  echo "mode.sh: could not verify live branch-protection state on $REPO: $CLASSIC_OUT" >&2
  exit 1
fi

# `rules/branches/main` returns the EFFECTIVE rules (org rulesets included);
# the classic endpoint says nothing about them (T20260829-362863).
if RULES=$("$GH_SH" api "repos/$REPO/rules/branches/main" 2>/dev/null); then
  RULES_READ=1
else
  RULES_READ=0 RULES=""
fi
function ruleset_has() { grep -Eq "\"type\" *: *\"($1)\"" <<<"$RULES"; }
RULESET_PR=0
ruleset_has pull_request && RULESET_PR=1

# what the classic protection holds, for the owner to see
function classic_summary() {
  printf '%s' "$CLASSIC_OUT" | python3 -c '
import json, sys
p = json.load(sys.stdin)
checks = (p.get("required_status_checks") or {}).get("contexts") or []
rev = p.get("required_pull_request_reviews")
print("required checks: %s; pull request: %s; admins included: %s; push restrictions: %s" % (
    ", ".join(checks) or "none",
    "no" if rev is None else "yes, %s approval(s)" % rev.get("required_approving_review_count", 0),
    "yes" if (p.get("enforce_admins") or {}).get("enabled") else "no",
    "yes" if p.get("restrictions") else "no"))' 2>/dev/null || echo "present (not readable in detail)"
}

# does this protection JSON require a pull request? yes | no | empty when unreadable
function classic_pr() {
  printf '%s' "$1" | jq -r 'if type == "object" then (if .required_pull_request_reviews then "yes" else "no" end) else empty end' 2>/dev/null
}
CLASSIC_PR=no
if [ "$CLASSIC" = present ]; then
  CLASSIC_PR="$(classic_pr "$CLASSIC_OUT")"
  [ -n "$CLASSIC_PR" ] || { echo "mode.sh: the protection of $REPO's main cannot be read. Nothing changed." >&2; exit 1; }
fi

# solo: anything that protects main counts. team: only a required pull request does.
LIVE=solo
if [ "$MODE" = team ]; then
  if [ "$CLASSIC_PR" = yes ] || [ "$RULESET_PR" = 1 ]; then LIVE=team; fi
elif [ "$CLASSIC" = present ] || [ "$RULESET_PR" = 1 ]; then
  LIVE=team
fi

# the doc's marker is only a claim: a no-op needs the live state to agree
if [ "$CURRENT" = "$MODE" ] && [ "$LIVE" = "$MODE" ] && { [ "$MODE" = team ] || [ "$RULES_READ" = 1 ]; }; then
  if [ "$MODE" = team ] || ! ruleset_has 'required_status_checks|merge_queue|update|required_deployments|workflows|code_scanning'; then
    echo "mode.sh: already in $MODE mode ($DOC unchanged, verified live)"
    exit 0
  fi
fi

if [ "$CURRENT" = "$MODE" ]; then ci_check; fi

# --- what has to change on GitHub ----------------------------------------------
# API: none | put | patch (add the pull request requirement) | delete. Nothing
# that protects main is replaced, and nothing is removed unless the owner named it.
API=none
if [ "$MODE" = team ]; then
  if [ "$CLASSIC_PR" = yes ]; then
    echo "mode.sh: $REPO's main already has protection, left as it is ($(classic_summary)); updating $DOC only" >&2
  elif [ "$RULESET_PR" = 1 ]; then
    echo "mode.sh: a ruleset already requires pull requests on $REPO's main — leaving GitHub settings unchanged, updating $DOC only" >&2
  elif [ "$CLASSIC" = present ]; then
    echo "mode.sh: $REPO's main has protection that requires no pull request ($(classic_summary)); adding that requirement, the rest stays" >&2
    API=patch
  else
    API=put
  fi
else
  if [ "$RULES_READ" != 1 ]; then
    echo "mode.sh: the rulesets of $REPO's main cannot be read, so whether direct pushes are blocked is unknown. Nothing changed." >&2
    exit 3
  fi
  if ruleset_has 'pull_request|required_status_checks|merge_queue|update|required_deployments|workflows|code_scanning'; then
    echo "mode.sh: a ruleset blocks direct pushes to $REPO's main, and mode.sh changes no ruleset. Change it in the repository or organization settings first. Nothing changed." >&2
    exit 3
  fi
  if [ "$CLASSIC" = present ]; then
    if [ "$REMOVE" != 1 ]; then
      echo "mode.sh: solo mode means removing the protection of $REPO's main ($(classic_summary)). It is removed only when the owner names that: add --remove-protection. Nothing changed." >&2
      exit 3
    fi
    API=delete
  fi
fi

# --- confirmation before mutating live repo security settings ---------------
if [ "$API" != none ] && [ "$YES" -ne 1 ]; then
  if [ -t 0 ]; then
    read -r -p "This will call GitHub's branch-protection API ($([ "$API" = delete ] && echo disable || echo enable) protection on $REPO's main). Continue? [y/N] " ans
    case "$ans" in
      y|Y|yes|YES) ;;
      *) echo "mode.sh: aborted." >&2; exit 1 ;;
    esac
  else
    echo "mode.sh: refusing to mutate branch protection without --yes (non-interactive)." >&2
    exit 1
  fi
fi

# --- API call FIRST; doc rewrite only after it succeeds ----------------------
if [ "$API" = put ]; then
  # contexts: [] deliberately names no specific required check (see the
  # task's design Alternatives rejected) — job names drift across a repo's
  # CI evolution and a stale contexts list would silently block merges once
  # a job is renamed. This means the branch-protection API call enforces
  # "no direct push" but NOT "CI must pass" as a hard GitHub-side gate; the
  # latter is enforced procedurally by this suite's own /pr address loop,
  # not by branch protection. A repo wanting GitHub-side named-check
  # enforcement can add `contexts` itself via the GitHub UI/API afterward.
  BODY='{
  "required_status_checks": {"strict": true, "contexts": []},
  "enforce_admins": false,
  "required_pull_request_reviews": {"required_approving_review_count": 0},
  "restrictions": null
}'
  if ! OUT=$(printf '%s' "$BODY" | "$GH_SH" api -X PUT "repos/$REPO/branches/main/protection" --input - 2>&1); then
    echo "mode.sh: failed to enable branch protection on $REPO: $OUT" >&2
    exit 1
  fi
elif [ "$API" = patch ]; then
  url="repos/$REPO/branches/main/protection"
  if ! OUT=$(printf '{"required_approving_review_count": 0}' | "$GH_SH" api -X PATCH "$url/required_pull_request_reviews" --input - 2>&1) \
     || [ "$(classic_pr "$("$GH_SH" api "$url" 2>/dev/null)")" != yes ]; then
    echo "mode.sh: $REPO's main still requires no pull request; add the requirement in the repository settings, then run this again. $DOC unchanged. GitHub said: $OUT" >&2
    exit 1
  fi
elif [ "$API" = delete ]; then
  if ! OUT=$("$GH_SH" api -X DELETE "repos/$REPO/branches/main/protection" 2>&1); then
    if ! grep -qi "branch not protected" <<<"$OUT"; then
      echo "mode.sh: failed to disable branch protection on $REPO: $OUT" >&2
      exit 1
    fi
  fi
fi

# --- rewrite the Branch and Merge Policy section -----------------------------
# The API call above already succeeded (live GitHub state has been mutated),
# so a failure HERE must not be silently swallowed — set -uo pipefail alone
# doesn't catch it (no -e, and the script's last statement is an unconditional
# echo), which would otherwise exit 0 while leaving $DOC and reality out of
# sync, exactly the drift state the API-first ordering exists to prevent.
if ! DOC="$DOC" MODE="$MODE" KEEP="$(dirname "${BASH_SOURCE[0]}")/../../_files/keep-copy.sh" python3 - <<'PY'
import os
import subprocess
import sys

doc = os.environ["DOC"]
mode = os.environ["MODE"]

TEAM_BLOCK = """## Branch and Merge Policy

<!-- branch-policy: team -->

The `main` branch is the source of truth. Never push directly to `main`.

1. **Create a feature branch** — all changes go through a feature branch, no exceptions
2. **Branch naming**: `t{task-id}-short-description` for tracked tasks; `fix/`, `feat/`, `docs/` prefixes for untracked work
3. **Open a PR** — clear summary and test plan
4. **CI must pass** — all checks green before merge
5. **Merge method** — rebase and merge, via `gh pr merge --rebase --delete-branch`
6. **Delete the branch after merge**
7. **Approval gate** — a repo with `.github/workflows/pr-approve.yml` gets a real GitHub approval from `merge-bot`: `/pr address` dispatches the workflow (pinned to the reviewed commit) after a clean independent review, then arms `gh pr merge --auto`. Enable `required_approving_review_count: 1` with dismiss-stale-reviews and an **empty bypass list**
"""

SOLO_BLOCK = """## Branch and Merge Policy

<!-- branch-policy: solo -->

This is a solo repo with no CI — direct-to-main, no feature-branch PRs required.

1. **Push directly to `main`** — no feature branch or PR required
2. **Branch naming** (optional, for WIP): `t{task-id}-short-description` for tracked tasks; `fix/`, `feat/`, `docs/` prefixes for untracked work
3. **No CI gate** — there is no automated pipeline to wait on before landing a change
4. **Merge method** — not applicable; commits land directly on `main`
"""

block = TEAM_BLOCK if mode == "team" else SOLO_BLOCK

with open(doc) as f:
    lines = f.read().split("\n")

start = next(i for i, l in enumerate(lines) if l.strip() == "## Branch and Merge Policy")

end = len(lines)
for i in range(start + 1, len(lines)):
    if lines[i].startswith("## "):
        end = i
        break

# Lines of the user's own in the section would be lost: keep the file as it was.
if "\n".join(lines[start:end]).strip() not in (TEAM_BLOCK.strip(), SOLO_BLOCK.strip()):
    copy = subprocess.run(["bash", os.environ["KEEP"], doc], check=True, capture_output=True, text=True).stdout.strip()
    print("mode.sh: the section was not as mode.sh writes it; the old file is kept as %s" % copy, file=sys.stderr)

new_lines = lines[:start] + block.rstrip("\n").split("\n") + [""] + lines[end:]

with open(doc, "w") as f:
    f.write("\n".join(new_lines))
PY
then
  echo "mode.sh: FATAL — rewriting $DOC failed after the GitHub step (protection change: $API). $DOC and live protection may now be OUT OF SYNC — fix $DOC by hand or re-run mode.sh." >&2
  exit 1
fi

case "$API" in
  put) done_text=enabled ;;
  patch) done_text="now requires a pull request" ;;
  delete) done_text=removed ;;
  *) done_text="not changed" ;;
esac
echo "mode.sh: switched $DOC to $MODE mode ($REPO's main protection $done_text)"
