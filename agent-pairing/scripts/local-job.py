#!/usr/bin/env python3
"""local-job: a read-only job on a local Ollama model, outside the usage-mode job cap (T20261223-166071).

  local-job.py run --kind <kind> [--dir <folder>] [--title <t>] [--expect <n>] [--timeout <s>] [--wait <s>]
                   [--form places] [--second] [--for <n> --checks <file>]       question on stdin
  local-job.py run --kind picture --file <image>... [--answer yes-no|value]      one question per stdin line
  local-job.py run --kind batch --file <text>... [--piece-bytes <n>] [--expect <n>]   what to extract on stdin
                   [--only <n,n>]     only those pieces of the same files again (the missing_pieces of a run)
  local-job.py room <GB>      the gate before any heavy local program: exit 0 when it fits by the sum now, else 9
  local-job.py on picture|batch     exit 0 when that kind is switched on, 10 when not (says why)
  local-job.py reset picture|batch|scout|firstpass|code|route    start its self-watch over (after the fault was fixed)
  local-job.py measure --use <use> --case <word> --with <tokens> --without <tokens>   one task done both ways
  local-job.py measured       Claude tokens with and without the lane, per use ("not measured" where not)
  local-job.py check          prove the configured lane is local (URL, model, fence) without starting a session
  local-job.py fence-check    macOS: the fence holds, and the probe notices an open one (no model, no Ollama)
  local-job.py hud-probe      for the HUD: is Ollama up, what is in memory (GET /api/version and /api/ps only)
  local-job.py hud-jobs       for the HUD: the local jobs from the records (numbers and titles)

--for <n> is a local try for the Claude job r<n>, one of its steps (job-route.py): the answer is checked against --checks at once,
what came of it is written beside the ledger, a lane that cannot serve counts too, and a slot is waited for 120 s.

It never asks the usage-mode gate, and the gate has no "local" exemption: this is the only way onto the local lane,
and it can only start a local session. Nothing of the caller's environment reaches that session, and the command line
names no URL, model or tool. Before every start: the base URL is loopback, the process listening there is named ollama
(a forwarded port would send the text away), the model is installed in it with its weights on disk and nothing says it
is remote or a cloud model (a signed-in Ollama serves those on the same port), and a sandbox-exec fence that allows that
one port passes a probe. Anything else, a missing or unknown answer included: refused.

The machine comes first: no job starts under memory pressure, or unless the model's size, a reserve and what running
virtual machines may still grow by are free (a loaded model counts as paid for), and never beside another big local model.
While it runs, a guard reads pressure and free memory and ends this job, never another program, when it gets tight. The
model is loaded with a bounded context and leaves memory soon after the job, and one job runs at a time unless the config
says two.

The session is headless Claude Code with Read, Grep and Glob only, confined to --dir, with an empty config folder of
its own. picture and batch (local_direct.py) have no session: one request per piece to the same proven address, the file
put into the request by the launcher, so the model has no tool at all. The answer goes to a mode-600 file and is never printed or logged; records hold numbers and the title.

Config: <profile dir>/ccxp-local.json (or $CCXP_LOCAL_CONFIG), see agent-pairing/local-lane.md.
State:  <profile dir>/state/ccxp-local (or $CCXP_LOCAL_DIR); the two job slots are per machine,
        ~/.cache/ccxp-local (or $CCXP_LOCAL_SLOT_DIR).

Exit codes:
  0 ok                                    5 model not installed, or Ollama gave no model list
  2 usage, or refused (not provably local) 6 session failed or gave no answer
  3 Ollama not reachable                  7 the answer failed the check of its kind (result file kept)
  4 timeout                               8 no free slot in time
                                          9 not now: memory, or another program's model or context is in the way
                                          10 the kind is switched off (picture, batch)
"""
import argparse
import datetime
import fcntl
import http.client
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.parse

HERE = os.path.dirname(os.path.realpath(__file__))
PLUGIN = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import acceptance  # noqa: E402  the per-job checks and the quote check (T20261223-204860)
import local_direct  # noqa: E402  the picture and batch kinds (T20261225-413950)

SANDBOX = "/usr/bin/sandbox-exec"
SYSCTL = "/usr/sbin/sysctl"
VM_STAT = "/usr/bin/vm_stat"
LSOF = "/usr/sbin/lsof"
TOP = "/usr/bin/top"
PS = "/bin/ps"
HEAVY_GB = 8         # a local model that holds more than this is a big one, and so is a job that asks for more
GUARD_SEC = 2        # seconds between two looks at the memory while a session runs
# where lima and colima keep their instances: the only place a Virtualization.framework machine's size is written
LIMA_DIRS = [path for path in (os.environ.get("LIMA_HOME"), os.path.expanduser("~/.lima"), os.path.expanduser("~/.colima/_lima"),
                               os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "colima", "_lima"))
             if path]
# virtual machines by the file they run from; Virtualization.framework's holds the memory of whoever started it
VZ_MACHINE = "com.apple.Virtualization.VirtualMachine"
MACHINES = re.compile(r"(?:^|/)(?:%s|qemu-system-[\w-]+|QEMULauncher|krunkit|com\.docker\.krun|OrbStack Helper|vmware-vmx|"
                      r"prl_vm_app|VirtualBoxVM|VBoxHeadless)$" % re.escape(VZ_MACHINE))
# a big program whose name or file says one of these is taken for a local model or a picture program
MODEL_PROGRAM = re.compile(r"(?i)ollama|llama|mlx|comfy|diffus|kobold|vllm|lm.?studio|draw.?things|invokeai|fooocus|whisper|python")
EXPIRY_MARGIN = 30   # a loaded model must stay this long, so the session's first request does not load it anew
GIB = 1024 ** 3
TOOLS = "Read,Grep,Glob"   # in code, never configurable: the local lane is read-only
DENIED_READS = ("Read(**/.env*)", "Read(**/*.pem)", "Read(**/*.key)")
LOOPBACK = ("127.0.0.1", "localhost", "::1")
# names Claude Code would turn into a Claude model, never a local one
CLAUDE_NAMES = ("sonnet", "opus", "haiku", "fable", "best", "default", "opusplan")
MAX_JOBS = 2   # the most the config may ask for
MIN_MODEL_BYTES = 50 * 1024 ** 2   # a model that runs here has its weights on disk; a cloud entry is a few hundred bytes
MAX_PROMPT_BYTES = 400_000
KEEP_SEC = 14 * 86400
CHECKS = ("file-line", "json", "none")
# built in, on their own switches, not in "kinds" (a config's own kind of that name stays what it was)
DIRECT = {"picture": "picture checks", "batch": "batches"}
# the other kinds with an off switch and a self-watch that `on` and `reset` take
WATCHED = {"route": "the routing gate", "code": "local coding", "firstpass": "the first pass", "scout": "reading lists"}
USES = (*WATCHED, *DIRECT)   # the order of the report
# --form places (lookup only): the reading list of scout.py, which checks every line itself and keeps its own card
WATCH_EVERY = 10   # requests of a picture or batch run between two looks at the size of the lane's own model
SAME_EXPIRY = 5    # seconds by which the time the model leaves memory may differ from what the lane last saw
FOR_WAIT = 120   # seconds the local try of a Claude job waits for the lane's one slot
# why a dispatch went to a Claude model: the only words job-route.py writes and the report and the HUD read
CAUSES = ("class", "no-local-step", "local-passed", "local-failed", "step-refused", "lane-busy", "lane-off", "green",
          "refused")
PLACES_HINT = ("Answer with one line per place and nothing else: relative/path:line | the text of that line, copied word "
               "for word. Give at most 20 places, the most important first. The line number must be the one Grep or Read "
               "showed for that text. For a file your search hit that does not matter, add: skip: relative/path | why.")

DEFAULT_CONFIG = {
    "url": "http://127.0.0.1:11434",
    "model": "qwen4:35b-a3b-nvfp4",
    "timeout": 600,
    "queue_timeout": 1800,
    "max_jobs": 1,
    "context": 65536,      # tokens the model is loaded with; its own default can be several times that
    "keep_alive": 60,      # seconds the model stays in memory after the last request
    "reserve_gb": 20,      # memory left for everything else, on top of the model
    "memory_guard": True,  # the off switch of the guard that ends a running job when memory gets tight
    "grow_gb": 21,         # growth of the model during a picture or batch run at which the lane unloads and loads it anew
    "second_model": "",    # another installed model for --second (a second opinion)
    "scout": True,         # the reading list before a job (scout.py); counts only where the lane is set up
    "picture": True,       # the off switch of closed questions about pictures
    "batch": True,         # the off switch of batches
    "route": True,         # the off switch of the routing gate at a dispatch (job-route.py)
    "firstpass": True,     # the off switch of the model in a job's first pass over long output (first-pass.py)
    "code": True,          # the off switch of local coding (local-code.py)
    "kinds": {
        "lookup": {"check": "file-line",
                   "hint": "Answer in one or two lines and name the place as relative/path:line, the path relative to "
                           "the current folder exactly as it is on disk. If it is not there, say so."},
        "extract": {"check": "json",
                    "hint": "Answer with JSON only, no code fence and no other text: an array with one object per "
                            "file, each with a \"file\" key holding that file's path relative to the current folder, "
                            "exactly as it is on disk. Put text copied from a file under a \"quote\" key, word for "
                            "word, and write 「」 instead of double quotes inside it."},
    },
}

# No attempt sends a packet outside, also when the fence is broken: the outside probe is a UDP connect (it only sets
# the destination) to a documentation address, RFC 5737.
PROBE = """
import socket, sys
def attempt(name, action):
    try:
        action()
        print(name, "allowed")
    except PermissionError:
        print(name, "refused")
    except OSError as exc:
        print(name, "error", exc.__class__.__name__)
def tcp(host, port):
    socket.create_connection((host, port), timeout=3).close()
def udp():
    socket.socket(type=socket.SOCK_DGRAM).connect(("192.0.2.1", 9))
def listen():
    s = socket.socket()
    s.bind(("0.0.0.0", 0))
    s.listen()
attempt("ollama-port", lambda: tcp(sys.argv[1], int(sys.argv[2])))
attempt("other-port", lambda: tcp("127.0.0.1", int(sys.argv[3])))
attempt("outside", udp)
attempt("listen-all", listen)
"""
FENCED = ["ollama-port allowed", "other-port refused", "outside refused", "listen-all refused"]


class Fail(Exception):
    def __init__(self, code, reason, message):
        super().__init__(message)
        self.code, self.reason = code, reason


def refuse(reason, message):
    return Fail(2, reason, "refused: " + message)


# ---- where things are ----------------------------------------------------------------------------------------------

def profile_dir():
    out = subprocess.run(["bash", "-c", '. "$1" && ccxp_profile_dir', "_", os.path.join(PLUGIN, "_session", "profile-dir.sh")],
                         capture_output=True, text=True, timeout=10)
    path = out.stdout.strip()
    if out.returncode or not path:
        raise refuse("no-profile", "cannot tell which Claude profile this is")
    return path


def config_path():
    return os.environ.get("CCXP_LOCAL_CONFIG") or os.path.join(profile_dir(), "ccxp-local.json")


def state_dir():
    return os.environ.get("CCXP_LOCAL_DIR") or os.path.join(profile_dir(), "state", "ccxp-local")


def slot_dir():
    return os.environ.get("CCXP_LOCAL_SLOT_DIR") or os.path.join(os.path.expanduser("~"), ".cache", "ccxp-local")


# ---- the configuration ---------------------------------------------------------------------------------------------

def load_config():
    """The defaults, with the keys of the config file on top. A file that cannot be read as meant refuses every job."""
    config = dict(DEFAULT_CONFIG)
    try:
        with open(config_path(), encoding="utf-8") as fh:
            user = json.load(fh)
    except FileNotFoundError:
        return config
    except (OSError, ValueError):
        raise refuse("config", "the local-lane config file is not readable JSON")
    if not isinstance(user, dict) or set(user) - set(DEFAULT_CONFIG):
        raise refuse("config", "the config file may only hold " + ", ".join(sorted(DEFAULT_CONFIG)))
    config.update(user)
    for key in ("timeout", "queue_timeout"):
        if type(config[key]) not in (int, float) or not 0 < config[key] <= 86400:
            raise refuse("config", "%s must be seconds, above 0 and at most a day" % key)
    for key, low, high in (("max_jobs", 1, MAX_JOBS), ("context", 4096, 262144), ("keep_alive", 30, 600),
                           ("reserve_gb", 0, 4096), ("grow_gb", 1, 4096)):
        if type(config[key]) is not int or not low <= config[key] <= high:
            raise refuse("config", "%s must be a whole number from %d to %d" % (key, low, high))
    if not isinstance(config["second_model"], str) or any(
            type(config[k]) is not bool for k in ("scout", "route", "firstpass", "code", "memory_guard", *DIRECT)):
        raise refuse("config", "second_model is a model name and scout, picture, batch, route, firstpass, code and "
                               "memory_guard are true or false")
    kinds = config["kinds"]
    if not isinstance(kinds, dict) or not all(
            re.fullmatch(r"[a-z][a-z0-9-]{0,30}", name) and isinstance(kind, dict) and set(kind) <= {"check", "hint"}
            and kind.get("check") in CHECKS and isinstance(kind.get("hint", ""), str) for name, kind in kinds.items()):
        raise refuse("config", "kinds is {\"<name>\": {\"check\": %s, \"hint\": \"...\"}}" % "|".join(CHECKS))
    return config


# ---- the switches and the self-watch --------------------------------------------------------------------------------

def lane_is_set_up():
    """A config file, or a job it has run: the same test as the lane's reminder in ledger.sh."""
    return os.path.isfile(config_path()) or os.path.isdir(os.path.join(state_dir(), "jobs"))


def judged(kind):
    """(time, verdict) of the judged cards of a kind since its last reset, oldest first. Local cards only: a Claude job
    has cards of the same kinds (code, lookup), and they say nothing about the local lane."""
    try:
        with open(os.path.join(state_dir(), kind, "reset"), encoding="utf-8") as fh:
            since = float(fh.read())
    except (OSError, ValueError):
        since = 0
    cards = []
    folder = acceptance.score_dir()
    for name in os.listdir(folder) if os.path.isdir(folder) else []:
        try:
            with open(os.path.join(folder, name), encoding="utf-8") as fh:
                card = json.load(fh)
            if isinstance(card, dict) and card.get("lane") == "local" and card["kind"] == kind and card["verdict"] in ("good", "redone") and card.get("ts", 0) > since:
                cards.append((card.get("ts", 0), card["verdict"]))
        except (OSError, ValueError, KeyError, TypeError):
            continue
    return sorted(cards)


def switched_off(kind, noun, stdout, need_setup=True):
    """Why a kind (scout, picture, batch) is off, or None. CCXP_<KIND>=0|1 beats the config key of that name. More than
    2 redone in the last 20 judged (under 9 of 10) switches it off until a reset; the line for the owner is printed
    once."""
    variable = "CCXP_" + kind.upper()
    value = os.environ.get(variable)
    if value == "0":
        return variable + "=0"
    if value != "1":
        try:
            if not load_config()[kind]:
                return "\"%s\": false in the lane's config" % kind
            if need_setup and not lane_is_set_up():
                return "the local lane is not set up (agent-pairing/local-lane.md)"
        except Fail:
            return "the lane's config file is refused"
    last = judged(kind)[-20:]
    bad = sum(verdict == "redone" for _, verdict in last)
    told = os.path.join(state_dir(), kind, "off-told")
    if bad <= 2:
        if os.path.exists(told):   # on again (a reader's verdicts): the next switch-off is told again
            os.unlink(told)
        return None
    if not os.path.exists(told):
        write_private(told, "")
        print("%s: TELL THE OWNER: %s switched off, %d of the last %d were good (under 9 of 10); on again: local-job.py "
              "reset %s" % (kind, noun, len(last) - bad, len(last), kind), file=stdout)
    return "under 9 of 10 good"


def reset_watch(kind):
    write_private(os.path.join(state_dir(), kind, "reset"), str(time.time()))
    try:
        os.unlink(os.path.join(state_dir(), kind, "off-told"))
    except OSError:
        pass


def batch_cut(texts, limit, loaded):
    """The pieces for the context that runs: another program may hold the model with a smaller one than the bound."""
    if loaded:
        limit = min(limit, max(local_direct.PIECE_MIN, loaded["context_length"] // 2))
    return local_direct.batch_requests(texts, limit)


def only_pieces(requests, only):
    """(the requests to make, the number of each among all pieces): all of them, or those --only names. Without requests
    only the form of --only is checked."""
    if only is None:
        return requests, list(range(1, len(requests) + 1))
    wanted = sorted({int(n) for n in only.split(",")}) if re.fullmatch(r"\d{1,3}(,\d{1,3})*", only) else []
    if not wanted or wanted[0] < 1 or requests and wanted[-1] > len(requests):
        raise refuse("usage", "--only names piece numbers from 1 to %d, as n,n" % (len(requests) or local_direct.MAX_REQUESTS))
    if not requests:
        return [], wanted
    return [requests[n - 1] for n in wanted], wanted


# ---- the proof that a session would be local -----------------------------------------------------------------------

def loopback_target(url):
    error = refuse("url", "the base URL must be http://127.0.0.1, http://localhost or http://[::1] (loopback only)")
    try:
        parts = urllib.parse.urlsplit(url)
        host, port = parts.hostname, parts.port
    except (ValueError, TypeError, AttributeError):
        raise error
    if (parts.scheme != "http" or host not in LOOPBACK or parts.username is not None or parts.password is not None
            or parts.path not in ("", "/") or parts.query or parts.fragment):
        raise error
    return host, port or 11434


def base_url(host, port):
    return "http://%s:%d" % ("[%s]" % host if ":" in host else host, port)


def call(host, port, path, body=None, timeout=10):
    """One request to the loopback server (http.client: no proxy, no redirect): GET, or POST when there is a body."""
    conn = http.client.HTTPConnection(host, port, timeout=timeout)
    try:
        conn.request("GET" if body is None else "POST", path, body=None if body is None else json.dumps(body))
        resp = conn.getresponse()
        raw = resp.read(4_000_000)
    except (http.client.HTTPException, OSError):
        raise Fail(3, "unreachable", "Ollama is not reachable on %s" % base_url(host, port))
    finally:
        conn.close()
    try:
        if resp.status != 200:
            raise ValueError
        return json.loads(raw)
    except ValueError:
        raise Fail(5, "ollama", "Ollama gave HTTP %d or no JSON for %s" % (resp.status, path))


def check_listener(port):
    """A loopback address alone proves nothing: a port forwarded to another machine listens there too."""
    try:
        run = subprocess.run([LSOF, "-nP", "-iTCP:%d" % port, "-sTCP:LISTEN", "-Fc"], capture_output=True, text=True,
                             timeout=15)
    except (OSError, subprocess.SubprocessError):
        raise refuse("listener", "cannot tell which process listens on port %d (lsof)" % port)
    names = [line[1:] for line in run.stdout.splitlines() if line.startswith("c")]
    if not names:
        raise Fail(3, "unreachable", "Ollama is not reachable: no process of yours listens on port %d" % port)
    if any(name != "ollama" for name in names):
        raise refuse("listener", "port %d is not held by ollama alone, so the text could leave this machine" % port)


def is_remote(answer):
    return bool(answer.get("remote_host") or answer.get("remote_model"))


def check_model(host, port, model):
    """The model is installed in this Ollama and runs on this machine: a cloud model would send the text away. Its
    /api/tags entry. Everything the two answers about it must say is checked; what they do not say refuses."""
    if not isinstance(model, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:/-]{0,200}", model):
        raise refuse("model", "the model name is not a model name")
    low = model.lower()
    if low.startswith(("claude", "anthropic")) or low in CLAUDE_NAMES:
        raise refuse("model", "a Claude model is not a local model")
    cloud = refuse("cloud-model", "cloud model; only models that run on this machine")
    if "cloud" in low:
        raise cloud
    listing = call(host, port, "/api/tags")
    try:
        models = {entry["name"]: entry for entry in listing["models"]}
    except (KeyError, TypeError):
        raise Fail(5, "ollama", "no model list from Ollama")
    entry = models.get(model) or models.get(model + ":latest")
    if entry is None:
        raise Fail(5, "model-missing", "the model is not installed in this Ollama")
    if is_remote(entry):
        raise cloud
    size, details = entry.get("size"), entry.get("details")
    if type(size) is not int or size < MIN_MODEL_BYTES:
        raise refuse("model", "Ollama lists no real size on disk for the model, so it may not run here")
    if not isinstance(details, dict) or details.get("format") not in ("safetensors", "gguf"):
        raise refuse("model", "Ollama does not say the model is in a format that runs here")
    shown = call(host, port, "/api/show", {"model": model})
    if not isinstance(shown, dict) or not isinstance(shown.get("details"), dict):
        raise refuse("model", "Ollama does not describe the model, so it may not run here")
    if is_remote(shown):
        raise cloud
    return entry, shown


def fence_profile(port):
    # one allow rule only, one port: (local ip "localhost:*") also matches an unbound outbound socket and opens the network
    return '(version 1)(allow default)(deny network*)(allow network* (remote ip "localhost:%d"))' % port


def run_probe(sandbox, profile, host, port):
    other = socket.socket()
    try:
        other.bind(("127.0.0.1", 0))
        other.listen()
        run = subprocess.run([sandbox, "-p", profile, sys.executable, "-I", "-c", PROBE, host, str(port),
                              str(other.getsockname()[1])], capture_output=True, text=True, timeout=30)
        return run.stdout.splitlines()
    except (OSError, subprocess.SubprocessError):
        return []
    finally:
        other.close()


def check_fence(sandbox, host, port):
    if not os.access(sandbox, os.X_OK):
        raise refuse("fence", "%s is missing, so the network cannot be limited to Ollama (macOS only)" % sandbox)
    got = run_probe(sandbox, fence_profile(port), host, port)
    if got != FENCED:
        raise refuse("fence", "the network fence check failed: %s" % ("; ".join(got)[:200] or "the probe did not run"))


def prove_local(config, sandbox):
    """Everything that can be known without loading the model: (host, port, its /api/tags entry, its /api/ps entry)."""
    host, port = loopback_target(config["url"])
    check_listener(port)
    entry, shown = check_model(host, port, config["model"])
    entry = dict(entry, capabilities=shown.get("capabilities") or [])
    check_fence(sandbox, host, port)
    models = running_models(host, port)
    loaded = next((m for m in models if m.get("name") in (config["model"], config["model"] + ":latest")), None)
    if models and not loaded:
        raise later("other-model", "Ollama holds another model; loading this one could push it out of memory")
    check_memory(config, 0 if loaded else entry.get("size"), number_of(entry.get("size")) > HEAVY_GB * GIB)
    own = 0
    if not is_mlx(entry):
        own = own_context(shown)
        if not 0 < own <= config["context"]:
            raise refuse("num-ctx", "this model is loaded with the context of its own parameters or of the server: give "
                                    "it \"PARAMETER num_ctx %d\" (a Modelfile FROM it) and name that model"
                         % config["context"])
    if loaded:
        check_context(config, loaded)
        if own and loaded["context_length"] != own:
            raise later("context", "another program holds the model with a context of %d, and a request would load it "
                                   "anew with %d" % (loaded["context_length"], own))
    return host, port, entry, loaded


# ---- the machine comes first ---------------------------------------------------------------------------------------

def later(reason, message):
    return Fail(9, reason, "not now: " + message)


def output(command):
    """top cuts a program name at 16 bytes, also in the middle of a character: such bytes are replaced, not an error."""
    return subprocess.run(command, capture_output=True, text=True, errors="replace", timeout=10, check=True).stdout


def read_pressure():
    """macOS memory pressure level: 1 normal, 2 warning, 4 critical."""
    return int(output([SYSCTL, "-n", "kern.memorystatus_vm_pressure_level"]).strip())


def read_memory():
    """(memory pressure level, bytes that are free, inactive or purgeable) as macOS reports them."""
    try:
        level = read_pressure()
        text = output([VM_STAT])
        page = int(re.search(r"page size of (\d+) bytes", text).group(1))
        pages = sum(int(re.search(r"^Pages %s:\s+(\d+)\." % name, text, re.M).group(1))
                    for name in ("free", "inactive", "purgeable"))
    except (OSError, ValueError, AttributeError, subprocess.SubprocessError):
        raise later("memory", "the memory state of this machine cannot be read")
    return level, pages * page


def check_memory(config, model_bytes, big=False):
    """The job fits by the sum: model_bytes (0 for a model that is in memory already), the reserve and what running
    virtual machines may still grow by are free. big: the lane's model is a big one, so no other big one may run."""
    level, free = read_memory()
    if level > 1:
        raise later("memory", "macOS reports memory pressure (level %d)" % level)
    if type(model_bytes) is not int or model_bytes < 0:
        raise later("memory", "Ollama does not say how large the model is")
    need = model_bytes + config["reserve_gb"] * GIB
    if free < need:
        raise later("memory", "%.0f GB of memory free or reclaimable, the job needs %.0f GB (model and reserve)"
                    % (free / GIB, need / GIB))
    programs = read_programs()
    if big:   # Ollama's own programs are not counted here: the model it holds is the lane's, or nothing starts
        refuse_second_model(programs, ollama=False)
    growth = machine_growth(programs)
    if free < need + growth:
        raise later("memory", "%.0f GB of memory free or reclaimable, the job needs %.0f GB (model, reserve and %.0f GB "
                              "a virtual machine may still grow by)" % (free / GIB, (need + growth) / GIB, growth / GIB))


def read_programs():
    """{pid: (bytes it holds, its name, the file it runs from)}: every program. From top: its MEM column is the memory a
    program really holds, compressed and GPU memory included, which ps does not show."""
    try:
        paths = {int(pid): path for pid, path in re.findall(r"(?m)^\s*(\d+)\s+(.+?)\s*$", output([PS, "-axo", "pid=,comm="]))}
        text = output([TOP, "-l", "1", "-o", "mem", "-stats", "pid,mem,command"])
        rows = [re.match(r"\s*(\d+)\*?\s+(\d+(?:\.\d+)?)([BKMGT])[+-]?\s+(.*?)\s*$", line)
                for line in re.split(r"(?m)^PID\s.*$", text, maxsplit=1)[1].splitlines() if line.strip()]
        held = {int(r[1]): (float(r[2]) * 1024 ** "BKMGT".index(r[3]), shown_text(r[4])) for r in rows}
        if not held or not paths:
            raise ValueError
    except (OSError, ValueError, IndexError, TypeError, subprocess.SubprocessError):
        raise later("memory", "the programs of this machine cannot be listed")
    return {pid: (*held.get(pid, (0, "")), paths.get(pid, "")) for pid in set(held) | set(paths)}


def command_line(pid):
    """The command line of a process; "" when it is gone or cannot be read."""
    try:
        return output([PS, "-o", "args=", "-p", str(pid)]).strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def refuse_second_model(programs, ollama=True):
    """Never two big local models at once: a program over HEAVY_GB that looks like one refuses. ollama=False leaves
    Ollama's own programs out."""
    for size, pid, name, path in sorted(((v[0], pid, v[1], v[2]) for pid, v in programs.items()), reverse=True):
        if size <= HEAVY_GB * GIB:
            return
        if MACHINES.search(path) or not ollama and "ollama" in (path or name).lower():
            continue
        if MODEL_PROGRAM.search("%s %s" % (name, path)):
            raise later("busy", "%s (pid %d) holds %.0f GB of memory; never two big local models at once"
                        % (name, pid, size / GIB))


def lima_sizes():
    """The configured bytes of every running lima instance on Apple's virtualisation (a qemu or krunkit one says its size on
    its own command line). An instance whose size cannot be read is left out: its machine counts as one of unknown size."""
    sizes = []
    for base in {os.path.realpath(path) for path in LIMA_DIRS}:
        try:
            names = os.listdir(base)
        except OSError:
            continue
        for name in names:
            try:
                with open(os.path.join(base, name, "ha.pid"), encoding="utf-8") as fh:
                    if not alive(int(fh.read())):
                        continue
                with open(os.path.join(base, name, "lima.yaml"), encoding="utf-8") as fh:
                    text = fh.read()
                kind = re.search(r"(?m)^vmType:\s*[\"']?(\w+)", text)
                size = re.search(r"(?m)^memory:\s*[\"']?(\d+(?:\.\d+)?)\s*([MG])i?B?[\"']?\s*$", text)
                if (size and (not kind or kind.group(1) in ("vz", "null", "default"))
                        and not os.path.exists(os.path.join(base, name, "qemu.pid"))):
                    sizes.append(float(size.group(1)) * 1024 ** (" MG".index(size.group(2)) + 1))
            except (OSError, ValueError):
                continue
    return sizes


def said_size(args):
    """The bytes a qemu or krunkit command line gives its machine, None when it says none."""
    found = re.search(r"(?:^|\s)(?:-m\s+(?:size=)?|--memory[\s=]+)(\d+(?:\.\d+)?)([kKMGT]?)(?![\w.])", args)
    return float(found.group(1)) * 1024 ** ("KMGT".index(found.group(2).upper() or "M") + 1) if found else None


def half_the_machine():
    try:
        total = int(output([SYSCTL, "-n", "hw.memsize"]).strip())
        if total <= 0:
            raise ValueError
    except (OSError, ValueError, subprocess.SubprocessError):
        raise later("memory", "the memory size of this machine cannot be read")
    return total // 2


def machine_growth(programs):
    """The bytes running virtual machines may still grow by: the configured size of each less what it holds now. A machine
    whose size cannot be read counts as half the machine's memory, the default limit of Docker Desktop."""
    growth, unknown, apple, orbstack = 0, [], [], []
    for pid, (held, _, path) in programs.items():
        if not MACHINES.search(path):
            continue
        if path.endswith("OrbStack Helper"):   # its machine and its small helpers run one program name
            orbstack.append(held)
            continue
        if path.endswith(VZ_MACHINE):
            apple.append(held)
            continue
        size = said_size(command_line(pid))
        if size is None:
            unknown.append(held)
        else:
            growth += max(0, size - held)
    # Apple's machine does not say whose it is: the sizes lima knows go to the largest ones, the rest are unknown
    apple.sort(reverse=True)
    sizes = sorted(lima_sizes(), reverse=True)
    growth += sum(max(0, size - held) for size, held in zip(sizes, apple)) + sum(sizes[len(apple):])
    unknown += apple[len(sizes):] + ([sum(orbstack)] if orbstack else [])
    if unknown:
        half = half_the_machine()
        growth += sum(max(0, half - held) for held in unknown)
    return growth


def memory_tight(config):
    """Why a run that is going must stop now, or None: macOS reports pressure, less than half the reserve is free or
    reclaimable, or the readings cannot be had."""
    try:
        level, free = read_memory()
    except Fail:
        return "the memory state cannot be read"
    if level > 1:
        return "macOS reports memory pressure (level %d)" % level
    floor = config["reserve_gb"] * GIB // 2
    if free < floor:
        return "only %.0f GB of memory free or reclaimable, below %.0f GB, half the reserve" % (free / GIB, floor / GIB)
    return None


def unload_own(config, host, port):
    """Takes the model the lane itself loaded out of memory. Best effort: it leaves by itself after keep_alive anyway."""
    try:
        if running_model(host, port, config["model"]):
            call(host, port, "/api/generate", {"model": config["model"], "keep_alive": 0, "stream": False}, 30)
    except Fail:
        pass


def slot_held(slots):
    """True while a local job holds one of the lane's slots. The lock asked for is shared, so two looking at the same
    moment do not see each other."""
    for number in range(1, MAX_JOBS + 1):
        try:
            fd = os.open(os.path.join(slots, "slot-%d.lock" % number), os.O_RDONLY)
        except FileNotFoundError:
            continue
        except OSError:
            raise later("busy", "the lane's job slots cannot be read")
        try:
            fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
        except OSError:
            return True
        finally:
            os.close(fd)
    return False


def ollama_big_model(config):
    """Refuses while Ollama holds a big model; no answer at all from the port means it is not running."""
    try:
        sizes = [number_of(model.get("size")) for model in running_models(*loopback_target(config["url"]))]
    except Fail as exc:
        if exc.code == 3:
            return
        raise later("memory", "what Ollama holds cannot be read")
    if max(sizes, default=0) > HEAVY_GB * GIB:
        raise later("busy", "Ollama holds a model of %.0f GB; never two big local models at once" % (max(sizes) / GIB))


def room(size_gb, stdout):
    """The gate every heavy local program asks first: exit 0 when macOS reports no memory pressure, no local job runs and
    size_gb, the reserve and what running virtual machines may still grow by are free; a job over HEAVY_GB also needs that
    no other big local model runs. Else exit 9 with the reason. A check, not a reservation."""
    try:
        config = load_config()
    except Fail:
        raise later("config", "the local-lane config file cannot be read")
    reserve, big = config["reserve_gb"], size_gb > HEAVY_GB
    if slot_held(slot_dir()):   # whatever is asked: its model may not be in memory yet, and grows while it runs
        raise later("busy", "a local job is running; never two big local models at once")
    level, free = read_memory()
    if level > 1:
        raise later("memory", "macOS reports memory pressure (level %d)" % level)
    programs = read_programs()
    if big:
        ollama_big_model(config)
        refuse_second_model(programs)
    parts = ["%g GB asked" % size_gb, "%d GB reserve" % reserve]
    growth = machine_growth(programs)
    need = (size_gb + reserve) * GIB + growth
    if growth:
        parts.append("%.0f GB a virtual machine may still grow by" % (growth / GIB))
    listed = ", ".join(parts[:-1]) + " and " + parts[-1]
    if free < need:
        raise later("memory", "%.0f GB of memory free or reclaimable, %.0f GB needed (%s)" % (free / GIB, need / GIB, listed))
    said = ["the %g GB asked" % size_gb, "the %d GB reserve" % reserve] + parts[2:]
    print("room: ok, %.0f GB free or reclaimable for %s" % (free / GIB, ", ".join(said[:-1]) + " and " + said[-1]),
          file=stdout)
    return 0


def size_in_gb(text):
    value = float(text)
    if not 0 < value <= 4096:
        raise ValueError(text)
    return value


def running_models(host, port, timeout=10):
    """The /api/ps entries: every model that is in memory."""
    listing = call(host, port, "/api/ps", timeout=timeout)
    models = listing.get("models") if isinstance(listing, dict) else None
    if not isinstance(models, list) or not all(isinstance(entry, dict) for entry in models):
        raise Fail(5, "ollama", "no list of loaded models from Ollama")
    return models


def running_model(host, port, model):
    """The /api/ps entry of the model when it is in memory, else None."""
    return next((m for m in running_models(host, port) if m.get("name") in (model, model + ":latest")), None)


def leaves_at(loaded):
    """The time the model leaves memory, in epoch seconds; 0 when Ollama's time cannot be read."""
    text = re.sub(r"\.\d+", "", str(loaded.get("expires_at"))).replace("Z", "+00:00")
    try:
        return datetime.datetime.fromisoformat(text).timestamp()
    except (ValueError, OverflowError, OSError):
        return 0


def seconds_left(loaded):
    """Seconds until the model leaves memory; 0 when Ollama's time cannot be read."""
    at = leaves_at(loaded)
    return at - time.time() if at else 0


def wait_until_stable(config, sandbox, proof):
    """A model about to leave memory would be loaded anew by the session, with the server's context and keep-alive and
    no memory check: wait until it has left (or its time is renewed), and prove everything again."""
    if not proof[3] or seconds_left(proof[3]) >= EXPIRY_MARGIN:
        return proof
    deadline = time.monotonic() + EXPIRY_MARGIN + 5
    while True:
        loaded = running_model(proof[0], proof[1], config["model"])
        if not loaded or seconds_left(loaded) >= EXPIRY_MARGIN:
            return prove_local(config, sandbox)
        if time.monotonic() >= deadline:
            raise later("context", "the model is about to leave memory and has not; try again")
        time.sleep(0.5)


def is_mlx(entry):
    """An MLX (safetensors) model keeps the context it was loaded with; others are loaded anew for each request's own."""
    return (entry.get("details") or {}).get("format") == "safetensors"


def own_context(shown):
    """The num_ctx parameter the model carries, 0 without one. shown is its /api/show answer."""
    found = re.search(r"^num_ctx\s+(\d+)\s*$", str(shown.get("parameters") or ""), re.M)
    return int(found.group(1)) if found else 0


def check_context(config, loaded):
    context = loaded.get("context_length")
    if type(context) is not int or not 0 < context <= config["context"]:
        raise later("context", "another program holds the model with a context of %s (the limit here is %d); it can run "
                               "after the model has left memory" % (context, config["context"]))


def load_model(config, host, port, entry, timeout):
    """Put a model that is not in memory there, with the bounded context and the short keep-alive. A later request that
    names neither leaves both as they are. The /api/ps entry, after checking that the context is the bounded one."""
    body = {"model": config["model"], "keep_alive": config["keep_alive"], "stream": False}
    if is_mlx(entry):
        body["options"] = {"num_ctx": config["context"]}
    call(host, port, "/api/generate", body, timeout)
    loaded = running_model(host, port, config["model"])
    if not loaded:
        raise Fail(5, "ollama", "Ollama did not load the model")
    check_context(config, loaded)
    return loaded


# ---- the lane's own model in memory -------------------------------------------------------------------------------

def own_mark():
    """Per machine, like the slots: the model server is."""
    return os.path.join(slot_dir(), "loaded.json")


def own_size(config, loaded):
    """The size the lane's model had when the lane loaded it, or None when the one in memory is not the lane's: it is the
    lane's while the time it leaves memory is the one the lane last saw, that is, nobody else has used it since."""
    try:
        with open(own_mark(), encoding="utf-8") as fh:
            mark = json.load(fh)
        if mark["model"] == config["model"] and mark["size"] > 0 and abs(mark["leaves_at"] - leaves_at(loaded)) <= SAME_EXPIRY:
            return mark["size"]
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None


def mark_own(config, host, port, size):
    """Written when the lane has loaded the model and after its last request to it. Never fails the job."""
    try:
        loaded = running_model(host, port, config["model"])
        if loaded:
            write_private(own_mark(), json.dumps({"model": config["model"], "size": size, "leaves_at": leaves_at(loaded)}))
    except (Fail, OSError):
        pass


class MemoryWatch:
    """What a picture or batch run asks before each request: why to stop, or None. The server keeps some memory of every
    request with a picture, so every WATCH_EVERY requests the size of the model is read; grown by more than grow_gb since
    the lane loaded it, it is unloaded (all of it comes back) and loaded anew. size None: the lane did not load the model,
    and then it is never unloaded."""

    def __init__(self, config, host, port, entry, size, timeout):
        self.config, self.host, self.port, self.entry, self.size, self.timeout = config, host, port, entry, size, timeout
        self.asked = self.unloads = 0
        self.why = None   # the words of a stop for memory, for the plain line

    def __call__(self):
        if self.config["memory_guard"]:
            self.why = memory_tight(self.config)
            why = "memory" if self.why else None
        else:
            why = memory_stop()
            self.why = "macOS reports memory pressure" if why else None
        if not why and self.size and self.asked % WATCH_EVERY == 0:
            why = self.trim()
        self.asked += 1
        return why

    def trim(self):
        model = self.config["model"]
        try:
            loaded = running_model(self.host, self.port, model)
            if not loaded or number_of(loaded.get("size")) <= self.size + self.config["grow_gb"] * GIB:
                return None
            call(self.host, self.port, "/api/generate", {"model": model, "keep_alive": 0, "stream": False}, self.timeout)
            deadline = time.monotonic() + EXPIRY_MARGIN
            while running_model(self.host, self.port, model) and time.monotonic() < deadline:
                time.sleep(0.5)
            self.unloads += 1
            check_memory(self.config, self.entry.get("size"), number_of(self.entry.get("size")) > HEAVY_GB * GIB)
            load_model(self.config, self.host, self.port, self.entry, self.timeout)
        except Fail as exc:
            if exc.code != 9:
                return "no-answer"
            self.why = str(exc).replace("not now: ", "", 1)
            return "memory"
        return None


# ---- records and slots ---------------------------------------------------------------------------------------------

def write_private(path, text):
    """Atomic, mode 600."""
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".tmp-")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.replace(tmp, path)


def alive(pid):
    try:
        os.kill(pid, 0)
    except PermissionError:
        return True
    except (OSError, TypeError, OverflowError):
        return False
    return True


def read_records(state):
    """Every job record; a queued or running one whose process is gone reads as failed."""
    records = []
    jobs = os.path.join(state, "jobs")
    for name in sorted(os.listdir(jobs)) if os.path.isdir(jobs) else []:
        if not name.endswith(".json"):
            continue
        try:
            with open(os.path.join(jobs, name), encoding="utf-8") as fh:
                record = json.load(fh)
            record["state"], record["id"]
        except (OSError, ValueError, KeyError, TypeError):
            continue
        due = record.get("deadline")
        late = type(due) in (int, float) and due < time.time()   # its process id may be another program's by now
        if record["state"] in ("queued", "running") and (late or not alive(record.get("pid"))):
            record.update(state="failed", reason="died",
                          finished_at=record.get("started_at") or record.get("queued_at"))
        records.append(record)
    return records


def prune(state, now):
    for record in read_records(state):
        if record["state"] in ("done", "failed") and (record.get("finished_at") or 0) < now - KEEP_SEC:
            for path in (os.path.join(state, "jobs", record["id"] + ".json"),
                         os.path.join(state, "results", record["id"] + ".txt"),
                         os.path.join(state, "results", record["id"] + ".rejected.txt")):
                try:
                    os.unlink(path)
                except OSError:
                    pass


def reserve_number():
    """A job number of the session's ledger, so a local job and a Claude job never share one. No ledger row stays: a
    local job is in no list the cap counts. None when the ledger cannot give one."""
    ledger = os.path.join(PLUGIN, "hud", "scripts", "ledger.sh")
    try:
        out = subprocess.run(["bash", ledger, "job", "next"], capture_output=True, text=True, timeout=30)
        number = int(out.stdout.strip()) if out.returncode == 0 else None
        if number is not None:
            subprocess.run(["bash", ledger, "finish", str(number)], capture_output=True, timeout=30)
        return number
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def acquire_slot(slots, wait, count):
    """One of count machine-wide locks; the kernel frees it when the last holder is gone."""
    os.makedirs(slots, mode=0o700, exist_ok=True)
    deadline = time.monotonic() + wait
    while True:
        for number in range(1, count + 1):
            fd = os.open(os.path.join(slots, "slot-%d.lock" % number), os.O_RDWR | os.O_CREAT, 0o600)
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return fd
            except OSError:
                os.close(fd)
        if time.monotonic() >= deadline:
            raise Fail(8, "no-slot", "no free slot: %d local job(s) ran for the whole wait" % count)
        time.sleep(0.2)


# ---- the session ---------------------------------------------------------------------------------------------------

def readable_dir(path):
    real = os.path.realpath(path)
    if not os.path.isdir(real):
        raise refuse("dir", "--dir is not a folder")
    home = os.path.realpath(os.path.expanduser("~"))
    # compare files, not names: macOS ignores case, and /System/Volumes/Data is a second path to /Users
    for above in (home, "/System/Volumes/Data" + home):
        while True:
            if os.path.exists(above) and os.path.samefile(real, above):
                raise refuse("dir", "--dir must not be / , your home folder or a folder above it")
            if above == os.path.dirname(above):
                break
            above = os.path.dirname(above)
    return real


def session_env(scratch, url, model):
    """Built from nothing: no variable of the caller (key, base URL, proxy, provider switch) reaches the session."""
    env = {"HOME": scratch, "CLAUDE_CONFIG_DIR": os.path.join(scratch, "config"), "TMPDIR": scratch,
           "CLAUDE_CODE_TMPDIR": scratch, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8",
           "ANTHROPIC_BASE_URL": url, "ANTHROPIC_AUTH_TOKEN": "ollama", "ANTHROPIC_API_KEY": "",
           "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_TELEMETRY": "1", "DISABLE_ERROR_REPORTING": "1",
           "DISABLE_AUTOUPDATER": "1", "CLAUDE_CODE_ATTRIBUTION_HEADER": "0"}
    for name in ("ANTHROPIC_DEFAULT_OPUS_MODEL", "ANTHROPIC_DEFAULT_SONNET_MODEL", "ANTHROPIC_DEFAULT_HAIKU_MODEL",
                 "ANTHROPIC_SMALL_FAST_MODEL", "CLAUDE_CODE_SUBAGENT_MODEL"):
        env[name] = model
    return env


def session_command(sandbox, port, claude, model):
    return [sandbox, "-p", fence_profile(port), claude, "--print", "--model", model, "--restricted", "--tools", TOOLS,
            "--disallowedTools", *DENIED_READS, "--strict-mcp-config", "--disable-slash-commands",
            "--no-session-persistence", "--permission-prompts", "none", "--output-format", "stream-json", "--verbose"]


def stopped_for_memory(why):
    return Fail(9, "memory", "not now: memory got tight during the run (%s); this job's own session was ended" % why)


def run_session(command, cwd, env, prompt, timeout, slot, tight=None):
    # stderr is dropped: it can quote the question or a file. The child holds the slot lock too, so a job whose
    # launcher was killed still counts until the session ends.
    why = tight() if tight else None   # loading the model may have taken the memory
    if why:
        raise stopped_for_memory(why)
    # the question comes from a file: Python 3.9 does not go on writing a pipe after communicate() has timed out once
    with tempfile.TemporaryFile() as question:
        question.write(prompt)
        question.seek(0)
        proc = subprocess.Popen(command, cwd=cwd, env=env, stdin=question, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, start_new_session=True, pass_fds=(slot,))
    deadline = time.monotonic() + timeout
    try:
        while True:
            left = max(0, deadline - time.monotonic())
            try:
                out, _ = proc.communicate(timeout=min(left, GUARD_SEC) if tight else left)
                break
            except subprocess.TimeoutExpired:
                if time.monotonic() >= deadline:
                    raise Fail(4, "timeout", "timed out after %gs" % timeout)
                why = tight()
                if why:
                    raise stopped_for_memory(why)
    finally:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.communicate()
    return proc.returncode, out.decode("utf-8", "replace")


def read_stream(code, text):
    tool_calls, result = 0, {}
    for line in text.splitlines():
        try:
            event = json.loads(line)
            if event["type"] == "assistant":
                tool_calls += sum(b.get("type") == "tool_use" for b in event["message"]["content"])
            elif event["type"] == "result":
                result = event
        except (ValueError, KeyError, TypeError, AttributeError):
            continue
    answer = result.get("result")
    if code or result.get("is_error") or result.get("subtype") != "success" or not str(answer or "").strip():
        raise Fail(6, "session", "the session failed (claude exit %d, %s)" % (code, result.get("subtype") or "no result"))
    usage = result.get("usage") or {}
    return str(answer), {"tool_calls": tool_calls, "input_tokens": usage.get("input_tokens") or 0,
                         "cache_read_tokens": usage.get("cache_read_input_tokens") or 0,
                         "output_tokens": usage.get("output_tokens") or 0,
                         "denied": len(result.get("permission_denials") or [])}


# ---- what the answer of a kind must pass ---------------------------------------------------------------------------

def inside(folder, path):
    """The file a relative path names inside folder, else None."""
    if not path or "\0" in path or os.path.isabs(path) or path.startswith("./"):
        return None
    try:
        real = os.path.realpath(os.path.join(folder, path))
    except (OSError, ValueError):   # a name the system does not take
        return None
    return real if real.startswith(folder.rstrip("/") + "/") and os.path.isfile(real) else None


def check_answer(check, answer, folder, expect):
    """(reason or None, the text to keep). Reasons are codes: they never quote the answer."""
    if check == "file-line":
        # no \b: in a Chinese answer the letters around "path:12" count as word characters
        refs = [(path, int(line)) for path, line in re.findall(r"([\w.@+/-]+):(\d{1,7})(?![0-9A-Za-z_])", answer)
                if re.search(r"[./]", path) and re.search(r"[A-Za-z_]", path)]
        if not refs:
            return "check-no-reference", answer
        for path, line in refs:
            # the name as written, else without the words stuck to its front (no space after Chinese text)
            target = inside(folder, path) or inside(folder, re.search(r"[\x21-\x7e]*$", path).group())
            if target is None:
                return "check-bad-reference", answer
            try:
                with open(target, "rb") as fh:
                    lines = sum(1 for _ in fh)
            except OSError:
                return "check-bad-reference", answer
            if not 1 <= line <= lines:
                return "check-bad-reference", answer
    elif check == "json":
        body = local_direct.json_body(answer)
        try:
            items = json.loads(body)
        except (ValueError, RecursionError):
            return "check-not-json", answer
        if not isinstance(items, list) or not all(isinstance(item, dict) for item in items):
            return "check-not-json", body
        if len(items) != expect:
            return "check-count", body
        files = [inside(folder, item["file"]) if isinstance(item.get("file"), str) else None for item in items]
        if None in files or len(set(files)) != len(files):
            return "check-file", body
        count, missing = acceptance.check_quotes(items, folder)
        if missing:   # the result file keeps every item; this says which quotes to throw away
            return "check-quote:%d-of-%d-not-found,number-%s" % (
                len(missing), count, ",".join(map(str, missing[:10]))), body
        return None, body
    return None, answer


# ---- what the HUD shows --------------------------------------------------------------------------------------------

def shown_text(value):
    return re.sub(r"[\x00-\x1f\x7f-\x9f]", "", str(value or ""))[:60]


def number_of(value):
    return value if type(value) in (int, float) and 0 <= value < 1e15 else 0


def hud_probe():
    """Two GETs that load nothing and renew no keep-alive; nothing else is asked, and only of a loopback address."""
    seen = {"up": None, "model": None, "memory": None, "others": 0, "pressure": None}
    try:
        seen["pressure"] = read_pressure()
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    try:
        config = load_config()
        host, port = loopback_target(config["url"])
    except Fail:
        return seen
    seen["up"] = False
    try:
        call(host, port, "/api/version", timeout=0.5)
        seen["up"] = True
        models = running_models(host, port, timeout=0.5)
    except Fail:
        return seen
    if models:
        own = (config["model"], "%s:latest" % config["model"])
        first = next((m for m in models if m.get("name") in own), models[0])
        seen.update(model=shown_text(first.get("name")), memory=number_of(first.get("size")) or None,
                    others=len(models) - 1)
    return seen


def sum_causes(causes):
    """{cause: jobs}, the most first, then in the order of CAUSES. A word that is not on the list is not counted."""
    found = [cause for cause in causes if isinstance(cause, str) and cause in CAUSES]
    return {cause: found.count(cause) for cause in sorted(set(found), key=lambda c: (-found.count(c), CAUSES.index(c)))}


def claude_today(state, today):
    """(the Claude jobs dispatched today, their causes), from the route log: the other half of the share of jobs that
    went local. (None, None) where the routing gate is switched off: nothing is logged then, so there is no share to
    show. A job counts once, with the cause of its last start."""
    if switched_off("route", "the routing gate", sys.stderr, need_setup=False):
        return None, None
    jobs = {}
    try:
        with open(os.path.join(state, "route.jsonl"), encoding="utf-8") as fh:
            for line in fh:
                try:
                    row = json.loads(line)
                    if row["day"] == today.isoformat() and row["result"] == "claude":
                        jobs[str(row["job"])] = row.get("cause")
                except (ValueError, KeyError, TypeError):
                    continue
    except OSError:
        pass
    return len(jobs), sum_causes(jobs.values())


def hud_jobs(state, now):
    """Numbers and titles only: the records hold no question and no answer."""
    records = read_records(state)
    today = datetime.date.fromtimestamp(now)

    def listed(wanted, since):
        return [{"job": r.get("job") if type(r.get("job")) is int else None, "title": shown_text(r.get("title")),
                 "minutes": int(max(0, now - (number_of(r.get(since)) or now)) // 60)}
                for r in records if r["state"] == wanted][:100]

    ended = [r for r in records if r["state"] in ("done", "failed") and number_of(r.get("finished_at"))]
    used = [r for r in ended if datetime.date.fromtimestamp(number_of(r["finished_at"])) == today]
    ended = [r for r in ended if r.get("kind") != "firstpass"]   # a question inside a Claude job is not a job that went local
    of_today = [r for r in used if r.get("kind") != "firstpass"]
    claude, causes = claude_today(state, today)
    return {"running": listed("running", "started_at"), "queued": listed("queued", "queued_at"),
            "done_today": sum(r["state"] == "done" for r in of_today),
            "failed_today": sum(r["state"] == "failed" for r in of_today),
            "claude_today": claude, "causes_today": causes,
            "tokens_today": int(sum(number_of(r.get(key)) for r in used
                                    for key in ("input_tokens", "cache_read_tokens", "output_tokens"))),
            "failed_recent": any(r["state"] == "failed" and r["finished_at"] >= now - 3600 for r in ended)}


# ---- measured: the same task done with and without the lane ---------------------------------------------------------

def measured_path():
    return os.path.join(state_dir(), "measured.jsonl")


def measurements():
    """{(use, case): row}; a case measured again replaces its row."""
    rows = {}
    try:
        with open(measured_path(), encoding="utf-8", errors="replace") as fh:
            for line in fh:
                try:
                    row = json.loads(line)
                    if int(row["with"]) >= 0 and int(row["without"]) >= 0:
                        rows[(row["use"], row["case"])] = row
                except (ValueError, KeyError, TypeError, OverflowError):
                    continue
    except OSError:
        pass
    return rows


def measure(args, stdout):
    if not re.fullmatch(r"[a-z][a-z0-9-]{0,30}", args.case) or args.tokens_with < 0 or args.tokens_without < 0:
        raise refuse("usage", "--case is a short word without content, and the tokens are whole numbers")
    row = {"use": args.use, "case": args.case, "with": args.tokens_with, "without": args.tokens_without,
           "with_verdict": args.with_verdict, "without_verdict": args.without_verdict,
           "date": datetime.date.today().isoformat()}
    os.makedirs(state_dir(), mode=0o700, exist_ok=True)
    with os.fdopen(os.open(measured_path(), os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600), "a",
                   encoding="utf-8") as fh:
        fh.write(json.dumps(row) + "\n")
    return 0


def measured_report(stdout):
    """Nothing on a machine without the lane and without a measurement."""
    rows = measurements()
    if not rows and not lane_is_set_up():
        return 0
    print("Claude tokens with and without the local lane, per use:", file=stdout)
    for use in USES:
        state = "off" if switched_off(use, DIRECT.get(use) or WATCHED[use], stdout) else "on"
        cases = [row for (name, _), row in rows.items() if name == use]
        if not cases:
            print("  %-10s %-4s not measured" % (use, state), file=stdout)
            continue

        def side(key):
            judged_rows = [r[key + "_verdict"] for r in cases if r.get(key + "_verdict")]
            good = ", good %d of %d" % (judged_rows.count("good"), len(judged_rows)) if judged_rows else ""
            return "%s %d%s" % (key, sum(int(r[key]) for r in cases), good)

        print("  %-10s %-4s %d case(s): %s | %s" % (use, state, len(cases), side("with"), side("without")), file=stdout)
    return 0


# ---- commands ------------------------------------------------------------------------------------------------------

def parse_args(argv):
    p = argparse.ArgumentParser(prog="local-job", description="Read-only jobs on a local model (loopback only).")
    sub = p.add_subparsers(dest="command", required=True)
    run = sub.add_parser("run", help="run one job; the question is read from stdin")
    run.add_argument("--kind", required=True, help="an allowed kind of the config (default: lookup, extract)")
    run.add_argument("--dir", default=".", help="folder the session may read (default: the current one)")
    run.add_argument("--title", help="3-5 words for the record and the HUD; no content of the question")
    run.add_argument("--expect", type=int, help="how many items a JSON answer must hold")
    run.add_argument("--timeout", type=float, help="seconds for the session (default: the config, 600)")
    run.add_argument("--wait", type=float, help="seconds to wait for a free slot (default: the config, 1800)")
    run.add_argument("--form", choices=("places",), help="lookup: a list of path:line | quote, left to the caller to check")
    run.add_argument("--second", action="store_true", help="the config's second_model, not its model")
    run.add_argument("--checks", help="acceptance checks file, bound to the job before it runs")
    run.add_argument("--for", dest="for_job", type=acceptance.job_number,
                     help="the Claude job this is the local try of; needs --checks, which are run on the answer")
    run.add_argument("--no-checks", help="why this job has no acceptance checks")
    run.add_argument("--card-kind", choices=("firstpass",), help="whose scorecard and record kind (first-pass.py)")
    run.add_argument("--file", action="append", help="picture, batch: a file inside --dir (repeatable, or a pattern)")
    run.add_argument("--answer", choices=("yes-no", "value"), help="picture: the form of the answer (yes-no)")
    run.add_argument("--piece-bytes", type=int, help="batch: the most text in one request (24000, less for a small context)")
    run.add_argument("--only", help="batch: only these piece numbers (n,n), e.g. the missing_pieces of a run")
    for name in ("on", "reset"):
        sub.add_parser(name, help="picture, batch, firstpass: is it on / start the self-watch over").add_argument("kind",
                                                                                                   choices=[*DIRECT, *WATCHED])
    sub.add_parser("room", help="ask before any heavy local program: is there memory for it now? (exit 0, or 9)") \
        .add_argument("gb", type=size_in_gb, help="the memory the program will take, in GB")
    sub.add_parser("check", help="prove the lane is local; starts nothing")
    sub.add_parser("fence-check", help="macOS: the fence holds and the probe notices an open one")
    sub.add_parser("hud-probe", help="for the HUD: Ollama up and the model in memory, as JSON")
    sub.add_parser("hud-jobs", help="for the HUD: the local jobs, as JSON")
    sub.add_parser("measured", help="Claude tokens with and without the lane, per use")
    one = sub.add_parser("measure", help="record one task done with and without the lane")
    one.add_argument("--use", required=True, choices=USES)
    one.add_argument("--case", required=True)
    for side in ("with", "without"):
        one.add_argument("--" + side, dest="tokens_" + side, type=int, required=True, help="Claude tokens " + side)
        one.add_argument("--%s-verdict" % side, choices=("good", "redone"))
    return p.parse_args(argv)


def handle_signals():
    """End through the normal exit path, so the session is killed, its folder removed and the record closed."""
    for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(sig, lambda number, frame: sys.exit(128 + number))


def direct_chat(config, host, port, entry, loaded, stay, timeout, think):
    """One request to the model for local_direct. The context stays the loaded one; stay is the seconds another program's
    model had left when the job found it, so the keep-alive is never made shorter than it was."""
    context = loaded["context_length"]
    options = {"temperature": 0, "num_predict": max(256, min(8192, context // 2))}
    if is_mlx(entry):
        options["num_ctx"] = context
    keep = -1 if stay > 10 * 365 * 86400 else max(config["keep_alive"], int(stay))   # -1: pinned stays pinned

    def chat(body):
        body.update(model=config["model"], stream=False, think=think, keep_alive=keep, options=options)
        reply = call(host, port, "/api/chat", body, timeout)
        message, used = reply.get("message"), reply.get("prompt_eval_count") or 0
        if reply.get("done_reason") == "length" or used >= context - 16 or not isinstance(message, dict):
            raise local_direct.Unusable
        return str(message.get("content") or ""), used, reply.get("eval_count") or 0
    return chat


def memory_stop():
    try:
        return "memory" if read_pressure() > 1 else None
    except (OSError, ValueError, subprocess.SubprocessError):
        return "memory"


def run_job(args, stdin, stdout, stderr, claude, sandbox):
    if args.for_job is not None and (not args.checks or args.form):
        raise refuse("usage", "--for needs --checks, and does not go with --form")
    config = load_config()
    direct = args.kind in DIRECT and args.kind not in config["kinds"]
    if direct:
        why = switched_off(args.kind, DIRECT[args.kind], stdout, need_setup=False)   # prove_local says the rest
        if why:
            raise Fail(10, "off", "off: " + why)
        kind = {"check": "none"}
    else:
        kind = config["kinds"].get(args.kind)
        if kind is None:
            raise refuse("kind", "kind not allowed on the local lane (allowed: %s)"
                         % (", ".join(config["kinds"]) or "none"))
    for option, owner in (("file", None), ("answer", "picture"), ("piece_bytes", "batch"), ("only", "batch")):
        if getattr(args, option) is not None and not (direct and owner in (None, args.kind)):
            raise refuse("usage", "--%s goes with --kind %s" % (option.replace("_", "-"), owner or "picture or batch"))
    if args.form:
        if args.kind != "lookup":
            raise refuse("usage", "--form places goes with --kind lookup")
        kind = {"check": "none", "hint": PLACES_HINT}
    if args.second:
        if not config["second_model"]:
            raise refuse("second-model", "the config names no second_model")
        config["model"] = config["second_model"]
    if args.wait is not None:
        if not 0 < args.wait <= 86400:
            raise refuse("usage", "--wait must be positive")
        config["queue_timeout"] = args.wait
    elif args.for_job is not None:   # a Claude job waits for this: never long
        config["queue_timeout"] = min(config["queue_timeout"], FOR_WAIT)
    if kind["check"] == "json" and (args.expect is None or args.expect < 1):
        raise refuse("usage", "this kind needs --expect <number of items>")
    timeout = args.timeout if args.timeout is not None else config["timeout"]
    if not 0 < timeout <= 86400:
        raise refuse("usage", "--timeout must be positive")
    folder = readable_dir(args.dir)
    if args.checks:
        try:
            acceptance.read_checks(args.checks)
        except acceptance.Bad as exc:
            raise refuse("checks", str(exc))
    prompt = stdin.read(MAX_PROMPT_BYTES + 1)
    if len(prompt) > MAX_PROMPT_BYTES or not prompt.strip():
        raise refuse("usage", "the question on stdin must hold 1 to %d bytes" % MAX_PROMPT_BYTES)
    requests, texts, limit, asked, positions = None, None, None, None, None
    if not direct:
        claude = claude or shutil.which("claude") or os.path.expanduser("~/.local/bin/claude")
        if not os.access(claude, os.X_OK):
            raise refuse("usage", "claude not found")
    elif args.kind == "picture":
        requests = local_direct.picture_requests(folder, args.file, prompt.decode("utf-8", "replace"))
    else:
        asked = prompt.decode("utf-8", "replace").strip()
        texts = local_direct.batch_texts(folder, args.file)
        limit = local_direct.piece_limit(config["context"], args.piece_bytes)
        only_pieces([], args.only)   # its form; the numbers are read against the cut of the context that runs
        requests = local_direct.batch_requests(texts, limit)
    proof = prove_local(config, sandbox)
    entry = proof[2]
    if texts:
        requests = batch_cut(texts, limit, proof[3])
        requests, positions = only_pieces(requests, args.only)
    if args.kind == "picture" and direct and "vision" not in entry["capabilities"]:
        raise refuse("no-vision", "Ollama does not list \"vision\" for this model, so it cannot look at a picture")

    state = state_dir()
    now = time.time()
    prune(state, now)
    ident = "%d-%d" % (now, os.getpid())
    number = reserve_number()
    title = re.sub(r"[\x00-\x1f\x7f]", "", args.title or "local " + args.kind)[:60]
    kind_of_card = args.card_kind or args.kind
    record = {"id": ident, "job": number, "title": title, "kind": kind_of_card, "model": config["model"],
              "pid": os.getpid(), "state": "queued", "queued_at": now,
              "deadline": now + config["queue_timeout"] + 120}
    record_path = os.path.join(state, "jobs", ident + ".json")
    label = "r%s" % number if number is not None else ident
    bind_checks(number, args, stderr)
    save = lambda: write_private(record_path, json.dumps(record))
    save()
    slot, ran, own = None, False, None
    try:
        slot = acquire_slot(slot_dir(), config["queue_timeout"], config["max_jobs"])
        # again: the wait may have been long, and the model, the server or the memory may have changed
        host, port, entry, loaded = wait_until_stable(config, sandbox, prove_local(config, sandbox))
        started = time.time()
        # the load and the session may each take the whole time limit
        record.update(state="running", started_at=started, deadline=started + 2 * timeout + 120)
        save()
        stay = seconds_left(loaded) if loaded else 0
        if loaded:
            own = own_size(config, loaded)
        else:
            loaded = load_model(config, host, port, entry, timeout)
            own = number_of(loaded.get("size")) or None
            if own:
                mark_own(config, host, port, own)
        record.update(memory_bytes=loaded.get("size"), context=loaded.get("context_length"))
        summary, rest = "", None
        if direct:
            if args.kind == "batch":   # another program may hold the model with a smaller context than the bound
                requests, positions = only_pieces(batch_cut(texts, limit, loaded), args.only)
            record["deadline"] = started + (3 * len(requests) + 1) * timeout + 120   # a piece may be asked in halves too
            save()
            # the trial: thinking helps with pictures (32 of 33, not 28) and hurts batches; only a model that has it
            think = args.kind == "picture" and "thinking" in entry["capabilities"]
            chat = direct_chat(config, host, port, entry, loaded, stay, timeout, think)
            watch = MemoryWatch(config, host, port, entry, own, timeout)
            ran = True
            if args.kind == "picture":
                reason, answer, used, summary = local_direct.run_pictures(requests, args.answer == "value", chat, watch)
            else:
                reason, answer, used, summary, rest = local_direct.run_batch(requests, asked, folder, chat, watch,
                                                                             args.expect, positions)
            if watch.unloads:
                summary += " unloads=%d" % watch.unloads
            stats = {"tool_calls": 0, "input_tokens": used[0], "cache_read_tokens": 0, "output_tokens": used[1],
                     "denied": 0}
        else:
            with tempfile.TemporaryDirectory(prefix="local-job-") as scratch:
                os.mkdir(os.path.join(scratch, "config"), 0o700)
                question = prompt + b"\n\n" + kind.get("hint", "").encode()
                ran = True
                code, text = run_session(session_command(sandbox, port, claude, config["model"]), folder,
                                         session_env(scratch, base_url(host, port), config["model"]), question, timeout,
                                         slot, (lambda: memory_tight(config)) if config["memory_guard"] else None)
            whole, stats = read_stream(code, text)
            reason, answer = check_answer(kind["check"], whole, folder, args.expect)
            if answer.strip() != whole.strip():
                summary = "%s=1" % local_direct.DROPPED
        stopped = (reason or "").split(";")[0]   # a job stopped early: not now, or no answer at all
        if stopped == "memory" and own and config["memory_guard"]:   # our own model goes too, and stays out
            unload_own(config, host, port)
            own = None
        result = os.path.join(state, "results", ident + ".txt")
        write_private(result, answer if answer.endswith("\n") else answer + "\n")
        if rest:   # items without a quote that stands in the file: beside the result, never in it
            rejected = os.path.join(state, "results", ident + ".rejected.txt")
            write_private(rejected, rest + "\n")
            summary += " rejected=" + rejected
        record.update(stats, result=result, state="failed" if reason else "done", reason=reason,
                      finished_at=time.time())
        save()
        if not args.form:   # a job that memory or a silent server stopped says nothing about the model
            # a batch is checked here (quotes, the 9 of 10 line): within it is good, below it redone, until a reader says
            checked = direct and kind_of_card == "batch" and answer.strip() != "[]"   # no item, no quote checked
            passed = "good" if checked and not reason else "unmarked"
            score_card(number, kind_of_card, "redone" if reason and stopped not in ("memory", "no-answer") else passed)
        print("%s %s result=%s seconds=%.1f tokens=%d tool_calls=%d%s%s%s" % (
            label, record["state"], result, record["finished_at"] - record["started_at"],
            stats["input_tokens"] + stats["cache_read_tokens"] + stats["output_tokens"], stats["tool_calls"],
            " refused_reads=%d" % stats["denied"] if stats["denied"] else "", " " + summary if summary else "",
            " reason=%s" % reason if reason else ""), file=stdout)
        if stopped == "memory":
            print("local-job: not now: memory got tight during the run (%s); what was finished is in %s"
                  % (watch.why, result), file=stderr)
        if args.for_job is not None:
            note_try(args, number, folder, result, reason, stopped, stdout)
        return {"": 0, "memory": 9, "no-answer": 6}.get(stopped, 7)
    except BaseException as exc:
        # a session that ran and gave nothing is a result too; a load, a stop or a stop for memory is not
        if ran and not args.form and isinstance(exc, Fail) and exc.code != 9:
            score_card(number, kind_of_card, "redone")
        if isinstance(exc, Fail) and exc.code == 9 and own and config["memory_guard"]:
            unload_own(config, host, port)
            own = None
        record.update(state="failed", reason=getattr(exc, "reason", "stopped"), finished_at=time.time())
        save()
        if isinstance(exc, Fail):
            print("%s failed reason=%s" % (label, exc.reason), file=stdout)
        raise
    finally:
        if own:
            mark_own(config, host, port, own)
        if slot is not None:
            os.close(slot)


def ledger_file():
    out = subprocess.run(["bash", os.path.join(PLUGIN, "hud", "scripts", "ledger.sh"), "file"], capture_output=True,
                         text=True, timeout=30)
    return out.stdout.strip() if out.returncode == 0 else ""


def write_try(args, state, number, why, stdout):
    """<ledger>.tries/<n>.json: what job-route.py asks for before it lets the Claude job r<n> start. A job may make
    several steps: "kinds" keeps each kind's, and a later try or a refused file takes no passed or earlier one away."""
    try:
        ledger = ledger_file()
        if ledger:
            path = os.path.join(ledger + ".tries", "%d.json" % args.for_job)
            try:
                with open(path, encoding="utf-8") as fh:
                    kinds = dict(json.load(fh)["kinds"])
            except (OSError, ValueError, KeyError, TypeError):
                kinds = {}
            prior = kinds.get(args.kind)
            if not (prior and (prior.get("state") == "passed" or state == "refused")):
                kinds[args.kind] = {"state": state, "why": why}
            write_private(path, json.dumps(
                {"by": number, "kind": args.kind, "state": state, "why": why, "at": int(time.time()), "kinds": kinds}))
            print("try for r%d: %s" % (args.for_job, state), file=stdout)
            # what the gate sent local is the gate's own card, under its own key; local coding watches itself. One card a
            # job: good when any of its steps passed
            if state in ("passed", "failed") and args.kind != "code-small":
                passed = any(t.get("state") == "passed" for t in kinds.values())
                acceptance.mark(ledger + "#route", args.for_job, "local", "route", "good" if passed else "redone")
    except (OSError, subprocess.SubprocessError):
        print("local-job: the try for r%d could not be written" % args.for_job, file=sys.stderr)


def note_try(args, number, folder, result, reason, stopped, stdout):
    """Runs the job's acceptance checks on the answer and records the outcome for --for."""
    if stopped in ("memory", "no-answer"):
        return write_try(args, "unavailable", number, stopped, stdout)
    state = "failed"
    if not reason and number is not None:
        try:
            code = acceptance.run(ledger_file(), number, folder, result, {}, out=stdout)
            state = {0: "passed", 3: "unclear"}.get(code, "failed")
        except (acceptance.Bad, OSError, subprocess.SubprocessError):
            state = "failed"
    write_try(args, state, number, stopped, stdout)


def missed_try(args, fail, stdout):
    """A try the lane never gave an answer to: the lane's fault counts as a try, the caller's mistake does not. (A file
    the lane does not read is written as "refused", by main: it opens a reading class only.)"""
    if getattr(args, "for_job", None) is None or (fail.code == 2 and fail.reason in ("usage", "checks", "dir", "second-model")):
        return
    if fail.reason == "kind" and args.kind not in DEFAULT_CONFIG["kinds"] and args.kind not in DIRECT:
        return   # a mistyped kind; a real one the config leaves out is the lane's fault
    write_try(args, "failed" if fail.code in (4, 6) else "unavailable", None, fail.reason, stdout)


def ledger_checks(*words):
    try:
        return subprocess.run(["bash", os.path.join(PLUGIN, "hud", "scripts", "ledger.sh"), "checks"] +
                              [str(word) for word in words], capture_output=True, timeout=30).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def score_card(number, kind, verdict):
    """The scorecard, the launcher's own verdict: a reader's later one replaces it. A result is unmarked until its checks
    run (a batch is checked here); one that failed here is redone. Never fails the job."""
    if number is not None:
        ledger_checks("card", number, "--lane", "local", "--kind", kind, "--verdict", verdict, "--auto")


def bind_checks(number, args, stderr):
    """Binds --checks to the job's number (ledger.sh checks bind), or says that the job has none."""
    if args.checks:
        ok = number is not None and ledger_checks("bind", number, os.path.abspath(args.checks))
        if ok:
            ledger_checks("lane", number, "local")
        if not ok:
            raise refuse("checks", "the acceptance checks could not be bound to this job")
    elif not args.no_checks:
        print("local-job: note: no acceptance checks; give --checks <file> or say why with --no-checks \"<why>\"",
              file=stderr)


def fence_check(stdout, sandbox):
    """The real profile passes the probe, and the two open rules of the past do not: a probe that cannot fail proves nothing."""
    server = socket.socket()
    server.bind(("127.0.0.1", 0))
    server.listen()
    port = server.getsockname()[1]
    try:
        check_fence(sandbox, "127.0.0.1", port)
        for rule in ('(local ip "localhost:*")', '(remote ip "localhost:*")'):
            if run_probe(sandbox, fence_profile(port) + "(allow network* %s)" % rule, "127.0.0.1", port) == FENCED:
                raise refuse("fence", "the probe did not notice the open rule %s" % rule)
    finally:
        server.close()
    print("fence ok: one loopback port only, and the probe notices an open rule", file=stdout)
    return 0


def main(argv=None, stdin=None, stdout=None, stderr=None, claude=None, sandbox=SANDBOX):
    stdout, stderr = stdout or sys.stdout, stderr or sys.stderr
    args = None
    try:
        args = parse_args(argv)
        if args.command == "fence-check":
            return fence_check(stdout, sandbox)
        if args.command == "on":
            why = switched_off(args.kind, DIRECT.get(args.kind) or WATCHED[args.kind], stdout)
            print("%s: on" % args.kind if not why else "%s: off: %s" % (args.kind, why), file=stdout)
            return 10 if why else 0
        if args.command == "reset":
            reset_watch(args.kind)
            return 0
        if args.command in ("hud-probe", "hud-jobs"):
            seen = hud_probe() if args.command == "hud-probe" else hud_jobs(state_dir(), time.time())
            print(json.dumps(seen), file=stdout)
            return 0
        if args.command == "room":
            return room(args.gb, stdout)
        if args.command == "measure":
            return measure(args, stdout)
        if args.command == "measured":
            return measured_report(stdout)
        if args.command == "check":
            config = load_config()
            host, port = prove_local(config, sandbox)[:2]
            print("local: ok url=%s model=%s kinds=%s" % (base_url(host, port), config["model"],
                                                          ",".join(config["kinds"])), file=stdout)
            return 0
        return run_job(args, stdin or sys.stdin.buffer, stdout, stderr, claude, sandbox)
    except Fail as exc:
        print("local-job: %s" % exc, file=stderr)
        missed_try(args, exc, stdout)
        return exc.code
    except local_direct.Refused as exc:
        print("local-job: %s" % refuse(exc.reason, str(exc)), file=stderr)
        # a file the lane does not read is its refusal, and as a step of a Claude job it never holds that job up
        if exc.reason == "file" and getattr(args, "for_job", None) is not None:
            write_try(args, "refused", None, exc.reason, stdout)
        return 2


if __name__ == "__main__":
    handle_signals()
    sys.exit(main())
