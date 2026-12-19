---
status: Done
estimation: 1
source: this conversation, 2026-12-19 (owner request, job 170)
related: T20261219-717122
type: feature
description: One HUD web server per profile showing all live sessions of that profile, not one server per session
claimed_by:
claimed_role:
claimed_session:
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

## TLDR

- **Type**: feature
- **Problem**: `/hud web` serves one session's data and dies with that session, so a profile with several sessions needs several servers.
- **Solution**: one server per profile; the page has one column per live session (registry-driven); the server exits only when no live session of the profile is left.
- Design approved in-conversation 2026-12-19 (owner "yes" to the request above); no separate design PR.

## Context

- The state folder is already per profile: `<profile dir>/state/ccxp-hud-web/` (`hud/scripts/hud-web.sh`, `hw-state-dir`), so work and home never share a pid file.
- The one-per-session assumption lives in three places: `context.json` holds a single session id, `watch_session` follows that id, `/api/hud` runs the helper once (`hud/web/server.py`).
- The session registry rows carry `session`, `label`, `cwd`, `live`, `started_at` (`_session/session.sh` `session_list`, verified by running `list --all --json`).

## Solution

- **State**: `contexts/<session id>.json` per session (written by that session's own `on`, mode 600, only safe names `[A-Za-z0-9._-]`), `first_session` (written when the server is started, never by a later `on`), plus `pid`, `port`, `started`. `context.json` is gone.
- **Page and API**: `/api/hud` answers `{sessions: [{id, label, first, stale, data}], registry, generated_at, stale}`.
  - Sessions are the live registry rows (at most 12), `first_session` first, then registry order (start time).
  - `data` is `hud-data.sh --json` run with that session's context file, else `{cwd: registry cwd, session_id}`; runs in parallel, the whole answer cached about 2 s, the last good answer kept per session (`stale`).
  - The same field allowlist, masking and Host/GET/CORS rules apply per session; `page.js` `renderAll` draws one column per session with text nodes only. Columns, not tabs: no client state, a poll is the whole update.
- **No registry**: an unreadable or empty registry shows the sessions that ran `on` (their context files), so the page is never empty on a healthy server.
- **Ownership**: `on` while running writes this session's context and prints "already running" and the URL; it never changes `first_session`, the pid or the port.
- **Liveness**: every 30 s read the registry; readable, non-empty and nobody live is a miss, two in a row exit and clean all state files; unreadable or empty resets the count. Armed once a live session was seen or `first_session` is non-empty (so a server started with no known session and none live yet is stopped only by `off`, as before).
- **Profiles**: separate state dirs already separate servers. The port is the new part: without `--port`, `on` tries 47615 and the next 9 ports, moving on only when the server reports the port is taken; with `--port` a taken port is an error.
- **Alternatives rejected**:
  - One global server for all profiles: mixes profiles in one page, breaks the no-cross-profile rule.
  - Tabs with client-side selection: needs page state and click handlers for no gain over columns.
  - Per-request helper runs for every session: many tabs times many sessions; the 2 s whole-answer cache keeps it to one run per session per interval.
  - Server-side registry-row `cwd` in the payload: not needed and leaks a path, so only label and short id are shown.
- **SemVer**: MINOR (changed behaviour of an existing skill, no removed command or flag); no `plugin.json` bump here (a bump is its own maintainer PR, guidelines "Release and Versioning"), no release or tag.

## Test plan

- [x] Two live sessions shown, first first, one helper run each, cached (`tests/hud_web.bats`, "two live sessions of the profile are shown").
- [x] First session ends, server stays (`tests/hud_web.bats`, "the first session ending does not stop the server").
- [x] Last session ends, server exits and cleans all its files (`tests/hud_web.bats`, "the last session ending makes the server exit").
- [x] Join and leave without a reload (`tests/hud_web.bats`, "new sessions appear and dead ones disappear").
- [x] Idempotent `on` from another session; unsafe ids not used as paths; port scan; two profiles (`tests/hud_web.bats`, lifecycle block).
- [x] Existing rules: allowlist, masking, Host, GET only, 127.0.0.1 bind, no CORS, escaping (`tests/hud_web.bats` first block, `tests/hud_web_render.bats`).

## Done criteria

- [x] One page, one column per live session, first session first: `tests/hud_web.bats` "two live sessions", `hud/web/page.js` `renderAll`.
- [x] `on` from any session is idempotent and prints the URL: `tests/hud_web.bats` "on from another session of the profile is idempotent".
- [x] Server exits only when no live session of the profile remains; empty or unreadable registry never stops it: `tests/hud_web.bats` liveness block, `hud/web/server.py` `watch_sessions`.
- [x] Profiles separate, no cross-profile data: `tests/hud_web.bats` "two profiles keep separate servers, ports and pages".
- [x] README and HELP updated: `hud/README.md` "Web dashboard", `hud/HELP.md` "web".

## Closed (2026-12-19)

- Shipped in the PR that closes this task (see the PR list for `t20261219-320805-hud-web-per-profile`): `hud/web/server.py`, `hud/web/page.js`, `hud/web/index.html`, `hud/scripts/hud-web.sh`, tests in `tests/hud_web.bats` and `tests/hud_web_render.bats`, docs in `hud/README.md` and `hud/HELP.md`.
- Met: all done criteria above (37 bats tests green locally, a smoke run on a test port).
- External: the owner updates the plugin and runs `/hud web off` then `/hud web on` once (an old per-session server keeps its old behaviour until restarted).
- Quality regression (shellcheck_info,max_fn_lines,file_loc): the feature adds about 220 lines to the server and the lifecycle script (per-session contexts, registry-driven sessions, port scan); the info-level shellcheck note is the pre-existing `source` that shellcheck cannot follow, and no function was split because each new one is a single-purpose helper.

## Skills invoked

- TDD (`ccxp-skills:tdd`): partly, tests were written alongside the change and all ran green before the PR
- Verification (`ccxp-skills:verification-before-completion`): yes, full bats run for the touched files, shellcheck, a smoke run, doc-impact
- Diagnosing bugs (`ccxp-skills:diagnosing-bugs`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): see the PR
