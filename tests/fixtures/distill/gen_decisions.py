"""gen_decisions.py N -- print a decisions log with N active decisions (deterministic), for perf tests."""
import json
import sys

N = int(sys.argv[1])
vocab = ("merge checks required admin bypass autopilot slots urgent slack channel posting customer tickets "
         "commit titles description profile agenda weekly script hook gate rebase persona skill ledger "
         "workflow parallel review reviewer pipeline release version nightly alerts handle quickly "
         "decision retire support issue closure regression coverage fixture clone branch worktree "
         "journal queue priority claim stage design task backlog").split()
scopes = ["global", "repo:demo", "global", "repo:other"]
decs = []
for i in range(1, N + 1):
    words = [vocab[(i * 7 + k * 13) % len(vocab)] for k in range(9)]
    if i % 11 == 0:
        words.insert(3, "never")
    decs.append({"ref": "d%d" % i, "text": " ".join(words) + (" see d%d" % (i - 1) if i % 17 == 0 else ""),
                 "quote": "", "source": "r1", "scope": scopes[i % 4], "context": "",
                 "added_at": "2026-11-%02dT10:00:00Z" % (1 + i % 28), "status": "active",
                 "superseded_by": "", "reason": "", "closed_at": ""})
print(json.dumps({"schema": 1, "counter": N, "decisions": decs}))
