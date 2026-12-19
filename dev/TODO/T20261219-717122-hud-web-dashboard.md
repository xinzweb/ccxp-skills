---
status: In Progress
estimation: 1
type: feature
source: this conversation, 2026-12-19 (owner request, job 1353)
description: Local read-only live web page of the HUD, started and stopped by /hud web
claimed_by: cc1-9f320372:afb5d3fd2a4d94ef
claimed_role: interactive
claimed_session: 6dc8b215
scheduled: 2026-12-14
---

# T20261219-717122: HUD web dashboard: local read-only live page, started and stopped by /hud web

## Problem

- **Type**: feature
- Owner asked: "can you display hud here in the claude.ai website?", then "我需要 实时的更新", then "798 build this small webapp on my local machine, and let's the ccxp hud skill be able spring up a webapp, or shut it down, thoughts?"
- A claude.ai page cannot reach this Mac, so the HUD needs a small local, read-only, live web page that `/hud` can start and stop.
- Done looks like: `/hud web on|off|status|open` works, the page refreshes about every 2 s, and the tests and docs are in.

## Design decisions

- **Runtime and data**
  - Server under `hud/web/`, dependency-free, on a runtime the plugin already requires: python3 stdlib `http.server` (25 scripts use python3; bash and jq are everywhere; node is used by 15; no installs, no npm).
  - Serves one HTML page and a JSON endpoint; the page polls about every 2 s and shows what `/hud details` shows: this session's ledger (running jobs, Next items, Parked), CI, queue, autopilot (state, 24h progress, dop, stalled), usage and repo identity.
  - Reuses `hud/scripts/hud-data.sh --json`; the stdin context (`cwd`, `session_id`, `ci`, ...) is handed over by the mod at `on` time and stored in the state dir, mode 600. The helper's answer is cached about 2 s so many tabs cost one run.
- **Security (hard rules)**
  - Bind 127.0.0.1 only; no flag, config key or env var widens it (LAN or Tailscale exposure is out of scope until the owner asks).
  - GET only; reject a Host header that is not `127.0.0.1:<port>` or `localhost:<port>` (DNS-rebinding guard); no CORS headers.
  - Allowlist of fields; never tokens, env values or file contents; a context-file path is shown as text only, never read; token-like strings are masked; all text in the page is escaped (no innerHTML of data).
- **Lifecycle via the HUD skill**
  - `/hud web on [--port N]`, `off`, `status`, `open` (prints the URL and opens the default browser); HUD argument list, `hud/README.md` and `hud/HELP.md` updated, help tests stay green.
  - State in `<profile dir>/state/ccxp-hud-web/` (pid file, port file, mode 600; honours `CLAUDE_CONFIG_DIR`).
  - `on` starts detached, waits for a health check, prints URL and pid, and is idempotent; fixed documented default port, `--port` if taken.
  - `off` stops only the process named in its own pid file after checking its command line is this server; a stale pid file is just cleaned; `status` prints running or stopped, URL, pid, uptime.
  - No idle timeout (owner, 2026-12-19: "no need to self-quit, but it will detect if the session is alive. if the session is no longer alive, then it will also shutdown"). The server reads the owning session id from the context file written at `on` (the session that ran `/hud web on`) and every 30 s asks the repo's session registry (`_session/session.sh list --all --json`, the `live` flag: pid alive and start time matches) whether that session is live. A session that is missing or not live on two checks in a row makes the server exit and remove its pid, port and context files. An unreadable or empty registry counts as unknown and never stops it. With no session id known, `on` says so and the server runs without liveness checking (stop it with `/hud web off`).
  - Running `on` again from another session rewrites the context file (session id and working directory), so that session now owns the server; the server rereads the file at every liveness check and helper run.
  - The server never restarts itself and never touches another process.
- **Tests first**: routes and field allowlist, Host rejection, 127.0.0.1-only bind, lifecycle on/off/status/idempotence/stale pid (test port, temp state dir), and an escaping test for the page's render code.
- **Boundaries**: no change to the installed plugin cache; no long-running server for the owner; smoke tests use a test port and are stopped afterwards; real use starts after merge, when the owner updates the plugin and runs `/hud web on`.
- **SemVer** (owner decision d100000184: "adding new commands, changing behavior of an existing skills doesn't count as breaking changes"): MINOR at most, never MAJOR. No release, tag or publish.
