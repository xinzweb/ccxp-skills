#!/usr/bin/env bats
# Static checks for the /hud config rename and the retro look (no fill, no NO_COLOR fallback) (the TS suites in hud/ need the
# claude-code test runner; these run anywhere with bats).

load test_helper

setup() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
}

@test "/hud setup is gone from the hud mod and its docs" {
  # hud/README.md keeps one migration note naming the old command, so it is excluded.
  run grep -rnE --exclude=README.md '/hud setup|setupCi|withCi|SetupIo|args === .setup.' "$ROOT/hud" "$ROOT/types" "$ROOT/agent-pairing"
  [ "$status" -eq 1 ]
  run grep -nE '/hud setup' "$ROOT/README.md"
  [ "$status" -eq 1 ]
}

@test "the retired setup.ts files no longer exist; configure.ts does" {
  [ ! -e "$ROOT/hud/setup.ts" ]
  [ ! -e "$ROOT/hud/setup.test.ts" ]
  [ -f "$ROOT/hud/configure.ts" ]
}

@test "/hud fill on|off is gone: no subcommand, no withFill, no fill config key" {
  run grep -rnE 'fill on\|off|withFill|DEFAULTS\.fill\b|cfg\.fill\b' "$ROOT/hud/register.tsx" "$ROOT/hud/config.ts" "$ROOT/types/index.d.ts"
  [ "$status" -eq 1 ]
}

@test "register wires the config subcommand; the gray NO_COLOR fallback is gone (NO_COLOR only drops the colour)" {
  grep -q "arg === 'config'" "$ROOT/hud/register.tsx"
  run grep -rnE 'fillStyleFor|themeOf|FILL_BG|fillRow|canFill|plainSegs|alertSegs|FillStyle' "$ROOT/hud" --include=*.ts --include=*.tsx
  [ "$status" -eq 1 ]
}

@test "fillColor is retired: no config key, no default, no dialog question, no gray fallback palette" {
  run grep -rnE 'cfg\.fillColor|DEFAULTS\.fillColor|fillColor:|FILL_DEFAULT|parseFillColor' "$ROOT/hud/register.tsx" "$ROOT/hud/config.ts" "$ROOT/hud/configure.ts" "$ROOT/hud/render.tsx" "$ROOT/hud/fill.ts" "$ROOT/types/index.d.ts"
  [ "$status" -ne 0 ]
  grep -qF "'fillColor'" "$ROOT/hud/show.ts"
}

@test "retro look: amber and green phosphor colours are fixed in fill.ts" {
  grep -qF "RETRO = { amber: '#c08030', green: '#33ff33' }" "$ROOT/hud/fill.ts"
}

@test "config wizard asks whether to show the plugin version and persists version" {
  grep -q "header: 'Version'" "$ROOT/hud/configure.ts"
  grep -q "version: boolean" "$ROOT/types/index.d.ts"
  grep -qE "^  version: true," "$ROOT/hud/config.ts"
}

@test "every \$.env.get in the hud mod takes a literal name, one per ENV_NAMES entry (claude plugin validate)" {
  # The validator rejects a non-literal $.env.get argument (T20261123-137260).
  run grep -rnE --include='*.ts' --include='*.tsx' '\$\.env\.get\((\)|[^'"'"')])' "$ROOT/hud"
  [ "$status" -eq 1 ]
  names=$(sed -n "/^export const ENV_NAMES/,/as const/p" "$ROOT/hud/show.ts" | grep -oE "'[A-Z_]+'")
  [ -n "$names" ]
  for n in $names; do grep -qF "\$.env.get($n)" "$ROOT/hud/register.tsx"; done
}
