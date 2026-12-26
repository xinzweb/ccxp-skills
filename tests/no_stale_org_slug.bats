#!/usr/bin/env bats
# reads-task-notes: scans the whole tree or a task note, so CI runs it on task-note PRs too (tests.yml notes-tests)
# Guard (T20261210-211421): the plugin lives at xinzweb/ccxp-skills; the old org repo is archived.
# No live tracked file may point at the old slug again. Historical records are exempt:
# dev/JOURNAL, dev/TODO and dev/PARKING keep old PR links and closed-task text on purpose.

load test_helper

@test "no live tracked file references the archived org repo slug" {
  git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1 || skip "needs a git checkout"
  local old_org="Synx-Data-Labs" repo="ccxp-skills"
  run git -C "$REPO_ROOT" grep -InIiE -- "${old_org}.{0,3}${repo}" -- . ':!dev/JOURNAL' ':!dev/TODO' ':!dev/PARKING'
  [ "$status" -eq 1 ] || { echo "stale slug in live files:"; echo "$output"; false; }
}

@test "HUD defaults point at xinzweb/ccxp-skills" {
  grep -q 'HVR_REMOTE_DEFAULT="https://github.com/xinzweb/ccxp-skills.git"' "$REPO_ROOT/hud/scripts/hud-version.sh"
  grep -q "PLUGIN_URL_DEFAULT = 'https://github.com/xinzweb/ccxp-skills'" "$REPO_ROOT/hud/model.ts"
  [ "$(jq -r .repository "$REPO_ROOT/.claude-plugin/plugin.json")" = "https://github.com/xinzweb/ccxp-skills" ]
  [ "$(jq -r .homepage "$REPO_ROOT/.claude-plugin/plugin.json")" = "https://github.com/xinzweb/ccxp-skills#readme" ]
}
