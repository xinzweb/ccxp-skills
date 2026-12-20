#!/usr/bin/env bats
# The shared deprecated-alias notice helper (T20261220-850180).

load test_helper

NOTICE() { echo "$REPO_ROOT/_alias/notice.sh"; }

@test "notice: the sentence is exactly one line with the verb" {
  run bash "$(NOTICE)" address-pr pr address
  [ "$status" -eq 0 ]
  [ "$output" = "/address-pr is deprecated, use /pr address instead; it will be removed in the next major release." ]
}

@test "notice: a tier-1 rename without a verb says use /<domain> instead" {
  run bash "$(NOTICE)" diagnosing-bugs diagnose
  [ "$status" -eq 0 ]
  [ "$output" = "/diagnosing-bugs is deprecated, use /diagnose instead; it will be removed in the next major release." ]
}

@test "notice: a literal <verb> placeholder is allowed for pass-through families" {
  run bash "$(NOTICE)" customer-support support '<verb>'
  [ "$status" -eq 0 ]
  [[ "$output" == "/customer-support is deprecated, use /support <verb> instead;"* ]]
}

@test "notice: usage errors exit 2 and print nothing on stdout" {
  run bash "$(NOTICE)"
  [ "$status" -eq 2 ]
  run bash "$(NOTICE)" 'a b' pr x
  [ "$status" -eq 2 ]
  run bash "$(NOTICE)" old dom '$(id)'
  [ "$status" -eq 2 ]
}

@test "notice: sourceable, prints nothing on source" {
  run bash -c "source '$(NOTICE)'; declare -F alias-notice"
  [ "$status" -eq 0 ]
  [ "$output" = "alias-notice" ]
}

@test "notice: every alias skill runs the helper and carries no sentence of its own" {
  for f in "$REPO_ROOT"/*/SKILL.md; do
    grep -q 'deprecated alias for /' "$f" || continue
    d="$(basename "$(dirname "$f")")"
    [ "$d" = repo-conventions ] && continue
    grep -q '_alias/notice.sh' "$f" || { echo "no helper call: $d"; false; }
    ! grep -q 'will be removed in the next major' "$f" || { echo "own sentence: $d"; false; }
  done
}
