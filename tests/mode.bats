#!/usr/bin/env bats
# Tests for repo-conventions/scripts/mode.sh — switches a repo's Branch and
# Merge Policy section between solo/team wording and applies the matching
# GitHub branch-protection API state (DELETE for solo, PUT for team).
#
# GH_SH is stubbed to a fake script that records every invocation's args (and
# stdin, for the PUT body) to a file, so tests never call real GitHub.

load test_helper
setup() {
  MODE_SH="$REPO_ROOT/repo-conventions/scripts/mode.sh"
  WORK="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$WORK/dev"
  CALLS="$BATS_TEST_TMPDIR/gh_calls.log"
  GH_STUB="$BATS_TEST_TMPDIR/gh_stub.sh"
  cd "$WORK"
}

# Default stub: records "ARGS: ..." (+ the body of a write) per invocation and
# answers as GitHub does. The live state of main is chosen per test:
# LIVE_CLASSIC=none (default)|protected|forbidden, LIVE_RULES=<json>|forbidden.
mk_gh_stub() {
  cat > "$GH_STUB" <<STUB
#!/usr/bin/env bash
echo "ARGS: \$*" >> "$CALLS"
if [[ "\$*" == *"-X"* ]]; then
  [ -t 0 ] || cat >> "$CALLS"
  [[ "\$*" != *PATCH* ]] || [ "\${PATCH_ADDS:-yes}" != yes ] || touch "$CALLS.patched"
  exit 0
fi
case "\$*" in
  *"repo view"*) echo "test-org/test-repo" ;;
  *"rules/branches/main"*)
    [ "\${LIVE_RULES:-[]}" != forbidden ] || { echo "gh: HTTP 403: Forbidden" >&2; exit 1; }
    echo "\${LIVE_RULES:-[]}" ;;
  *"branches/main/protection"*)
    case "\${LIVE_CLASSIC:-none}" in
      protected) echo '{"required_status_checks":{"contexts":["all-tests"]},"required_pull_request_reviews":{"required_approving_review_count":2},"enforce_admins":{"enabled":true}}' ;;
      nopr) # protection that asks for no pull request, such as a force-push block
        if [ -f "$CALLS.patched" ]; then echo '{"allow_force_pushes":{"enabled":false},"required_pull_request_reviews":{"required_approving_review_count":0}}'
        else echo '{"allow_force_pushes":{"enabled":false}}'; fi ;;
      forbidden) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
      *) echo "gh: Branch not protected (HTTP 404)" >&2; exit 1 ;;
    esac ;;
esac
exit 0
STUB
  chmod +x "$GH_STUB"
}

mk_team_doc() {
  cat > "$WORK/dev/guidelines.md" <<'EOF'
# Developer Guidelines

## Branch and Merge Policy

<!-- branch-policy: team -->

The `main` branch is the source of truth. Never push directly to `main`.

1. **Create a feature branch** — all changes go through a feature branch, no exceptions
2. **Branch naming**: `t{task-id}-short-description` for tracked tasks; `fix/`, `feat/`, `docs/` prefixes for untracked work
3. **Open a PR** — clear summary and test plan
4. **CI must pass** — all checks green before merge
5. **Merge method** — rebase and merge
6. **Delete the branch after merge**

## TODO Lifecycle

placeholder
EOF
}

mk_solo_doc() {
  cat > "$WORK/dev/guidelines.md" <<'EOF'
# Developer Guidelines

## Branch and Merge Policy

<!-- branch-policy: solo -->

This is a solo repo with no CI — direct-to-main, no feature-branch PRs required.

1. **Push directly to `main`** — no feature branch or PR required

## TODO Lifecycle

placeholder
EOF
}

@test "team on a solo-mode doc rewrites to team wording and calls PUT" {
  mk_gh_stub
  mk_solo_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  grep -q "CI must pass" "$WORK/dev/guidelines.md"
  grep -q "PUT" "$CALLS"
  grep -q "branches/main/protection" "$CALLS"
  # assert the actual JSON body, not just that a PUT happened
  grep -q '"required_approving_review_count": 0' "$CALLS"
  grep -q '"enforce_admins": false' "$CALLS"
  grep -q '"restrictions": null' "$CALLS"
}

@test "solo on a team-mode doc rewrites to solo wording and calls DELETE" {
  mk_gh_stub
  mk_team_doc
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes --remove-protection
  [ "$status" -eq 0 ]
  grep -qi "no ci" "$WORK/dev/guidelines.md"
  grep -qi "direct.to.main" "$WORK/dev/guidelines.md"
  grep -q "DELETE" "$CALLS"
  grep -q "branches/main/protection" "$CALLS"
}

@test "team errors with no CI workflows and no --skip-ci-check, doc untouched, no API call" {
  mk_gh_stub
  mk_solo_doc
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  [ "$status" -ne 0 ]
  [ ! -s "$CALLS" ]
  grep -qi "no ci" "$WORK/dev/guidelines.md"
}

@test "team proceeds with --skip-ci-check despite no workflows" {
  mk_gh_stub
  mk_solo_doc
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes --skip-ci-check
  [ "$status" -eq 0 ]
  grep -q "PUT" "$CALLS"
}

@test "requesting the mode already in effect, live state agrees: no-op, verified via a live GET, no PUT/DELETE" {
  mk_gh_stub
  mk_team_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  before="$(cat "$WORK/dev/guidelines.md")"
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK/dev/guidelines.md")" = "$before" ]
  # the live-state verification GET happened...
  grep -q "branches/main/protection" "$CALLS"
  # ...but it was read-only: no mutating PUT/DELETE call
  ! grep -q "PUT" "$CALLS"
  ! grep -q "DELETE" "$CALLS"
}

@test "doc says team but live state is NOT protected: false no-op is caught, applies for real" {
  # T20261010-129025: a freshly-templated doc can read 'team' before
  # GitHub protection was ever actually enabled. The live-state GET must
  # report 404 (unprotected) so mode.sh falls through to the real PUT,
  # instead of trusting the doc text and exiting early.
  cat > "$GH_STUB" <<STUB
#!/usr/bin/env bash
{
  echo "ARGS: \$*"
  if [ ! -t 0 ]; then
    echo "STDIN:"
    cat
  fi
  echo "---"
} >> "$CALLS"
if [[ "\$*" == *"repo view"* ]]; then
  echo "test-org/test-repo"
  exit 0
fi
if [[ "\$*" == *"branches/main/protection"* ]] && [[ "\$*" != *"-X"* ]]; then
  # the live-state verification GET: report unprotected (404)
  echo "gh: Branch not protected (HTTP 404: Not Found)" >&2
  exit 1
fi
exit 0
STUB
  chmod +x "$GH_STUB"
  mk_team_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  grep -q "PUT" "$CALLS"
  grep -q "branches/main/protection" "$CALLS"
  grep -q '"required_approving_review_count": 0' "$CALLS"
}

@test "requesting solo already in effect, live state agrees (unprotected): no-op, no DELETE call" {
  # The solo-side equivalent of the team no-op case above: the live-state
  # GET itself reports 404 (unprotected), which correctly means LIVE=solo.
  cat > "$GH_STUB" <<STUB
#!/usr/bin/env bash
{
  echo "ARGS: \$*"
  if [ ! -t 0 ]; then
    echo "STDIN:"
    cat
  fi
  echo "---"
} >> "$CALLS"
if [[ "\$*" == *"repo view"* ]]; then
  echo "test-org/test-repo"
  exit 0
fi
if [[ "\$*" == *"branches/main/protection"* ]] && [[ "\$*" != *"-X"* ]]; then
  echo "gh: Branch not protected (HTTP 404: Not Found)" >&2
  exit 1
fi
exit 0
STUB
  chmod +x "$GH_STUB"
  mk_solo_doc
  before="$(cat "$WORK/dev/guidelines.md")"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK/dev/guidelines.md")" = "$before" ]
  grep -q "branches/main/protection" "$CALLS"
  ! grep -q "PUT" "$CALLS"
  ! grep -q "DELETE" "$CALLS"
}

@test "doc says solo but live state is STILL protected: false no-op is caught, DELETE applies" {
  # T20261010-129025 round-2 review finding: the symmetric mismatch case
  # (solo doc text, but a live GET succeeds -- meaning still protected)
  # must also fall through to the real apply path, not just the
  # team-doc/unprotected direction the first pass tested.
  mk_gh_stub
  mk_solo_doc
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes --remove-protection
  [ "$status" -eq 0 ]
  grep -q "DELETE" "$CALLS"
  grep -q "branches/main/protection" "$CALLS"
}

# T20260829-362863: an org/repo ruleset makes the classic protection endpoint
# 404 even though direct pushes are blocked. Stub: classic GET -> 404, the
# effective-rules GET -> a pull_request rule.
mk_ruleset_stub() {
  cat > "$GH_STUB" <<STUB
#!/usr/bin/env bash
{
  echo "ARGS: \$*"
  if [ ! -t 0 ]; then
    echo "STDIN:"
    cat
  fi
  echo "---"
} >> "$CALLS"
if [[ "\$*" == *"repo view"* ]]; then
  echo "test-org/test-repo"
  exit 0
fi
if [[ "\$*" == *"rules/branches/main"* ]]; then
  echo '[{"type":"deletion"},{"type":"pull_request","parameters":{}}]'
  exit 0
fi
if [[ "\$*" == *"branches/main/protection"* ]] && [[ "\$*" != *"-X"* ]]; then
  echo "gh: Branch not protected (HTTP 404: Not Found)" >&2
  exit 1
fi
exit 0
STUB
  chmod +x "$GH_STUB"
}

@test "team on a team doc, ruleset-protected (classic 404): verified no-op, no PUT" {
  mk_ruleset_stub
  mk_team_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"already in team mode"* ]]
  ! grep -q "PUT" "$CALLS"
}

@test "team on a solo doc, ruleset already requires a PR: doc rewritten, no PUT, no prompt needed" {
  mk_ruleset_stub
  mk_solo_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo < /dev/null
  [ "$status" -eq 0 ]
  if grep -q "PUT" "$CALLS"; then false; fi
  if grep -qi "no ci" "$WORK/dev/guidelines.md"; then false; fi
  [[ "$output" == *"ruleset already requires pull requests"* ]]
}

@test "live-state check fails with a non-404 error inside the fast path: hard error, no mutation" {
  # T20261010-129025 round-2 review finding: an ambiguous GET failure
  # (auth, rate limit, network) must never be silently treated as
  # "unprotected" -- that would risk an unwanted mutation. It must hard
  # error instead.
  cat > "$GH_STUB" <<STUB
#!/usr/bin/env bash
{
  echo "ARGS: \$*"
  if [ ! -t 0 ]; then
    echo "STDIN:"
    cat
  fi
  echo "---"
} >> "$CALLS"
if [[ "\$*" == *"repo view"* ]]; then
  echo "test-org/test-repo"
  exit 0
fi
if [[ "\$*" == *"branches/main/protection"* ]] && [[ "\$*" != *"-X"* ]]; then
  echo "gh: HTTP 403: Forbidden" >&2
  exit 1
fi
exit 0
STUB
  chmod +x "$GH_STUB"
  mk_team_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  before="$(cat "$WORK/dev/guidelines.md")"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  [ "$status" -ne 0 ]
  [ "$(cat "$WORK/dev/guidelines.md")" = "$before" ]
  ! grep -q "PUT" "$CALLS"
  ! grep -q "DELETE" "$CALLS"
}

@test "prefers dev/guidelines.md over CLAUDE.md when both have a Policy heading" {
  mk_gh_stub
  mk_team_doc
  cat > "$WORK/CLAUDE.md" <<'EOF'
# Test repo

## Branch and Merge Policy

placeholder team text — should NOT be touched
EOF
  run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  grep -qi "no ci" "$WORK/dev/guidelines.md"
  ! grep -qi "no ci" "$WORK/CLAUDE.md"
}

@test "falls back to CLAUDE.md when dev/guidelines.md has no Policy heading" {
  mk_gh_stub
  cat > "$WORK/dev/guidelines.md" <<'EOF'
# Guidelines
no policy section here
EOF
  cat > "$WORK/CLAUDE.md" <<'EOF'
# Test repo

## Branch and Merge Policy

The `main` branch is the source of truth. Never push directly to `main`.

1. **Create a feature branch**
2. **Branch naming**
3. **Open a PR**
4. **CI must pass**
5. **Merge method**
6. **Delete the branch after merge**
EOF
  run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  grep -qi "no ci" "$WORK/CLAUDE.md"
}

@test "missing Policy heading in both files is a hard error, no API call" {
  mk_gh_stub
  echo "# no policy" > "$WORK/dev/guidelines.md"
  echo "# no policy" > "$WORK/CLAUDE.md"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes
  [ "$status" -ne 0 ]
  [ ! -s "$CALLS" ]
}

@test "solo on an unprotected main rewrites the doc and writes nothing to GitHub" {
  mk_gh_stub
  mk_team_doc
  run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  grep -qi "no ci" "$WORK/dev/guidelines.md"
  no_writes
}

@test "team fails hard on a genuine (non-404) API error, doc left untouched" {
  cat > "$GH_STUB" <<STUB
#!/usr/bin/env bash
echo "ARGS: \$*" >> "$CALLS"
echo "gh: HTTP 403: Forbidden" >&2
exit 1
STUB
  chmod +x "$GH_STUB"
  mk_solo_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  [ "$status" -ne 0 ]
  grep -qi "no ci" "$WORK/dev/guidelines.md"
}

@test "without --yes and non-interactive stdin, refuses to mutate" {
  mk_gh_stub
  mk_solo_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo < /dev/null
  [ "$status" -ne 0 ]
  # only the read-only ruleset GET may have happened; no mutation
  if grep -qE "PUT|DELETE|POST" "$CALLS" 2>/dev/null; then false; fi
  grep -qi "no ci" "$WORK/dev/guidelines.md"
}

@test "--doc overrides the target file explicitly" {
  mk_gh_stub
  mkdir -p "$WORK/other"
  mk_team_doc
  cp "$WORK/dev/guidelines.md" "$WORK/other/policy.md"
  # blank out dev/guidelines.md's Policy heading so the default resolution
  # would fail — proves --doc, not the default, is what got used
  echo "# no policy" > "$WORK/dev/guidelines.md"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --doc "$WORK/other/policy.md" --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  grep -qi "no ci" "$WORK/other/policy.md"
}

@test "a doc-rewrite failure AFTER a successful API call is a hard error, not silent success" {
  mk_gh_stub
  mk_solo_doc
  mkdir -p "$WORK/.github/workflows"
  touch "$WORK/.github/workflows/ci.yml"
  chmod 444 "$WORK/dev/guidelines.md"
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes
  chmod 644 "$WORK/dev/guidelines.md"
  [ "$status" -ne 0 ]
  # the API call still happened (protection state and doc are now out of
  # sync, by construction of this test) — the failure must be reported,
  # never swallowed into a false success
  grep -q "PUT" "$CALLS"
}

@test "missing mode argument is a usage error" {
  run bash "$MODE_SH"
  [ "$status" -ne 0 ]
}

@test "invalid mode argument is a usage error" {
  run bash "$MODE_SH" bogus
  [ "$status" -ne 0 ]
}

# T20261230-383356: the mode comes from one marker; protection is read first and never removed or
# replaced on a guess.

mk_words_doc() {
  printf '## Branch and Merge Policy\n\nNo direct-to-main pushes. No CI skips.\nUnder no circumstances push.\n\n## Next\n' > "$WORK/dev/guidelines.md"
}

no_writes() { ! grep -qE -- '-X (PUT|DELETE|POST|PATCH)' "$CALLS" 2>/dev/null; }

@test "detect: words never decide the mode; an unmarked policy is unknown, not solo" {
  mk_words_doc
  run bash "$MODE_SH" detect
  [ "$status" -eq 0 ]
  [ "$output" = "unknown dev/guidelines.md" ]
}

@test "detect: the marker decides, only inside the policy section; two markers are unknown" {
  mk_words_doc
  printf '<!-- branch-policy: solo -->\n' >> "$WORK/dev/guidelines.md"   # under '## Next': not the policy
  run bash "$MODE_SH" detect; [ "$output" = "unknown dev/guidelines.md" ]
  printf '## Branch and Merge Policy\n<!-- branch-policy: team -->\nNo CI for docs, direct-to-main is off.\n' > "$WORK/dev/guidelines.md"
  run bash "$MODE_SH" detect; [ "$output" = "team dev/guidelines.md" ]
  printf '<!-- branch-policy: solo -->\n' >> "$WORK/dev/guidelines.md"
  run bash "$MODE_SH" detect; [ "$output" = "unknown dev/guidelines.md" ]
  echo "# nothing" > "$WORK/dev/guidelines.md"
  run bash "$MODE_SH" detect; [ "$output" = "none" ]
}

@test "solo never deletes protection that was not named: --yes alone stops, doc untouched" {
  mk_gh_stub; mk_words_doc
  before="$(cat "$WORK/dev/guidelines.md")"
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes
  [ "$status" -eq 3 ]
  [[ "$output" == *"--remove-protection"* && "$output" == *"all-tests"* ]]
  no_writes
  [ "$(cat "$WORK/dev/guidelines.md")" = "$before" ]
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes --remove-protection
  [ "$status" -eq 0 ]
  grep -q -- '-X DELETE' "$CALLS"
}

@test "solo stops at a ruleset, or when the rulesets cannot be read" {
  mk_gh_stub; mk_team_doc
  before="$(cat "$WORK/dev/guidelines.md")"
  LIVE_RULES='[{"type":"pull_request"}]' run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes --remove-protection
  [ "$status" -eq 3 ]; [[ "$output" == *ruleset* ]]; no_writes
  LIVE_RULES=forbidden run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes --remove-protection
  [ "$status" -ne 0 ]; no_writes
  [ "$(cat "$WORK/dev/guidelines.md")" = "$before" ]
}

@test "team never replaces protection that is already there" {
  mk_gh_stub; mk_solo_doc
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes --skip-ci-check
  [ "$status" -eq 0 ]
  no_writes
  [[ "$output" == *"left as it is"* ]]
  grep -q '<!-- branch-policy: team -->' "$WORK/dev/guidelines.md"
}

@test "team on protection that asks for no pull request adds that one requirement and reads it back (T20261231-251909)" {
  mk_gh_stub; mk_solo_doc
  LIVE_CLASSIC=nopr run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes --skip-ci-check
  [ "$status" -eq 0 ]
  grep -q 'ARGS: api -X PATCH repos/test-org/test-repo/branches/main/protection/required_pull_request_reviews' "$CALLS"
  ! grep -q -e '-X PUT' -e '-X DELETE' "$CALLS"
  grep -q '<!-- branch-policy: team -->' "$WORK/dev/guidelines.md"
}

@test "team never reports success while no pull request is required (T20261231-251909)" {
  mk_gh_stub; mk_solo_doc
  before="$(cat "$WORK/dev/guidelines.md")"
  PATCH_ADDS=no LIVE_CLASSIC=nopr run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes --skip-ci-check
  [ "$status" -ne 0 ]
  [[ "$output" == *"no pull request"* ]]
  [ "$(cat "$WORK/dev/guidelines.md")" = "$before" ]
  # a doc that already says team is no proof either
  mk_team_doc
  PATCH_ADDS=no LIVE_CLASSIC=nopr run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes --skip-ci-check
  [ "$status" -ne 0 ]
  [[ "$output" != *"verified live"* ]]
}

@test "a 404 that is not 'Branch not protected' is not read as unprotected" {
  mk_gh_stub; mk_solo_doc
  LIVE_CLASSIC=forbidden run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes --skip-ci-check
  [ "$status" -eq 1 ]
  no_writes
}

@test "both rewritten sections and the template carry the marker" {
  mk_gh_stub; mk_team_doc
  run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes
  [ "$status" -eq 0 ]
  run bash "$MODE_SH" detect; [ "$output" = "solo dev/guidelines.md" ]
  run bash "$MODE_SH" detect --doc "$REPO_ROOT/repo-conventions/templates/guidelines.md"
  [ "$output" = "team $REPO_ROOT/repo-conventions/templates/guidelines.md" ]
}

@test "conventions setup reads the mode from mode.sh detect, not from words" {
  local f="$REPO_ROOT/repo/verbs/conventions.md"
  grep -q 'mode.sh detect' "$f"
  grep -q -- '--remove-protection' "$f"
  grep -q 'leave the$' "$f"
  grep -q '^`<!-- branch-policy: team -->` line out of' "$f"
  run grep -E 'grep -qi "(no ci|direct)' "$f"
  [ "$status" -ne 0 ]
}

@test "a policy section with lines of the user's own is copied before it is replaced (T20261230-172672)" {
  mk_gh_stub
  mk_team_doc
  sed -i.orig 's/^## TODO Lifecycle$/Deploys on Friday need the owner.\n\n## TODO Lifecycle/' dev/guidelines.md
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes --remove-protection
  [ "$status" -eq 0 ]
  copy=(dev/guidelines.md.bak-*)
  grep -qxF 'Deploys on Friday need the owner.' "${copy[0]}"
  [[ "$output" == *"${copy[0]}"* ]]
}

@test "a policy section the script wrote itself is replaced without a copy (T20261230-172672)" {
  mk_gh_stub
  mk_solo_doc
  run env GH_SH="$GH_STUB" bash "$MODE_SH" team --repo test-org/test-repo --yes --skip-ci-check
  [ "$status" -eq 0 ]
  LIVE_CLASSIC=protected run env GH_SH="$GH_STUB" bash "$MODE_SH" solo --repo test-org/test-repo --yes --remove-protection
  [ "$status" -eq 0 ]
  n="$(ls dev | grep -c 'bak-' || true)"
  [ "$n" -le 1 ]   # at most the hand-made first section of mk_solo_doc
}
