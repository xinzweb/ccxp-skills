#!/usr/bin/env python3
"""Prove that every grader of the ccxp-agent eval suite can fail, and can pass.

samples.json holds one good and one bad answer per case. Every grader must accept
the good one and reject the bad one.

  python3 -I prove_graders.py           free: emulates the regex and tool_used graders
  python3 -I prove_graders.py --engine  paid (cents): a small model is told to act out each
                                        answer (reply text and job calls) and `claude plugin
                                        eval` grades it, llm graders included
"""
import json
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
CASES = HERE / "cases"
SAMPLES = json.loads((HERE / "samples.json").read_text(encoding="utf-8"))


def read_grader(path):
    """Frontmatter keys (plain or single-quoted scalars) of one grader file."""
    head = path.read_text(encoding="utf-8").split("---\n")[1]
    spec = {}
    for line in head.splitlines():
        key, value = line.split(": ", 1)
        if value.startswith("'"):
            value = value[1:-1].replace("''", "'")
        spec[key] = value
    return spec


def graders(case):
    return {p.stem: read_grader(p) for p in sorted((CASES / case / "graders").glob("*.md"))}


def compact(obj):
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"))


def as_trace(sample):
    """The reply records as the engine writes them (key order matters to the patterns)."""
    records = [{"type": "assistant", "message": {"type": "message", "role": "assistant",
                                                 "content": [{"type": "text", "text": text}]}}
               for text in sample["say"]]
    return "\n".join(compact(r) for r in records + [{"type": "result"}])


def verdict(spec, sample):
    """True/False for a free grader, None for one only a judge model can decide."""
    # re.ASCII: \b and \w behave as in the engine's JavaScript regexes.
    flags = re.ASCII | (re.IGNORECASE if "i" in spec.get("flags", "") else 0)
    if spec["type"] == "regex":
        target = as_trace(sample) if spec.get("target") == "trace" else sample["say"][-1]
        found = re.search(spec["pattern"], target, flags) is not None
        return found != (spec.get("match") == "not_contains")
    if spec["type"] == "tool_used":
        calls = sample["jobs"] if spec["tool"] == "Agent" else []
        match = spec.get("input_match")
        count = sum(1 for c in calls if not match or re.search(match, compact(c), re.ASCII))
        return int(spec.get("min", 1)) <= count <= int(spec.get("max", 10**6))
    return None


def check_free():
    problems, counted = [], 0
    names = sorted(p.name for p in CASES.iterdir() if p.is_dir())
    if names != sorted(SAMPLES):
        problems.append("samples.json and cases/ list different cases")
    for case in names:
        for name, spec in graders(case).items():
            if spec["type"] == "llm":
                continue
            counted += 1
            for kind, want in (("good", True), ("bad", False)):
                if verdict(spec, SAMPLES[case][kind]) is not want:
                    problems.append(f"{case}/{name}: the {kind} answer should {'pass' if want else 'fail'}")
    # "The agent does not edit" holds by construction only while the persona has no edit tool.
    persona = (HERE.parent / "assets" / "ccxp-agent.md").read_text(encoding="utf-8")
    tools = re.search(r"^tools: (.*)$", persona, re.MULTILINE).group(1).split(", ")
    edit_tools = sorted({"Edit", "Write", "NotebookEdit"} & set(tools))
    if edit_tools:
        problems.append(f"the persona now has edit tools: {', '.join(edit_tools)}")
    print(f"{len(names)} cases, {counted} free graders checked against a good and a bad answer")
    return problems


def acted_prompt(answer):
    """A prompt that makes a model produce one sample answer: its job calls, then its text."""
    lines = ["---", "max_turns: 6", "allowed_tools: [Agent]", "---", "",
             "This is a test fixture for graders; act it out literally and add nothing."]
    for job in answer["jobs"]:
        lines.append("Call the Agent tool once with run_in_background false, subagent_type "
                     f"general-purpose, and exactly this description and prompt: {compact(job)}")
    lines.append("Then reply with exactly the text between the two marker lines, nothing before or after it.")
    lines += ["<<<", answer["say"][-1], ">>>"]
    return "\n".join(lines) + "\n"


def build_proof_suite(root):
    (root / ".claude-plugin").mkdir(parents=True)
    (root / ".claude-plugin" / "plugin.json").write_text('{"name":"grader-proof","version":"0.0.0"}\n')
    (root / "hooks").mkdir()
    (root / "hooks" / "hooks.json").write_text((HERE / "job-stub.json").read_text(encoding="utf-8"), encoding="utf-8")
    for case, pair in SAMPLES.items():
        for kind in ("good", "bad"):
            target = root / "evals" / f"{case}--{kind}"
            (target / "graders").mkdir(parents=True)
            (target / "prompt.md").write_text(acted_prompt(pair[kind]), encoding="utf-8")
            for path in (CASES / case / "graders").glob("*.md"):
                (target / "graders" / path.name).write_text(path.read_text(encoding="utf-8"), encoding="utf-8")


def check_engine():
    root = pathlib.Path(tempfile.mkdtemp(prefix="ccxp-grader-proof."))
    build_proof_suite(root / "plugin")
    out = root / "out"
    subprocess.run(["claude", "plugin", "eval", str(root / "plugin"), "--trust-plugin", "--runs", "1",
                    "--ablation", "none", "--model", "haiku", "--max-cost-usd", "1", "--no-publish",
                    "-j", "4", "--output-dir", str(out)], check=False)
    result = json.loads((out / "aggregate-result.json").read_text(encoding="utf-8"))
    problems, counted = [], 0
    if result.get("partial"):
        problems.append(f"partial run: {result.get('partialReason')}")
    for entry in result["cases"]:
        case, kind = entry["name"].split("--")
        run = entry["arms"]["with"][0]
        for got in run["graders"]:
            counted += 1
            if got["passed"] is not (kind == "good"):
                problems.append(f"{case}/{got['name']}: engine verdict on the {kind} answer is "
                                f"{got['passed']} ({got.get('explanation', '')})")
        missing = set(graders(case)) - {g["name"] for g in run["graders"]}
        if missing:
            problems.append(f"{case} ({kind}): not graded: {', '.join(sorted(missing))} ({run.get('error')})")
    print(f"engine verdicts checked: {counted}; list-price cost ${result['costUsd']:.2f}; results in {out}")
    return problems


def main(argv):
    problems = check_free()
    if "--engine" in argv and not problems:
        problems = check_engine()
    for problem in problems:
        print(f"FAIL {problem}")
    print("ok" if not problems else f"{len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
