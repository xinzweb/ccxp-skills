#!/usr/bin/env bats
# Guard for /hud help legend (T20261216-143335): every glyph drawn by hud/model.ts is in the one legend table, hud/legend.ts.
# The TS suites in hud/ need the claude-code test runner; this runs anywhere with bats and python3.

load test_helper

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

# Every non-ASCII character of hud/model.ts outside comments (string literals and \u{...} escapes), one per line.
model_glyphs() {
  python3 - "$ROOT/hud/model.ts" <<'PY'
import re, sys
s = open(sys.argv[1], encoding='utf8').read()
s = re.sub(r'/\*[\s\S]*?\*/', '', s)
s = re.sub(r'(?m)^\s*//.*$', '', s)
s = re.sub(r'(?m)\s//\s.*$', '', s)
out = {ch for ch in s if ord(ch) > 127}
for m in re.finditer(r'\\u\{([0-9A-Fa-f]+)\}', s):
    out.add(chr(int(m.group(1), 16)))
out.discard('\ufe0f')
for ch in sorted(out):
    print(ch)
PY
}

# The glyph column of the table: the first argument of every e('glyph', 'meaning', 'example') row, one character per line.
legend_glyphs() {
  python3 - "$ROOT/hud/legend.ts" <<'PY'
import re, sys
s = open(sys.argv[1], encoding='utf8').read()
out = set()
for m in re.finditer(r"(?m)^\s*e\('((?:[^'\\]|\\.)*)',", s):
    out.update(m.group(1))
out.discard('\ufe0f')
for ch in sorted(out):
    print(ch)
PY
}

@test "every glyph literal used in hud/model.ts is the glyph of a row in hud/legend.ts" {
  glyphs=$(model_glyphs)
  [ -n "$glyphs" ]
  listed=$(legend_glyphs)
  [ -n "$listed" ]
  while IFS= read -r g; do
    printf '%s\n' "$listed" | grep -qxF -- "$g" || { echo "glyph missing from the legend table: $g ($(printf '%s' "$g" | od -An -tx1 | tr -d ' \n'))"; false; }
  done <<< "$glyphs"
}

@test "the legend is one table in hud/legend.ts and help.ts prints it for the legend topic" {
  grep -qF 'export const LEGEND' "$ROOT/hud/legend.ts"
  grep -qF 'legendText()' "$ROOT/hud/help.ts"
}

@test "HELP.md lists the legend topic" {
  grep -qE '^## legend( \||$)' "$ROOT/hud/HELP.md"
}
