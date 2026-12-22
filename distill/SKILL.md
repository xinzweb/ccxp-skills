---
name: distill
description: Use when the user explicitly asks to distill the agent's decisions, to review them against the persona, skills and scripts, or when /retro Phase 4f runs the persona review
argument-hint: "[review | apply | d<n>]"
---

Move the agent's decisions down the distill chain: decision, then persona, then skill, then tool. Each decision goes to the lowest stage that can hold it. The deterministic half is `distill/scripts/persona-review.sh`; this skill holds the judgment and the owner-approval rules.

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

## Argument

`$ARGUMENTS` is optional:

- `/distill` or `/distill review` (default) — dry-run proposal over all active decisions; writes nothing.
- `/distill d<n>` — the same dry-run for one decision (`--ref d<n>`), e.g. `/distill d155`.
- `/distill apply [d<n>]` — files the conversion tasks and runs `retire-enforced --apply`, for all decisions or the one named.

`P=<skills-root>/distill/scripts/persona-review.sh`; add `--repo <dir>` for a repo other than this one. `/retro` Phase 4f calls this skill (`/distill review` for the report, `/distill apply` where the retro run is allowed to file tasks).

## The last stage: tools

A tool is a named function with typed inputs and a structured result, built from a skill. The agent calls it directly instead of reading the skill and composing a shell command. This is the target stage: the rule by itself creates no tool.

- **Engine**: a tested script stays under the tool. Hooks, lints and CI gates that must act without the agent's choice stay what they are.
- **Build one** when the operation is called often, has fixed inputs, and composing the command goes wrong. Do not build one for rare use, for judgment work, or where a hook does it better.
- **Cap**: every tool costs context, so the total number of tools has a cap (the number comes with the pilot).
- **Owner-only actions** (releases, deletes, authorizations, recording decisions) get no tool without the owner's word.
- **Until a tool exists**, the script is used as before.
- The `script-or-hook` bucket now feeds this stage: its script rows that pass the Build-one test are tool candidates. Bucket names and scripts are unchanged.

## Workflow

Applies when the ccxp-agent persona (`agent-pairing/assets/ccxp-agent.md`) and a decisions log exist; otherwise report "no persona review" and stop.

### 1. Review (every form)

1. `bash $P size`, `bucket`, `overlap` (add `--ref d<n>` for a single decision) and `ledger.sh decision review`. `bucket` rows are hints (confirm against the text): ref, bucket, reason, target stage, target repo. Buckets: persona, skill-task, script-or-hook (a script, gate, lint or hook can enforce it), profile-config, keep-in-log, already-covered, retire, contradiction.
2. `bash $P tasks`: one row per proposed conversion, `file` or `exists:<task>` (an open task already names the ref).
3. `bash $P retire-enforced` (dry-run): `would-retire` and `pending` rows for decisions with `enforced-by` (set with `ledger.sh decision enforce <ref> <path or PR>`).
4. `bash $P commands`: the non-enforced retire hints; these go to the owner, never run here.

### 2. Apply (`apply` only)

1. File each `file` row with `/task new` (default tier, staged) in its target repo: one task per decision, goal in the owner's words, body naming the decision refs, the persona/skill/script target path or PR, and the retire reason. Skip `exists:` rows.
2. `bash $P retire-enforced --apply`: retires a decision whose `enforced-by` is a merged PR number or a file on origin/main and that a task names together with the ref. Pending rows stay.

### 3. Report

Size line (persona bytes, cap, headroom), bucket counts, filed tasks (ref to task), retirements applied, pending enforcements, retire commands for the owner, contradictions as questions.

## Important Notes

- Retire or consolidate only with the owner's approval. The one exception is `retire-enforced` (owner rule d155 and its follow-ups, `agent-pairing/decisions.md` "Distill and retire"), and only for a merged or on-main target that a task names.
- Never edit the persona; offer one docs PR instead. Persona edits cost bytes: every addition needs an equal trim (`size` shows the headroom).
- Never run `decision add` or `decision supersede`, never write the decisions log by hand, never write secrets into tasks or reports.
- Do not run `apply` against the owner's live decisions file unless the owner asked for it; `review` is always safe.
- Related: T20261124-607534 (enforced-by field and `retire-enforced`), epics E2 and E4, `agent-pairing/concepts.md`.
