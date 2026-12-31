---
status: Open
estimation: 1
source: self-check 2026-12-31
type: bug
description: "Scripts fail on stock macOS"
---

# T20261231-115790: Scripts fail on stock macOS

## Problem

- Bash 4 features and GNU-only options in scripts that run with the system shell and tools.
- `_docs/doc-impact.sh:87` (medium; still open since 2026-12-30, line as of f95e4da8): On stock macOS bash 3.2 the script cannot use its associative array. When docs are stale it prints only shell errors, no list, and exits 1, so the doc-consistency step of /drive and /pr address fails. The rest of the plugin keeps to bash 3.2.
  - Checked: ran doc-impact.sh under /bin/bash 3.2 with one stale README: 'declare: -A: invalid option', then a syntax error, no list, exit 1
- `ccxp/scripts/epic-status.sh:294` (medium; still open since 2026-12-30, line as of f95e4da8): On a Mac with only the stock bash 3.2 the epic rollup dies instead of degrading: it uses associative arrays and mapfile. Step 1.3c calls it directly and promises it never blocks; the standup shows epics as unavailable. Other scripts in the suite are kept bash 3.2 safe.
  - Checked: ran 'epic-status.sh render' with /bin/bash 3.2 on a one-epic sandbox repo: 'local: -A: invalid option', exit 2; mapfile is also still used.
- `quality-probe/scripts/probe.sh:183` (medium; new): '/check probe' cannot work with the system bash of macOS (3.2): the script uses mapfile, stops with an error and records nothing, although the verb promises exit 0 except for usage or IO errors.
  - Checked: /bin/bash 3.2 on the probe: 'mapfile: command not found', unbound variable, exit 1, no scoreboard. A newer bash earlier in PATH avoids it.
- `quality-probe/scripts/probe.sh:183` (medium; new): On stock macOS (bash 3.2) the quality probe cannot run: it uses mapfile, so it stops with 'command not found' and exit 1 and writes no record. The /drive step before the PR and /check probe then fail, although the probe is documented to exit 0 and only warn. Same class as the known doc-impact fault, in another script (lines 183, 197, 401).
  - Checked: Ran probe.sh under /bin/bash 3.2 on one touched file: 'mapfile: command not found' at line 183, exit 1, no dev/quality written.
- `verify-site/scripts/check-a11y.sh:10` (medium; still open since 2026-12-30, line as of f95e4da8): On stock macOS bash 3.2 the accessibility and responsive checks cannot run (mapfile) and the first-run install fails on an empty array under set -u.
  - Checked: check-a11y.sh and check-responsive.sh still use mapfile, and ensure-deps.sh expands an empty REGISTRY_ARG under set -u; both constructs fail on /bin/bash 3.2. The run is now reported as not checked, not as a pass.
- `verify-site/scripts/check-a11y.sh:10` (medium; new): On a Mac with only the system shell (bash 3.2), the accessibility and responsive checks cannot run ('mapfile' does not exist), so every route is recorded as not checked and /site verify can never pass. Same in check-responsive.sh line 11.
  - Checked: Ran check-a11y.sh and check-responsive.sh under /bin/bash 3.2: 'mapfile: command not found', exit 127 in both; the driver records unchecked routes as failures.
- `verify-site/scripts/ensure-deps.sh:21` (medium; new): On a Mac with only the system shell (bash 3.2), the first /site verify stops before installing anything when NPM_REGISTRY is unset (the normal case): expanding the empty array under 'set -u' is an error. The verb's Prerequisites do not ask for a newer bash.
  - Checked: Ran ensure-deps.sh under /bin/bash 3.2 with NPM_REGISTRY unset and a stand-in npm: 'REGISTRY_ARG[@]: unbound variable', exit 1. The verb's prerequisites name no bash version.
- `labrun-rca/scripts/labrun.sh:232` (medium; still open since 2026-12-30, line as of f95e4da8): On macOS the system sed does not know \b, so '0 failed' / 'no failures' is not removed and counts as a failure word. A recovery message is classed as a failure alert, and /ci alert then acks and posts an RCA in its Slack thread.
  - Checked: The system sed leaves '0 failed' unchanged; 'labrun.sh alert-kind' with that PATH answers 'failure' (exit 0) for both 'all good: 0 failed, no failures' and 'nightly recovered: 0 failed'.
- `eta/scripts/eta.sh:197` (medium; still open since 2026-12-30, line as of f95e4da8): /eta uses GNU-only 'date -d' for both reading the claim time and printing the finish time. On macOS without GNU coreutils it fails for every claimed task ('could not parse start time'). The repo already has a portable date helper (_date/date.sh).
  - Checked: eta.sh still calls date -d; with the macOS system date first on PATH it exits 1 'could not parse start time' (works only with GNU date).
- `biz-review/scripts/biz-review.sh:13` (medium; still open since 2026-12-30, line as of f95e4da8): python3 -I hides per-user packages, so PyYAML installed as the README says (pip install pyyaml, a per-user install on the system Python) is not found. Without yq, /biz review then says the config does not parse, although the config is fine.
  - Checked: biz-review.sh still runs python3 -I; a stand-in module in a sandbox per-user site imports with python3 and not with python3 -I; load_yaml then needs yq and any failure prints 'does not parse'.
- `_taskid/check-orphaned-refs.sh:90` (low; new): The orphaned-reference check cannot run on the stock macOS bash 3.2 (an unused associative array, and mapfile), so every run fails with exit 2, the code documented for a bad base ref; a pre-merge gate wired to it as the README suggests blocks every time.
- `_date/date.sh:118` (low; still open since 2026-12-30, line as of f95e4da8): On macOS `date.sh local-day` accepts an impossible instant such as 31 February and answers with a different day and exit 0, although the script and its README say impossible dates exit 2.

## Wanted

- Each runs under bash 3.2 with BSD tools, or says plainly what it needs.

## Test that is red today

- BATS run with `/bin/bash` on macOS for each named script.
