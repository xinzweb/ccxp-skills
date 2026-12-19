---
status: In Progress
estimation: 1
source: this conversation, 2026-12-19 (owner request, job 170)
related: T20261219-717122
type: feature
description: One HUD web server per profile showing all live sessions of that profile, not one server per session
claimed_by: cc1-50ac6891:ae7d9d5d15a989fa
claimed_role: interactive
claimed_session: 2bcc17df
scheduled: 2026-12-14
---

# T20261219-320805: HUD web: one server per profile, a tab per live session

## Problem

- **Type**: feature
- `/hud web` (T20261219-717122, [PR #741](https://github.com/xinzweb/ccxp-skills/pull/741) plus bfb2a2f9) is merged: a local read-only HUD page, `/hud web on|off|status|open`, port 47615, 127.0.0.1 only.
- Its liveness check follows only the one session that ran `on` (every 30 s, exit after two misses), and its data is that one session's.
- Goal: one web app per profile showing all live sessions of that profile, not one app per session.
- Page: one tab or column per live session of the profile (from `session.sh list --all --json`), the session that ran `on` first.
  - Each session's data comes from `hud-data.sh` run for that session, cached about 2 s so many tabs cost one run.
  - New sessions appear and dead ones disappear without a reload.
- Ownership: the server belongs to the profile, not the session that started it.
  - `/hud web on` from any session of the profile is idempotent (already running: say so and print the URL).
- Liveness: the server exits only when no live session of that profile remains (two misses in a row, as now).
  - An unreadable or empty registry never stops it; it must not exit because the session that started it ended.
- Different profiles (work vs home) keep separate servers and ports; no cross-profile data in one page.
- Keep all existing rules: 127.0.0.1 only with no way to widen it, GET only, Host-header check, no CORS, field allowlist, token masking, text nodes only.
- Tests, including: two sessions shown, first session ends and the server stays, last session ends and the server exits and cleans its files.
- Update `hud/README.md`, `hud/HELP.md` and this task's design section.
- SemVer: MINOR at most (owner decision d100000184); no release, no version bump beyond what the repo rules require for a feature PR, no tag.
