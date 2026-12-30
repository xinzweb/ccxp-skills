"""A stub Ollama on loopback for tests (T20261223-166071). No model, no network.

Usage: python3 local_stub_ollama.py <folder>   serves <folder>/{version,tags,ps,show}.json as /api/{version,tags,ps,show},
writes its port to <folder>/port, one "METHOD path" line per request to <folder>/requests and each /api/generate body to
<folder>/loads. A load puts the model in ps.json, with the asked context (or <folder>/load_ctx, to ignore the request).

/api/chat (T20261225-413950): each body goes to <folder>/chats; the k-th request gets line k of <folder>/replies (the last
line again after that). A line is a JSON string (the message text) or an object laid over the reply ({"status": 500} is an
HTTP error). <folder>/pressure_after, if there, is copied to <folder>/../bin/pressure after a request, and
<folder>/pages_after to <folder>/../bin/pages.

Memory (T20261227-136118): a loaded model has the size in <folder>/load_size (else 1000 bytes), and each chat adds the bytes
in <folder>/grow to it. A /api/generate with keep_alive 0 unloads; <folder>/pages_after_unload is then copied to
<folder>/../bin/pages.
"""
import http.server
import json
import os
import sys

FOLDER = sys.argv[1]


class Handler(http.server.BaseHTTPRequestHandler):
    def load(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        with open(os.path.join(FOLDER, "loads"), "a") as fh:
            fh.write(json.dumps(body, sort_keys=True) + "\n")
        if body.get("keep_alive") == 0:
            with open(os.path.join(FOLDER, "ps.json"), "w") as fh:
                json.dump({"models": []}, fh)
            low = os.path.join(FOLDER, "pages_after_unload")
            if os.path.isfile(low):
                with open(low) as src, open(os.path.join(FOLDER, "..", "bin", "pages"), "w") as dst:
                    dst.write(src.read())
            return
        context = (body.get("options") or {}).get("num_ctx", 262144)
        forced = os.path.join(FOLDER, "load_ctx")
        if os.path.isfile(forced):
            context = int(open(forced).read())
        with open(os.path.join(FOLDER, "ps.json"), "w") as fh:
            json.dump({"models": [{"name": body["model"], "size": self.number("load_size", 1000), "context_length": context,
                                  "expires_at": "2099-01-01T00:00:00.123456789-06:00"}]}, fh)

    def number(self, name, default):
        path = os.path.join(FOLDER, name)
        if not os.path.isfile(path):
            return default
        with open(path) as fh:
            return int(fh.read())

    def grow(self):
        path = os.path.join(FOLDER, "ps.json")
        with open(path) as fh:
            held = json.load(fh)
        for model in held["models"]:
            model["size"] += self.number("grow", 0)
        with open(path, "w") as fh:
            json.dump(held, fh)

    def chat(self):
        with open(os.path.join(FOLDER, "chats"), "a+") as fh:
            fh.write(json.dumps(json.loads(self.rfile.read(int(self.headers["Content-Length"])))) + "\n")
            fh.seek(0)
            count = len(fh.read().splitlines())
        with open(os.path.join(FOLDER, "replies")) as fh:
            lines = fh.read().splitlines()
        line = json.loads(lines[min(count, len(lines)) - 1])
        reply = {"message": {"content": line if isinstance(line, str) else ""}, "done_reason": "stop",
                 "prompt_eval_count": 100, "eval_count": 10}
        status = 200
        if isinstance(line, dict):
            status = line.pop("status", 200)
            reply.update(line)
        if self.number("grow", 0):
            self.grow()
        for reading in ("pressure", "pages"):
            after = os.path.join(FOLDER, reading + "_after")
            if os.path.isfile(after):
                with open(after) as src, open(os.path.join(FOLDER, "..", "bin", reading), "w") as dst:
                    dst.write(src.read())
        body = json.dumps(reply).encode()
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/api/chat":
            with open(os.path.join(FOLDER, "requests"), "a") as fh:
                fh.write("%s %s\n" % (self.command, self.path))
            return self.chat()
        if self.path == "/api/generate":
            self.load()
        with open(os.path.join(FOLDER, "requests"), "a") as fh:
            fh.write("%s %s\n" % (self.command, self.path))
        name = os.path.join(FOLDER, self.path.rsplit("/", 1)[-1] + ".json")
        found = self.path.startswith("/api/") and os.path.isfile(name)
        body = open(name, "rb").read() if found else b"{}"
        self.send_response(200 if found or self.path == "/api/generate" else 404)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_POST = do_GET

    def log_message(self, *args):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(os.path.join(FOLDER, "port.tmp"), "w") as fh:
    fh.write(str(server.server_address[1]))
os.replace(os.path.join(FOLDER, "port.tmp"), os.path.join(FOLDER, "port"))
server.serve_forever()
