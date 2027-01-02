#!/usr/bin/env bats
# retro/SKILL.md: memory of this profile and repository only; nothing acted on unasked (T20261231-959746).

load test_helper

@test "retro reads the memory folder through find-memory-dir.sh, never a name match in ~/.claude" {
  grep -q 'memory-to-skill/scripts/find-memory-dir.sh' "$REPO_ROOT/retro/SKILL.md"
  run grep -c '~/.claude/projects' "$REPO_ROOT/retro/SKILL.md"
  [ "$output" = 0 ]
}

@test "retro deletes no memory unattended and runs distill apply only when asked" {
  run grep -c 'Delete stale memories immediately' "$REPO_ROOT/retro/SKILL.md"
  [ "$output" = 0 ]
  grep -q 'Unattended, delete nothing' "$REPO_ROOT/retro/SKILL.md"
  grep -q 'Run `/distill apply` only when the owner asked for it' "$REPO_ROOT/retro/SKILL.md"
  run grep -c 'Then `/distill apply`' "$REPO_ROOT/retro/SKILL.md"
  [ "$output" = 0 ]
}
