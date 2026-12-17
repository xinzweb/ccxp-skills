#!/usr/bin/env bats
# migrate/migrations/9.0.0-hud-fillcolor-retire.sh (T20261216-906176): the retired `fillColor` and `fill` keys leave the HUD
# config files (user file and registered repos' project files). Scratch dirs only: every path lives under $BATS_TEST_TMPDIR.

bats_require_minimum_version 1.5.0
load test_helper

U="$REPO_ROOT/migrate/migrations/9.0.0-hud-fillcolor-retire.sh"
M="$REPO_ROOT/migrate/scripts/migrate.sh"

setup() {
  umask 022
  export HOME="$BATS_TEST_TMPDIR/h" CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/profile"
  export CCXP_PROFILE_DIR="$CLAUDE_CONFIG_DIR" CCXP_REPOS_FILE="$CLAUDE_CONFIG_DIR/ccxp-repos.json"
  unset CCXP_SESSION CCXP_MIGRATIONS_DIR
  mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
  WS="$(cd "$BATS_TEST_TMPDIR" && pwd -P)/ws"; mkdir -p "$WS/a/.claude" "$WS/b/.claude" "$WS/c"
  UF="$CLAUDE_CONFIG_DIR/ccxp-hud.json"; PA="$WS/a/.claude/ccxp-hud.json"; PB="$WS/b/.claude/ccxp-hud.json"
  printf '{\n  "ci": {\n    "workflow": "nightly.yml"\n  },\n  "fillColor": "blue",\n  "version": false\n}\n' > "$UF"
  printf '{"fill": false, "fillColor": "#112233", "queue": {"source": "tasks"}}\n' > "$PA"
  printf '{"ci": {"workflow": "x.yml"}}\n' > "$PB"
  jq -n --arg a "$WS/a" --arg b "$WS/b" --arg c "$WS/c" \
    '{repos: [{path: $a, name: "a"}, {path: $b, name: "b"}, {path: $c, name: "c"}]}' > "$CCXP_REPOS_FILE"
}

@test "title, and no questions" {
  run bash "$U" title; [ "$status" -eq 0 ]; [ -n "$output" ]; [ "$(wc -l <<<"$output" | tr -d ' ')" = 1 ]
  run bash "$U" questions; [ "$status" -eq 0 ]; [ -z "$output" ]
  run bash "$U" answer k v; [ "$status" -eq 2 ]
}

@test "detect: due for fillColor in the user file, or fill or fillColor in a registered repo's file" {
  run bash "$U" detect; [ "$status" -eq 0 ]
  jq 'del(.fillColor)' "$UF" > "$BATS_TEST_TMPDIR/t" && mv "$BATS_TEST_TMPDIR/t" "$UF"
  run bash "$U" detect; [ "$status" -eq 0 ]   # the project file a still has both
  printf '{"fill": true}\n' > "$PA"
  run bash "$U" detect; [ "$status" -eq 0 ]   # the older fill key alone
  printf '{"ci": null}\n' > "$PA"
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "detect: works without a registry (user file only) and is not due with no files" {
  rm "$CCXP_REPOS_FILE"
  run bash "$U" detect; [ "$status" -eq 0 ]
  rm "$UF"
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "detect: a malformed file or a non-object is never due and never touched" {
  printf 'not json' > "$UF"; printf '["fillColor"]\n' > "$PA"
  before="$(cksum < "$UF"; cksum < "$PA")"
  run bash "$U" detect; [ "$status" -eq 1 ]
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ "$(cksum < "$UF"; cksum < "$PA")" = "$before" ]
  run bash "$U" verify; [ "$status" -eq 0 ]
}

@test "detect: key names are matched whole (fillColors, sectionFill are not the retired keys)" {
  printf '{"fillColors": 1, "sectionFill": {"top": "blue"}}\n' > "$UF"; printf '{}\n' > "$PA"
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "dry-run lists each file and key, writes nothing" {
  before="$(cksum < "$UF"; cksum < "$PA"; cksum < "$PB")"
  run bash "$U" dry-run; [ "$status" -eq 0 ]
  [[ "$output" == *"$UF: would remove fillColor"* ]]
  [[ "$output" == *"$PA: would remove fillColor fill"* ]]
  [[ "$output" != *"$PB"* ]]
  [[ "$output" == *"2 file(s) to change"* ]]
  [ "$(cksum < "$UF"; cksum < "$PA"; cksum < "$PB")" = "$before" ]
  [ -z "$(ls "$CLAUDE_CONFIG_DIR" "$WS/a/.claude" | grep -E 'before|tsv')" ]
}

@test "apply backs up first, removes only the retired keys, keeps the others and their order" {
  cp "$UF" "$BATS_TEST_TMPDIR/uf.orig"; cp "$PA" "$BATS_TEST_TMPDIR/pa.orig"
  run bash "$U" apply; [ "$status" -eq 0 ]
  [ "$(jq -c 'keys_unsorted' "$UF")" = '["ci","version"]' ]
  [ "$(jq -c . "$UF")" = '{"ci":{"workflow":"nightly.yml"},"version":false}' ]
  [ "$(jq -c . "$PA")" = '{"queue":{"source":"tasks"}}' ]
  # a file already in jq's two-space shape keeps its formatting except the removed line
  [ "$(diff "$BATS_TEST_TMPDIR/uf.orig" "$UF" | grep -c '^[<>]')" = 1 ]
  bu="$(ls "$UF".before-fillcolor-retire-*)"; ba="$(ls "$PA".before-fillcolor-retire-*)"
  cmp "$bu" "$BATS_TEST_TMPDIR/uf.orig"; cmp "$ba" "$BATS_TEST_TMPDIR/pa.orig"
  [ -z "$(ls "$PB".before-* 2>/dev/null)" ]
  [ "$(jq -c . "$PB")" = '{"ci":{"workflow":"x.yml"}}' ]
  [ "$(wc -l < "$CLAUDE_CONFIG_DIR/ccxp-hud-fillcolor-retire.tsv" | tr -d ' ')" = 2 ]
}

@test "apply keeps the file mode" {
  chmod 640 "$UF"
  bash "$U" apply >/dev/null
  [ "$(stat -c %a "$UF" 2>/dev/null || stat -f %Lp "$UF")" = 640 ]
}

@test "apply is idempotent: a re-run changes nothing and makes no new backup" {
  bash "$U" apply >/dev/null
  n1="$(ls "$CLAUDE_CONFIG_DIR" "$WS/a/.claude" | grep -c before)"; s1="$(cksum < "$UF"; cksum < "$PA")"
  run bash "$U" apply; [ "$status" -eq 0 ]; [ -z "$output" ]
  [ "$(ls "$CLAUDE_CONFIG_DIR" "$WS/a/.claude" | grep -c before)" = "$n1" ]
  [ "$(cksum < "$UF"; cksum < "$PA")" = "$s1" ]
  [ "$(wc -l < "$CLAUDE_CONFIG_DIR/ccxp-hud-fillcolor-retire.tsv" | tr -d ' ')" = 2 ]
}

@test "verify: fails while a key remains, passes after apply" {
  run bash "$U" verify; [ "$status" -eq 1 ]; [[ "$output" == *"$UF"* ]]
  bash "$U" apply >/dev/null
  run bash "$U" verify; [ "$status" -eq 0 ]
  run bash "$U" detect; [ "$status" -eq 1 ]
}

@test "rollback restores each file from its backup, sets the current one aside, deletes nothing, and the unit is due again" {
  cp "$UF" "$BATS_TEST_TMPDIR/uf.orig"; cp "$PA" "$BATS_TEST_TMPDIR/pa.orig"
  bash "$U" apply >/dev/null
  jq '.version = true' "$UF" > "$BATS_TEST_TMPDIR/t" && cat "$BATS_TEST_TMPDIR/t" > "$UF"   # an edit after the migration
  run bash "$U" rollback; [ "$status" -eq 0 ]
  cmp "$UF" "$BATS_TEST_TMPDIR/uf.orig"; cmp "$PA" "$BATS_TEST_TMPDIR/pa.orig"
  [ "$(jq -r .version "$(ls "$UF".rolled-back-*)")" = true ]            # the post-migration edit is kept aside
  [ -n "$(ls "$UF".before-fillcolor-retire-*.restored-* )" ]            # the backup stays
  run bash "$U" detect; [ "$status" -eq 0 ]
  run bash "$U" rollback; [ "$status" -eq 0 ]; [[ "$output" == *"nothing to roll back"* ]]
  bash "$U" apply >/dev/null; run bash "$U" verify; [ "$status" -eq 0 ]  # and it can be applied again
}

@test "applying twice (a key came back) then rolling back loses nothing: every set-aside and backup has its own name" {
  printf '{"a": 1, "fill": true}\n' > "$UF"
  bash "$U" apply >/dev/null
  printf '{"a": 2, "fill": false}\n' > "$UF"      # the key came back, in the same second
  bash "$U" apply >/dev/null
  [ "$(ls "$UF".before-fillcolor-retire-* | wc -l | tr -d ' ')" = 2 ]
  printf '{"a": 3, "note": "latest edit"}\n' > "$UF"
  run bash "$U" rollback; [ "$status" -eq 0 ]
  [ "$(jq -c . "$UF")" = '{"a":2,"fill":false}' ]       # the last backup was restored last
  grep -l '"latest edit"' "$UF".rolled-back-* >/dev/null  # the latest edit is kept, not overwritten
  [ "$(ls "$UF".rolled-back-* | wc -l | tr -d ' ')" = 2 ]
  [ "$(ls "$UF".before-fillcolor-retire-*.restored-* | wc -l | tr -d ' ')" = 2 ]
}

@test "a symlinked config file stays a link through apply and rollback" {
  mkdir -p "$BATS_TEST_TMPDIR/real"; mv "$UF" "$BATS_TEST_TMPDIR/real/h.json"; ln -s "$BATS_TEST_TMPDIR/real/h.json" "$UF"
  cp "$BATS_TEST_TMPDIR/real/h.json" "$BATS_TEST_TMPDIR/h.orig"
  bash "$U" apply >/dev/null
  [ -L "$UF" ]; [ "$(jq -r 'has("fillColor")' "$BATS_TEST_TMPDIR/real/h.json")" = false ]
  bash "$U" rollback >/dev/null
  [ -L "$UF" ]; cmp "$BATS_TEST_TMPDIR/real/h.json" "$BATS_TEST_TMPDIR/h.orig"
}

@test "rollback finds a file whose repo left the registry" {
  cp "$PA" "$BATS_TEST_TMPDIR/pa.orig"
  bash "$U" apply >/dev/null
  jq -n '{repos: []}' > "$CCXP_REPOS_FILE"
  bash "$U" rollback >/dev/null
  cmp "$PA" "$BATS_TEST_TMPDIR/pa.orig"
}

@test "a failed backup leaves the file untouched and the unit due" {
  R="$BATS_TEST_TMPDIR/ro"; mkdir -p "$R/.claude"; printf '{"fill": false}\n' > "$R/.claude/ccxp-hud.json"
  jq -n --arg p "$R" '{repos: [{path: $p}]}' > "$CCXP_REPOS_FILE"
  rm "$UF"
  chmod 500 "$R/.claude"   # no new file (the backup) can be made next to the config
  run bash "$U" apply
  chmod 700 "$R/.claude"
  [ "$status" -ne 0 ]
  [ "$(jq -c . "$R/.claude/ccxp-hud.json")" = '{"fill":false}' ]
  run bash "$U" detect; [ "$status" -eq 0 ]
}

@test "a stream of several JSON documents is not a config file: never due, never touched" {
  printf '{"fill": 1}{"x": 2}\n' > "$UF"; cp "$UF" "$BATS_TEST_TMPDIR/multi"
  printf '{}\n' > "$PA"
  run bash "$U" detect; [ "$status" -eq 1 ]
  bash "$U" apply >/dev/null; cmp "$UF" "$BATS_TEST_TMPDIR/multi"
}

@test "a read-only file that cannot be rewritten gets no backup, no manifest line, and stays due" {
  chmod 444 "$UF"; printf '{}\n' > "$PA"
  run bash "$U" apply
  chmod 644 "$UF"
  if [ "$(id -u)" != 0 ]; then
    [ "$status" -ne 0 ]
    [ -z "$(ls "$CLAUDE_CONFIG_DIR" | grep -E 'before|tsv')" ]
    run bash "$U" detect; [ "$status" -eq 0 ]
  fi
}

@test "an empty profile and no registry: not due, dry-run and apply do nothing" {
  rm -f "$UF" "$CCXP_REPOS_FILE"
  run bash "$U" detect; [ "$status" -eq 1 ]
  run bash "$U" dry-run; [ "$status" -eq 0 ]; [[ "$output" == *"0 file(s) to change"* ]]
  run bash "$U" apply; [ "$status" -eq 0 ]; [ -z "$output" ]
  [ -z "$(ls "$CLAUDE_CONFIG_DIR")" ]
}

@test "migrate.sh sees the unit: listed as due, then ok after apply, and the nudge names it" {
  export CCXP_MIGRATIONS_DIR="$REPO_ROOT/migrate/migrations"
  run bash "$M" list; [[ "$output" == *$'9.0.0-hud-fillcolor-retire\tdue\t'* ]]
  run bash "$M" nudge; [[ "$output" == *"fillColor"* ]]
  run bash "$M" apply 9.0.0-hud-fillcolor-retire; [ "$status" -eq 0 ]
  run bash "$M" verify 9.0.0-hud-fillcolor-retire; [ "$status" -eq 0 ]
  run bash "$M" list; [[ "$output" == *$'9.0.0-hud-fillcolor-retire\tok\t'* ]]
}

@test "the unit never names a literal profile path" {
  run grep -nE '~/\.claude|\$HOME/\.claude|/\.claude-home' "$U"
  [ "$status" -ne 0 ]
}
