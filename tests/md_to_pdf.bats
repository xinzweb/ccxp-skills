#!/usr/bin/env bats
# md-to-pdf/SKILL.md: a PDF it would overwrite is copied first (T20261231-959746).

load test_helper

@test "md-to-pdf keeps a copy of a PDF it would overwrite and names it" {
  grep -q 'cp -p "<output>.pdf" "<output>.before-<YYYYmmdd-HHMMSS>.pdf"' "$REPO_ROOT/md-to-pdf/SKILL.md"
}
