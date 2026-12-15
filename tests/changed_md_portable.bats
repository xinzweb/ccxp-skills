#!/usr/bin/env bats
# T20260929-128287: the $CHANGED_MD lint recipe must pass every changed file as
# its own argv entry under bash AND zsh (zsh does not word-split unquoted
# expansions, which silently linted zero files).

load test_helper

REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

setup() {
  # lint-docs stand-in: prints argc and one line per arg
  cat > "$BATS_TEST_TMPDIR/stub.sh" <<'S'
echo "argc=$#"
S
}

recipe='printf "%s\n" "$CHANGED_MD" | tr "\n" "\0" | xargs -0 bash "$STUB"'

@test "recipe enumerates N>1 files (incl. a space in a name) under bash" {
  run env STUB="$BATS_TEST_TMPDIR/stub.sh" CHANGED_MD=$'a.md\nb.md\nc d.md' bash -c "$recipe"
  [ "$status" -eq 0 ]
  [ "$output" = "argc=3" ]
}

@test "recipe enumerates N>1 files under zsh (skipped when zsh is absent)" {
  command -v zsh >/dev/null || skip "zsh not installed"
  run env STUB="$BATS_TEST_TMPDIR/stub.sh" CHANGED_MD=$'a.md\nb.md' zsh -c "$recipe"
  [ "$status" -eq 0 ]
  [ "$output" = "argc=2" ]
}

@test "no bare unquoted \$CHANGED_MD expansion feeds a command in SKILL.md or scripts" {
  run grep -nE '[^"{]\$CHANGED_MD( |$)' "$REPO_ROOT/ccxp/SKILL.md" "$REPO_ROOT/ccxp/scripts/reclaim-sweep-pr.sh" "$REPO_ROOT/gcpr/SKILL.md"
  [ "$status" -ne 0 ] || { echo "$output"; false; }
}
