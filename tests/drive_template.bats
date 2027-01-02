#!/usr/bin/env bats
# drive/SKILL.md Phase 3.1: the implementer gets the approved design (T20261231-959746).

load test_helper

@test "drive template gives the approved design file to the implement, test and verify stages" {
  block="$(awk '/^```js$/{f=1;next} /^```$/{f=0} f' "$REPO_ROOT/drive/SKILL.md")"
  [[ "$block" == *"const DESIGN = "* ]]
  [ "$(grep -c '${DESIGN}' <<<"$block")" -eq 3 ]
  [[ "$block" != *"<one-line goal>"* ]]
  [[ "$block" != *"phase('Design')"* ]]
}
