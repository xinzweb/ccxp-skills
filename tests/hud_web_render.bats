#!/usr/bin/env bats
# Escaping test for the HUD web page (T20261219-717122): hud/web/page.js builds the page from the JSON with createElement and
# textContent only. Data is never parsed as HTML.

load test_helper

PAGE="$REPO_ROOT/hud/web/page.js"

@test "page.js never uses an HTML-parsing sink" {
  run grep -nE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function|srcdoc' "$PAGE"
  [ "$status" -ne 0 ]
}

@test "render escapes hostile text: every value lands in a text node and no element is built from data" {
  command -v node >/dev/null || skip "node not installed"
  run node "$REPO_ROOT/tests/fixtures/hud_web_render_check.js" "$PAGE"
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [[ "$output" == *"ok"* ]]
}
