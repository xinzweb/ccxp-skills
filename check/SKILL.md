---
name: check
description: "Use when the user explicitly asks to score a design doc (design), measure code quality on a task's touched files (probe), check a change for secret-handling problems (secrets), proof-read a markdown doc (docs), run the full self-check of all skills (skills), or when about to declare work done without fresh evidence (done)"
argument-hint: "design | probe | secrets | docs | done | skills [args]"
---

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

One router for the check family. Read the verb file and follow it exactly; load nothing else.

## Argument

`<verb> [args]`; no verb prints the table below.

## Verbs

| Verb | Meaning | File to load |
|---|---|---|
| `design <task-file> [--kind code\|docs] [--threshold N] [--json]` | deterministic 0-100 structural score of a design doc | `verbs/design.md` |
| `probe --task <T-id> (--range <git-range> \| --files <csv>) [--repo-root <path>] [--date YYYY-MM-DD] [--design-score N] [--json]` | record and warn on code quality of the touched files | `verbs/probe.md` |
| `secrets [base-ref]` | secret-handling lint on the diff, masked findings | `verbs/secrets.md` |
| `docs <md-file> [<parallel-md-file>] [--glossary <tsv>] [--glossary-md <glossary.md>] [--report <path>]` | sentence-level consistency check of a markdown doc | `verbs/docs.md` |
| `skills [--repo <url\|path>] [--dry-run] [--only <unit,…>]` | full self-check of the plugin; proven findings become tasks, nothing is mended | `verbs/skills.md` |
| `done pre-pr \| pr-loop \| post-merge` | fresh evidence before saying done, ready, green or fixed | `verbs/done.md` |

## Workflow

1. Take the first word of the arguments as the verb; the rest are the verb's arguments.
2. No verb: print the table above and stop. Never default to a verb.
3. Unknown verb: print the table and the nearest verb, and stop. Never guess.
4. Known verb: read `<this skill's Base directory>/verbs/<verb>.md` and follow it, passing the remaining arguments unchanged.
5. In a verb file, `$ARGUMENTS` and "the arguments" mean the arguments after the verb word.
