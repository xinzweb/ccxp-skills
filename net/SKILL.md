---
name: net
description: "Use when on macOS and network is degraded in a travel or cross-border context (GFW, carrier throttle, MTU black hole, DNS poisoning, VPN), or for a pre or post-trip checklist; not for routine home or office Wi-Fi"
argument-hint: "help [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the net family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `help [pre-trip \| post-trip]  (no args = live diagnostic)` | diagnose a degraded network on the road | `verbs/help.md` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
5. In a verb file, `$ARGUMENTS` and "the arguments" mean the arguments after the verb word.
