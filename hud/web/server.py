#!/usr/bin/env python3
"""ccxp-hud web dashboard server (T20261219-717122).

A tiny, read-only, local web page of the HUD. Standard library only.

  - Binds 127.0.0.1 and nothing else: there is no option, setting or variable that changes the address.
  - GET only. A request whose Host header is not 127.0.0.1:<port> or localhost:<port> is refused (DNS-rebinding guard).
  - No CORS headers. Responses carry a restrictive Content-Security-Policy.
  - /api/hud is built from hud/scripts/hud-data.sh --json through an allowlist of fields; anything else the helper
    prints is dropped, and token-like strings are masked. The helper's answer is cached for a couple of seconds, so
    any number of open tabs costs one helper run per interval.
  - One server per profile, one column per live session of that profile. The session registry (_session/session.sh
    list --all --json, cached about 2 s) names the live sessions; each one's data is hud-data.sh run for that
    session (its own context file contexts/<session id>.json when it ran `on`, else its registry cwd). The session
    that ran `on` first (file first_session) comes first.
  - Liveness (no idle timeout): every --check-interval seconds the registry is read. Readable, non-empty and no
    live session on two checks in a row: the server exits and removes its state files. An unreadable or empty
    registry means "unknown" and never stops it. The server belongs to the profile, so the session that started it
    ending does not stop it while another session of the profile is live. Checking starts once a live session was
    seen or `on` named one (first_session).
  - Never restarts itself and never signals any other process.

State directory (given with --state-dir): pid, port, started, first_session, contexts/<session id>.json (mode 600).
"""
import argparse
import atexit
from concurrent.futures import ThreadPoolExecutor
import json
import os
import re
import signal
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
DEFAULT_PORT = 47615
LOOPBACK = "127.0.0.1"
MAX_STR = 300
HELPER_TIMEOUT = 8
SESSION_TIMEOUT = 10
DEAD_STRIKES = 2
MAX_SESSIONS = 12
SAFE_ID = re.compile(r"^[A-Za-z0-9._-]{1,128}$")

# ---- allowlist --------------------------------------------------------------------------------------------------------
# A spec is a dict (object), a one-element list (array of that spec) or None (any scalar). Anything not named is dropped.
SPEC = {
    "repo": None, "repo_slug": None, "branch": None, "head": None, "dirty": None, "gh_account": None, "worktree": None,
    "task_id": None, "task_title": None, "active_repo": None, "anchor_chip": None, "last_input_at": None,
    "behind": {"behind": None, "ahead": None, "base": None},
    "queue": {"total": None, "ready": None, "blocked": None, "epic": None, "claimed": None, "apclaimed": None,
              "needs": None, "source": None, "branch": None},
    "ledger": {"running": [{"job": None, "title": None}], "queued": None, "parked": [{"id": None}], "next_job": None,
               "lifetime_jobs": None, "updated_at": None, "md": None},
    "ci": {"state": None, "at": None, "eta": None, "repo": None},
    "nightly": {"red": None, "green": None, "strip": None},
    "autopilot": {"status": None, "elapsed_hr": None, "requested_hr": None, "stuck": None, "cycle": None,
                  "last_outcome": None, "last_task": None, "stuck_reason": None, "stop_reason": None, "merged": None,
                  "next_wake_at": None, "busy": None, "current_task": None, "busy_slots": None, "busy_routine": None,
                  "stats": {"has_history": None, "approx": None, "merged_24h": None, "cycles_24h": None,
                            "avg_merged_24h": None, "trend": None}},
    "ap_config": {"max_dop": None, "reserved_slots": None, "source": None, "file": None},
    "usage_mode": {"mode": None, "windows": [{"label": None, "known": None, "used": None, "rate_pct_h": None,
                                                "runout_h": None, "unlimited": None}]},
    "plugin": {"installed": None, "latest": None},
    "local": {"up": None, "model": None, "memory": None, "others": None, "pressure": None,
              "running": [{"job": None, "title": None, "minutes": None}],
              "queued": [{"job": None, "title": None, "minutes": None}],
              "done_today": None, "failed_today": None, "tokens_today": None, "failed_recent": None},
}

_MASKS = [
    re.compile(r"(?i)\b(?:gh[pousr]_|github_pat_|xox[abprs]-|sk-|akia|aiza|glpat-|npm_|op_)[A-Za-z0-9_\-]{8,}"),
    re.compile(r"(?i)\bbearer\s+\S+"),
    re.compile(r"\b[A-Za-z0-9_]{32,}\b"),
]
_KEYVAL = re.compile(r"(?i)\b(token|secret|password|passwd|api[_-]?key|authorization)(\s*[=:]\s*)\S+")


def mask(text):
    """Token-like strings become ***, and a string is cut at MAX_STR characters."""
    text = _KEYVAL.sub(lambda m: m.group(1) + m.group(2) + "***", text)
    for rx in _MASKS:
        text = rx.sub("***", text)
    return text if len(text) <= MAX_STR else text[: MAX_STR - 3] + "..."


def pick(spec, value):
    """The part of value the spec names, with every string masked; None when nothing of it is allowed."""
    if spec is None:
        if isinstance(value, bool) or isinstance(value, (int, float)):
            return value
        if isinstance(value, str):
            return mask(value)
        return None
    if isinstance(spec, list):
        if not isinstance(value, list):
            return None
        out = [pick(spec[0], v) for v in value[:50]]
        return [v for v in out if v is not None]
    if isinstance(spec, dict):
        if not isinstance(value, dict):
            return None
        out = {}
        for key, sub in spec.items():
            if key in value:
                got = pick(sub, value[key])
                if got is not None:
                    out[key] = got
        return out
    return None


def build_payload(helper_json):
    return pick(SPEC, helper_json) or {}


# ---- state ------------------------------------------------------------------------------------------------------------
def registry(timeout=SESSION_TIMEOUT):
    """('ok', rows) when the session registry (session.sh list --all --json) is readable and non-empty, else ('unknown', [])."""
    script = ROOT / "_session" / "session.sh"
    try:
        res = subprocess.run(["bash", str(script), "list", "--all", "--json"], capture_output=True, timeout=timeout)
        rows = json.loads(res.stdout.decode("utf-8", "replace"))
    except (OSError, ValueError, subprocess.SubprocessError):
        return "unknown", []
    if not isinstance(rows, list) or not rows:
        return "unknown", []
    return "ok", [r for r in rows if isinstance(r, dict) and isinstance(r.get("session"), str)]


class App:
    def __init__(self, state_dir, helper, cache_ttl, port):
        self.state_dir = Path(state_dir)
        self.helper = helper
        self.cache_ttl = cache_ttl
        self.port = port
        self.lock = threading.Lock()
        self.cached_at = 0.0
        self.cached = None
        self.last_good = {}
        self.index = (HERE / "index.html").read_bytes()
        self.script = (HERE / "page.js").read_bytes()

    @property
    def contexts_dir(self):
        return self.state_dir / "contexts"

    def read_context(self, key):
        """The context file one session handed over at `on` ({} when none; key must be a safe file stem)."""
        if not SAFE_ID.match(key or ""):
            return {}
        try:
            data = json.loads((self.contexts_dir / f"{key}.json").read_text())
            return data if isinstance(data, dict) else {}
        except (OSError, ValueError):
            return {}

    def first_session(self):
        try:
            return (self.state_dir / "first_session").read_text().strip()
        except OSError:
            return ""

    def context_keys(self):
        try:
            return sorted(p.stem for p in self.contexts_dir.glob("*.json") if SAFE_ID.match(p.stem))
        except OSError:
            return []

    def targets(self):
        """[(key, label, context)] for the page: the live sessions of this profile, the first one first. With no readable
        registry, the sessions that ran `on` (their context files) stand in."""
        state, rows = registry()
        first = self.first_session()
        out = []
        if state == "ok":
            for row in rows:
                if row.get("live") is not True or row.get("child_of"):
                    continue  # a nested claude joins its parent's anchor: one column per anchor, not per child
                sid = row["session"]
                ctx = dict(self.read_context(sid))
                ctx["session_id"] = sid
                if not isinstance(ctx.get("cwd"), str) and isinstance(row.get("cwd"), str):
                    ctx["cwd"] = row["cwd"]
                label = row.get("label") if isinstance(row.get("label"), str) and row.get("label") else sid[:8]
                out.append((sid, label, ctx))
        else:
            for key in self.context_keys():
                ctx = self.read_context(key)
                sid = ctx.get("session_id") if isinstance(ctx.get("session_id"), str) else ""
                out.append((sid or key, (sid or key)[:8], ctx))
        out.sort(key=lambda t: 0 if first and t[0] == first else 1)  # stable: registry order otherwise
        return state, out[:MAX_SESSIONS]

    def run_helper(self, ctx):
        cwd = ctx.get("cwd") if isinstance(ctx.get("cwd"), str) and os.path.isdir(ctx.get("cwd")) else None
        try:
            res = subprocess.run(["bash", self.helper, "--json"], input=json.dumps(ctx).encode(), capture_output=True,
                                 timeout=HELPER_TIMEOUT, cwd=cwd)
            data = json.loads(res.stdout.decode("utf-8", "replace"))
            if res.returncode == 0 and isinstance(data, dict) and data:
                return build_payload(data)
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
        return None

    def payload(self):
        with self.lock:
            now = time.time()
            if self.cached is not None and now - self.cached_at < self.cache_ttl:
                return self.cached
            state, targets = self.targets()
            with ThreadPoolExecutor(max_workers=max(1, len(targets))) as pool:
                fresh = list(pool.map(lambda t: self.run_helper(t[2]), targets))
            first = self.first_session()
            sessions = []
            for (key, label, _), got in zip(targets, fresh):
                if got is not None:
                    self.last_good[key] = got
                data = got if got is not None else self.last_good.get(key, {})
                sessions.append({"id": mask(key)[:8], "label": mask(label), "first": bool(first) and key == first,
                                 "stale": got is None, "data": data})
            keep = {t[0] for t in targets}
            self.last_good = {k: v for k, v in self.last_good.items() if k in keep}
            body = {"sessions": sessions, "registry": state, "generated_at": int(now),
                    "stale": any(s["stale"] for s in sessions)}
            self.cached = json.dumps(body).encode()
            self.cached_at = now
            return self.cached


# ---- http -------------------------------------------------------------------------------------------------------------
def make_handler(app):
    allowed_hosts = {f"{LOOPBACK}:{app.port}", f"localhost:{app.port}"}

    class Handler(BaseHTTPRequestHandler):
        server_version = "ccxp-hud-web"
        sys_version = ""

        def log_message(self, *args):  # silent: no request log, nothing to leak
            pass

        def _send(self, code, body=b"", ctype="text/plain; charset=utf-8", extra=None):
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Content-Type-Options", "nosniff")
            self.send_header("Referrer-Policy", "no-referrer")
            self.send_header("Content-Security-Policy",
                             "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'")
            for k, v in (extra or {}).items():
                self.send_header(k, v)
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        def do_GET(self):
            if self.headers.get("Host") not in allowed_hosts:
                return self._send(403, b"forbidden host\n")
            path = urlsplit(self.path).path
            if path in ("/", "/index.html"):
                return self._send(200, app.index, "text/html; charset=utf-8")
            if path == "/page.js":
                return self._send(200, app.script, "text/javascript; charset=utf-8")
            if path == "/healthz":
                return self._send(200, b"ok\n")
            if path == "/api/hud":
                return self._send(200, app.payload(), "application/json; charset=utf-8")
            return self._send(404, b"not found\n")

        def _not_get(self):
            self._send(405, b"GET only\n", extra={"Allow": "GET"})

        do_POST = do_PUT = do_DELETE = do_PATCH = do_OPTIONS = do_HEAD = _not_get

    return Handler


# ---- liveness ---------------------------------------------------------------------------------------------------------
def live_state():
    """'live' (some session of this profile is live), 'none' (registry readable, nobody live) or 'unknown'."""
    state, rows = registry()
    if state != "ok":
        return "unknown"
    return "live" if any(r.get("live") is True for r in rows) else "none"


def watch_sessions(app, httpd, interval):
    armed = bool(app.first_session())
    strikes = 0
    while True:
        time.sleep(interval)
        got = live_state()
        if got == "live":
            armed, strikes = True, 0
        elif got == "none" and armed:
            strikes += 1
        else:
            strikes = 0
        if strikes >= DEAD_STRIKES:
            httpd.shutdown()
            return


# ---- state files ------------------------------------------------------------------------------------------------------
def write_private(path, text):
    fd = os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)


def cleanup(state_dir):
    """Remove the state files, but only while the pid file is still ours (never a successor's)."""
    try:
        if (state_dir / "pid").read_text().strip() != str(os.getpid()):
            return
    except OSError:
        return
    for name in ("pid", "port", "started", "first_session"):
        try:
            (state_dir / name).unlink()
        except OSError:
            pass
    try:
        for f in (state_dir / "contexts").glob("*.json"):
            f.unlink()
        (state_dir / "contexts").rmdir()
    except OSError:
        pass


def main(argv=None):
    ap = argparse.ArgumentParser(description="ccxp-hud web dashboard (127.0.0.1 only)")
    ap.add_argument("--port", type=int, default=DEFAULT_PORT)
    ap.add_argument("--state-dir", required=True)
    ap.add_argument("--helper", default=str(ROOT / "hud" / "scripts" / "hud-data.sh"))
    ap.add_argument("--check-interval", type=float, default=30.0)
    ap.add_argument("--cache-ttl", type=float, default=2.0)
    args = ap.parse_args(argv)
    if not 1024 <= args.port <= 65535:
        print(f"ccxp-hud web: port {args.port} is not in 1024-65535", file=sys.stderr)
        return 2

    state_dir = Path(args.state_dir)
    state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    app = App(state_dir, args.helper, args.cache_ttl, args.port)
    try:
        httpd = ThreadingHTTPServer((LOOPBACK, args.port), make_handler(app))
    except OSError as err:
        print(f"ccxp-hud web: cannot listen on {LOOPBACK}:{args.port} ({err.strerror or err})", file=sys.stderr)
        return 3
    httpd.daemon_threads = True
    try:
        os.setsid()  # detach from the caller's process group, so a signal to the launcher never reaches us
    except OSError:
        pass
    write_private(state_dir / "pid", f"{os.getpid()}\n")
    write_private(state_dir / "port", f"{args.port}\n")
    write_private(state_dir / "started", f"{int(time.time())}\n")
    atexit.register(cleanup, state_dir)

    def stop(*_):
        threading.Thread(target=httpd.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    threading.Thread(target=watch_sessions, args=(app, httpd, args.check_interval), daemon=True).start()
    try:
        httpd.serve_forever()
    finally:
        httpd.server_close()
        cleanup(state_dir)
    return 0


if __name__ == "__main__":
    sys.exit(main())
