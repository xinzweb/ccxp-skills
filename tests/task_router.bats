#!/usr/bin/env bats
# /task router core (T20261212-134335): deprecation helper, alias forwarding, router table.
load test_helper

DEP="$REPO_ROOT/_task/deprecated.sh"

@test "deprecated.sh prints the exact sentence" {
  run bash "$DEP" new-task new
  [ "$status" -eq 0 ]
  [ "$output" = "/new-task is deprecated, use /task new instead; it will be removed in the next major release." ]
}

@test "deprecated.sh prints one line per old name and verb" {
  for pair in "migrate-task migrate" "to-task track"; do
    set -- $pair
    run bash "$DEP" "$1" "$2"
    [ "$status" -eq 0 ]
    [ "$output" = "/$1 is deprecated, use /task $2 instead; it will be removed in the next major release." ]
  done
}

@test "deprecated.sh rejects missing or malformed arguments" {
  run bash "$DEP"
  [ "$status" -eq 2 ]
  run bash "$DEP" new-task
  [ "$status" -eq 2 ]
  run bash "$DEP" /new-task new
  [ "$status" -eq 2 ]
}

@test "deprecated.sh is sourceable and prints nothing on source" {
  run bash -c "source '$DEP'; task-deprecated-notice to-task track"
  [ "$status" -eq 0 ]
  [[ "$output" == "/to-task is deprecated, use /task track instead;"* ]]
}

@test "each alias SKILL.md calls deprecated.sh with its own name and an existing verb file" {
  for pair in "new-task new" "migrate-task migrate" "to-task track"; do
    set -- $pair
    grep -q "_task/deprecated.sh $1 $2" "$REPO_ROOT/$1/SKILL.md"
    grep -q "task/verbs/$2.md" "$REPO_ROOT/$1/SKILL.md"
    [ -f "$REPO_ROOT/task/verbs/$2.md" ]
  done
}

@test "alias descriptions point at /task" {
  for pair in "new-task new" "migrate-task migrate" "to-task track"; do
    set -- $pair
    grep -q "^description: \"Use when the user types /$1: deprecated alias for /task $2" "$REPO_ROOT/$1/SKILL.md"
  done
}

@test "every verb in the router table has a verb file" {
  verbs=$(sed -n 's/^| `\([a-z]*\)[ `].*verbs\/\([a-z]*\)\.md.*/\1 \2/p' "$REPO_ROOT/task/SKILL.md")
  [ -n "$verbs" ]
  while read -r v f; do
    [ "$v" = "$f" ]
    [ -f "$REPO_ROOT/task/verbs/$f.md" ]
  done <<<"$verbs"
}

@test "router SKILL.md stays under 3 KB and keeps the migrate pairing" {
  [ "$(wc -c < "$REPO_ROOT/task/SKILL.md")" -lt 3072 ]
  grep -q "that is /migrate" "$REPO_ROOT/task/SKILL.md"
}

@test "verb files carry no frontmatter (only the router is a skill)" {
  for f in "$REPO_ROOT"/task/verbs/*.md; do
    [ "$(head -1 "$f")" != "---" ]
  done
}

@test "migrate SKILL.md points at /task migrate, not the deprecated alias" {
  ! grep -q "/migrate-task" "$REPO_ROOT/migrate/SKILL.md"
}

@test "task router lists list/next/sweep/hub with existing verb files" {
  for v in list next sweep hub; do
    grep -q "^| \`$v[ \`]" "$REPO_ROOT/task/SKILL.md"
    [ -f "$REPO_ROOT/task/verbs/$v.md" ]
  done
}

@test "todo alias forwards each verb through deprecated.sh and stays a thin file" {
  f="$REPO_ROOT/todo/SKILL.md"
  grep -q "_task/deprecated.sh todo <verb>" "$f"
  grep -q "^description: \"Use when the user types /todo: deprecated alias for /task list" "$f"
  grep -q "task/verbs/<verb>.md" "$f"
  [ "$(wc -c < "$f")" -lt 2048 ]
  run bash "$REPO_ROOT/_task/deprecated.sh" todo sweep
  [ "$output" = "/todo is deprecated, use /task sweep instead; it will be removed in the next major release." ]
}

@test "moved verb files keep the script paths and the shared backlog reference" {
  for v in list next sweep; do
    grep -q "../backlog.md" "$REPO_ROOT/task/verbs/$v.md"
  done
  [ -f "$REPO_ROOT/task/backlog.md" ]
  grep -q "todo/scripts/todo-list.sh" "$REPO_ROOT/task/verbs/list.md"
  grep -q "todo/scripts/todo-next.sh" "$REPO_ROOT/task/verbs/next.md"
  grep -q "todo/scripts/todo-sweep.sh" "$REPO_ROOT/task/verbs/sweep.md"
  grep -q "todo/scripts/todo-hub.sh" "$REPO_ROOT/task/verbs/hub.md"
  grep -q "todo/hub.md" "$REPO_ROOT/task/verbs/hub.md"
  [ -f "$REPO_ROOT/todo/hub.md" ]
}

@test "task router lists top/bottom/stage/claim/release with existing verb files" {
  for v in top bottom stage claim release; do
    grep -q "^| \`$v[ \`]" "$REPO_ROOT/task/SKILL.md"
    [ -f "$REPO_ROOT/task/verbs/$v.md" ]
  done
  [ "$(wc -c < "$REPO_ROOT/task/SKILL.md")" -lt 3072 ]
}

@test "top/bottom/stage aliases forward to their own verb and stay thin" {
  for v in top bottom stage; do
    f="$REPO_ROOT/$v/SKILL.md"
    grep -q "_task/deprecated.sh $v $v" "$f"
    grep -q "task/verbs/$v.md" "$f"
    grep -q "^description: \"Use when the user types /$v: deprecated alias for /task $v" "$f"
    [ "$(wc -c < "$f")" -lt 2048 ]
    run bash "$REPO_ROOT/_task/deprecated.sh" "$v" "$v"
    [ "$output" = "/$v is deprecated, use /task $v instead; it will be removed in the next major release." ]
  done
}

@test "claim alias forwards claim and release to their verbs, release gets its own notice" {
  f="$REPO_ROOT/claim/SKILL.md"
  grep -q "_task/deprecated.sh claim <verb>" "$f"
  grep -q "task/verbs/<verb>.md" "$f"
  grep -q "release" "$f"
  [ "$(wc -c < "$f")" -lt 2048 ]
  run bash "$REPO_ROOT/_task/deprecated.sh" claim release
  [ "$output" = "/claim is deprecated, use /task release instead; it will be removed in the next major release." ]
  run bash "$REPO_ROOT/_task/deprecated.sh" claim claim
  [ "$output" = "/claim is deprecated, use /task claim instead; it will be removed in the next major release." ]
}

@test "moved queue and claim verbs keep their script paths and drop the skill frontmatter" {
  grep -q "top/scripts/top.sh" "$REPO_ROOT/task/verbs/top.md"
  grep -q "bottom/scripts/bottom.sh" "$REPO_ROOT/task/verbs/bottom.md"
  grep -q "stage/scripts/stage.sh" "$REPO_ROOT/task/verbs/stage.md"
  grep -q "_session/task_claim.sh" "$REPO_ROOT/task/verbs/claim.md"
  grep -q "task_claim.sh release T<id>" "$REPO_ROOT/task/verbs/release.md"
  for s in top bottom stage; do [ -f "$REPO_ROOT/$s/scripts/$s.sh" ]; done
}

@test "claim verb keeps the worktree as claimant until /task release; claim alias drops the release word" {
  grep -q 'until `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"` after `/task release`' "$REPO_ROOT/task/verbs/claim.md"
  grep -q "claim and release only" "$REPO_ROOT/task/verbs/claim.md"
  grep -q "leading word \`release\` is dropped" "$REPO_ROOT/claim/SKILL.md"
  grep -q "means \`<verb>\` is \`release\`" "$REPO_ROOT/claim/SKILL.md"
}
