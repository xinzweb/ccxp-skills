#!/usr/bin/env python3
"""A fake hook parent for bus_watch_signals.bats (T20261220-279524).

Starts <cmd> the way Claude Code starts a hook (stdin /dev/null, stdout and stderr piped, default signal dispositions: a bash `&` job
would ignore INT and QUIT, which hides them from a trap), optionally waits for a pid file, sends one signal, and prints how the child ended:
  rc=<n>        exit status; a negative n means the child died from signal -n (the case a harness reports as "exited with code 128+n")
  alive=<0|1>   whether the child was still running just before the signal
  elapsed=<s>   seconds from the signal to the end
The child's stderr is copied to this script's stderr.
"""
import argparse, os, signal, subprocess, sys, time

ap = argparse.ArgumentParser()
ap.add_argument("--pidfile", help="wait until this file exists before going on")
ap.add_argument("--signal", help="signal name to send (TERM, URG, ...); none: just wait for the child")
ap.add_argument("--hold", type=float, default=0.4, help="seconds to wait after the pid file shows up")
ap.add_argument("--then", help="shell command to run after the hold (e.g. send a note)")
ap.add_argument("--timeout", type=float, default=20)
ap.add_argument("cmd", nargs="+")
a = ap.parse_args()

p = subprocess.Popen(a.cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
if a.pidfile:
    t0 = time.time()
    while not os.path.exists(a.pidfile) and p.poll() is None and time.time() - t0 < 10:
        time.sleep(0.05)
time.sleep(a.hold)
if a.then:
    subprocess.run(a.then, shell=True, check=False)
print("alive=%d" % (1 if p.poll() is None else 0))
t1 = time.time()
if a.signal and p.poll() is None:
    os.kill(p.pid, getattr(signal, "SIG" + a.signal))
try:
    out, err = p.communicate(timeout=a.timeout)
except subprocess.TimeoutExpired:
    p.kill()
    out, err = p.communicate()
    print("rc=TIMEOUT")
else:
    print("rc=%d" % p.returncode)
print("elapsed=%.1f" % (time.time() - t1))
sys.stderr.write(err.decode("utf-8", "replace"))
