#!/usr/bin/env python3
"""The dispatch command of the persona's "Writing a job prompt" with its placeholders filled, as the dispatcher would type it.

usage: persona_dispatch_command.py <persona.md> <words file> <plugin dir> <repo> <checks json>
The owner's words go in wherever the persona puts <user's words> (tests/dispatch.bats, T20261230-418512).
"""
import re
import sys

persona, words_file, plugin, repo, checks = sys.argv[1:]
with open(persona, encoding="utf-8") as handle:
    section = handle.read().split("## Writing a job prompt", 1)[1]
block = re.search(r"```bash\n(.*?)```", section, re.S).group(1)
with open(words_file, encoding="utf-8") as handle:
    words = handle.read().rstrip("\n")
for name, value in (("<plugin-dir>", plugin), ("<3-5 words>", "Fix the cart"), ("<abs path>", repo), ("<c>", "code"),
                    ("<m>", "sonnet"), ("<goal>", "Make the cart keep its items."),
                    ("<checks JSON: agent-pairing/delivery.md>", checks), ("<user's words>", words)):
    if name not in block:
        sys.exit("the persona's command has no " + name)
    block = block.replace(name, value)
sys.stdout.write(block)
