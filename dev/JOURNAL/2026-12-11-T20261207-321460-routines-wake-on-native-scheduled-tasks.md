---
status: Done
estimation: 1
type: spike
source: follow-up of T20261207-306853 (dev/docs/2026-12-08-ccxp-best-practice-research.md), 2026-12-08
related: T20261207-306853, E2
---

# T20261207-321460: Spike: routine wake on native scheduled tasks

## Problem

- **Type**: spike
- Routines (`routines.default.yml`, `routine-due.sh`) run when the persona wakes. Claude Code has cloud routines, desktop scheduled tasks and session `/loop`.
- Question: can a native scheduled task start each routine, so the persona wake and `routine-due.sh` go away? Check machine-needs (local repos, profile dir), plan limits and the preview status.
- Source report: `dev/docs/2026-12-08-ccxp-best-practice-research.md` (check the cited page again first; several features are research previews).
- Done looks like: a short written result (keep, adopt or drop) with a test or demo, and a follow-up implementation task if adopted.

## Closed (2026-12-11)

- Result: `dev/docs/2026-12-11-native-scheduled-tasks-spike.md`. Drop as a replacement: cloud tasks lack the profile dir, local `gh`/1Password and repos and are a research preview with a 1-hour floor; desktop tasks need the app open and awake and cannot express once-per-week or the shared claim; `/loop` expires after 30 days. Keep `routine-due.sh` and the persona wake. Cloud trigger for read-only CI RCA noted for T20261207-514966.
- Demo and test: `agent-pairing/scripts/routine-native-plan.sh` (dry run, creates nothing) with `tests/routine_native_plan.bats`, 6 tests green.
- Follow-up: none (nothing adopted).
- Docs checked: routines, scheduled-tasks and desktop-scheduled-tasks pages.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no, spike prototype with tests alongside
- Verification (`ccxp-skills:verification-before-completion`): yes, tests run fresh
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no
- Receiving code review: pending PR review
