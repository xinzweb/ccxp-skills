#!/usr/bin/env bats
# /task router core (T20261212-134335): router table and verb files. The deprecated aliases are gone (T20261212-146673).
load test_helper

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

@test "task router lists list/next/sweep/hub with existing verb files" {
  for v in list next sweep hub; do
    grep -q "^| \`$v[ \`]" "$REPO_ROOT/task/SKILL.md"
    [ -f "$REPO_ROOT/task/verbs/$v.md" ]
  done
}

@test "moved verb files keep the script paths and the shared backlog reference" {
  for v in list next sweep; do
    grep -q "../backlog.md" "$REPO_ROOT/task/verbs/$v.md"
  done
  [ -f "$REPO_ROOT/task/backlog.md" ]
  grep -q "task/scripts/todo-list.sh" "$REPO_ROOT/task/verbs/list.md"
  grep -q "task/scripts/todo-next.sh" "$REPO_ROOT/task/verbs/next.md"
  grep -q "task/scripts/todo-sweep.sh" "$REPO_ROOT/task/verbs/sweep.md"
  grep -q "task/scripts/todo-hub.sh" "$REPO_ROOT/task/verbs/hub.md"
  grep -q "task/hub.md" "$REPO_ROOT/task/verbs/hub.md"
  [ -f "$REPO_ROOT/task/hub.md" ]
}

@test "task router lists top/bottom/stage/claim/release with existing verb files" {
  for v in top bottom stage claim release; do
    grep -q "^| \`$v[ \`]" "$REPO_ROOT/task/SKILL.md"
    [ -f "$REPO_ROOT/task/verbs/$v.md" ]
  done
  [ "$(wc -c < "$REPO_ROOT/task/SKILL.md")" -lt 3072 ]
}

@test "moved queue and claim verbs keep their script paths and drop the skill frontmatter" {
  grep -q "task/scripts/top.sh" "$REPO_ROOT/task/verbs/top.md"
  grep -q "task/scripts/bottom.sh" "$REPO_ROOT/task/verbs/bottom.md"
  grep -q "task/scripts/stage.sh" "$REPO_ROOT/task/verbs/stage.md"
  grep -q "_session/task_claim.sh" "$REPO_ROOT/task/verbs/claim.md"
  grep -q "task_claim.sh release T<id>" "$REPO_ROOT/task/verbs/release.md"
  for s in top bottom stage; do [ -f "$REPO_ROOT/task/scripts/$s.sh" ]; done
}

@test "claim verb keeps the worktree as claimant until /task release" {
  grep -q 'until `bash <skills-root>/_worktree/self-isolate.sh release "$WORK"` after `/task release`' "$REPO_ROOT/task/verbs/claim.md"
  grep -q "claim and release only" "$REPO_ROOT/task/verbs/claim.md"
}

@test "the eight deprecated task aliases and their notice helper are gone" {
  for d in new-task migrate-task to-task todo top bottom stage claim; do
    [ ! -e "$REPO_ROOT/$d/SKILL.md" ]
  done
  [ ! -e "$REPO_ROOT/_task/deprecated.sh" ]
}

@test "the scripts the aliases owned live under task/scripts" {
  for f in migrate.sh top.sh bottom.sh stage.sh _lib.sh todo-next.sh todo-list.sh todo-sweep.sh todo-deps.sh todo-hub.sh; do
    [ -f "$REPO_ROOT/task/scripts/$f" ]
  done
  [ ! -e "$REPO_ROOT/todo/scripts" ]
}
