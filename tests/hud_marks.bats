#!/usr/bin/env bats
# One pair of marks in the whole HUD (T20261226-246737): success or done is a plain tick, failure a plain cross, one text
# column each; no boxed emoji and no other tick or cross. The TS suites in hud/ check what is drawn; this reads the sources
# and runs anywhere with bats and python3.

load test_helper

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

# Every place the HUD draws or describes a mark (the tests themselves name the banned characters and are left out).
hud_files() {
  find "$ROOT/hud" -type f \( -name '*.ts' -o -name '*.tsx' -o -name '*.js' -o -name '*.py' -o -name '*.html' -o -name '*.sh' -o -name '*.md' \) \
    ! -name '*.test.ts' ! -name '*.test.tsx'
}

# find_chars FILE... : lines of a file that hold a boxed or another tick or cross
find_chars() {
  python3 - "$@" <<'PY'
import sys
banned = "\u2705\u274c\u274e\u2714\u2716\u2718\u2611\u2612\u2715\U0001f5f8\U0001f5f4"
for path in sys.argv[1:]:
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        if any(ch in line for ch in banned) or "\u2713\ufe0f" in line or "\u2717\ufe0f" in line:
            print("%s:%d: %s" % (path, number, line.strip()[:120]))
PY
}

# code_lines FILE: the file without its comments
code_lines() {
  python3 - "$1" <<'PY'
import re, sys
s = open(sys.argv[1], encoding="utf-8").read()
s = re.sub(r"/\*[\s\S]*?\*/", "", s)
s = re.sub(r"(?m)^\s*//.*$", "", s)
print(re.sub(r"(?m)\s//\s.*$", "", s))
PY
}

@test "no boxed emoji mark and no other tick or cross anywhere in the HUD, its help, legend and README" {
  local files
  mapfile -t files < <(hud_files)
  [ "${#files[@]}" -gt 10 ]
  run find_chars "${files[@]}"
  [ "$status" -eq 0 ]
  [ -z "$output" ] || { echo "$output"; false; }
}

@test "the code writes each mark once: one constant in the model, one in the web page" {
  local f mark
  for mark in ✓ ✗; do
    for f in hud/model.ts hud/web/page.js; do
      [ "$(code_lines "$ROOT/$f" | grep -o -e "$mark" | wc -l | tr -d ' ')" = 1 ] || { echo "$mark is not written exactly once in $f"; false; }
    done
    for f in hud/render.tsx hud/fill.ts hud/register.tsx hud/config.ts hud/show.ts hud/help.ts; do
      ! code_lines "$ROOT/$f" | grep -q -e "$mark" || { echo "$mark in $f"; false; }
    done
  done
}

@test "the HUD README says it: no red is about text, the marks are green and red" {
  grep -qF 'No red is about text' "$ROOT/hud/README.md"
}
