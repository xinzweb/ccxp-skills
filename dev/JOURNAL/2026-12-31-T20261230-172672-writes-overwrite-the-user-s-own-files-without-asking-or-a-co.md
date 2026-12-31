---
status: Done
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Writes overwrite the user's own files without asking or a copy"
claimed_by:
claimed_role:
claimed_session:
scheduled: 2026-12-28
---

# T20261230-172672: Writes overwrite the user's own files without asking or a copy

## Problem

- Setup, toggle, translate and compact scripts replace an existing file without checking what is in it.
- `1password-env-setup/scripts/1password-env-setup.sh:69` (medium): /env setup overwrites any existing hand-written .envrc with the template, with no backup, no diff and no question; only 'wrote: .envrc' is printed. An .envrc is often untracked or ignored, so its lines are lost. The verb file's note even starts 'Never overwrites a hand-edited .envrc silently' and then says any differing file is replaced.
  - Proof: Ran the script on a copy (stub op/direnv): hand-written .envrc replaced, only 'wrote:' printed, no copy of old lines left; setup.md:106-111 says replacement is intended, under a heading that says never silently
- `1password-env-setup/scripts/1password-env-setup.sh:69` (medium): /env setup replaces any existing .envrc with its own template: the user's exports and direnv rules are lost, with no backup, no warning and no question (the output only says 'wrote:'). The verb file even heads the rule 'Never overwrites a hand-edited .envrc silently' (env/verbs/setup.md:106) while its body says any other .envrc is replaced.
  - Proof: Same run as `1password-env-setup/scripts/1password-env-setup.sh:69`: old .envrc lines gone, rc=0; replacement is documented in setup.md:108, so a design hazard rather than an undocumented bug
- `hud/config.ts:144` (medium): `/hud on` or `/hud off` erases every setting in the user's ccxp-hud.json when the file does not parse (for example one trailing comma): the whole file is replaced by {"enabled": ...} with no backup and no warning, so hand-written keys such as `issues`, `ci`, `queue` and `fields` are lost. An unreadable file is treated as empty the same way. `/hud config` guards against this (isRewritable); the toggle does not.
  - Proof: withEnabled on a trailing-comma file returns only {enabled:false}; register.tsx writes it with no isRewritable check. Needs an already unparsable file.
- `translate/verbs/patent.md:35` (medium): A second run of /translate patent silently overwrites the Chinese markdown beside the DOCX, including its hand-reviewed ASCII figures and any manual edits (or a same-named .md the user wrote). The only overwrite question is about the English file in en/, and --cn-only skips even that.
  - Proof: patent.md:28 asks only about en/; pandoc -o over an existing draft.md in scratch returned rc=0 and replaced the hand-edited text.
- `agent-pairing/scripts/agent-pairing.sh:108` (medium): When the profile's settings.json is a symlink (dotfiles setups), turning agent pairing on or off replaces the link with a regular file of mode 755: a settings file that was private (600) and may hold tokens becomes readable by every local user, and the linked original silently stops being the live settings.
  - Proof: Copy of agent-pairing.sh on a scratch profile with a symlinked 600 settings.json: link became a regular -rwxr-xr-x file, target left unchanged.
- `translate-patent/scripts/postprocess.py:269` (medium): For a draft that does not have the separate abstract drawing of a filed patent, the required post-process step damages the document: the drawings are labelled as the abstract drawing, figure numbers in the text are shifted by one while the captions are not, and a short claim can be moved out of the claims section into the specification.
  - Proof: Ran postprocess.py --lang zh: refs became 2 and 3, captions stayed 1 and 2 under the abstract-drawing heading, claim 2 moved under the specification, claims heading empty.
- `translate-patent/scripts/postprocess.py:317` (medium): The first run of figures is always taken to be the abstract drawing. When a document's only figures are the appendix drawings at the end, they are headed 'Abstract Drawing', the 'Claims' heading lands after them at the end of the file, and every figure reference in the text is shifted by one while the captions are not: the translated patent then points at the wrong figures.
  - Proof: Same run as `translate-patent/scripts/postprocess.py:269`: the trailing figure group was headed abstract drawing, Claims landed at end of file, references shifted.
- `_journal/compact.sh:230` (medium): Running the compaction again for a month after one more file of that month has landed overwrites the digest with only the new file. All rows of the first run vanish from the digest, although the script and README call it idempotent.
  - Proof: Scratch repo: compact, add late 2026-11 task, compact again: digest lists only the late id, 'Files archived: 1'; _journal/README.md:9 says idempotent
- `_journal/compact.sh:265` (medium): Running journal-compact again for a month that gained a late entry overwrites that month's digest with only the new entry. All rows from the first compaction disappear from the digest.
  - Proof: Reproduced with `_journal/compact.sh:230`: second run overwrote the digest; the guard at compact.sh:252 only covers n == 0
- `skill-conventions/scripts/skill_feedback.py:27` (medium): Skill feedback logged from an installed plugin is written inside the versioned plugin folder, not a repo or the profile. The next plugin update leaves it behind, so the recorded corrections never reach the improvement loop. 'skill_eval.py --record' does the same with eval results.
  - Proof: Read log_path() and REPO = parents[2] (plugin root) with SKILL.md 102-103 invoking via <skills-root>; grep found nothing that sets SKILL_FEEDBACK_LOG or limits it to a checkout.

## Wanted

- An existing file that differs is kept, merged or backed up, and the user is told; a file that cannot be parsed is not rewritten.

## Test that is red today

- BATS: /env setup leaves a hand-written .envrc unchanged and says so.

## TLDR

- **Type**: bug
- **Problem**: several scripts write over a file the user wrote, with no copy and often no word.
- **Solution**: keep it (leave it, merge into it, or copy it beside itself and name the copy), never rewrite what cannot be read, and write through a symlink.

## Context

- Design approved in-conversation 2026-12-31 (the owner: "84 go"); no design PR.
- Verified on `main` at f9436df6 by the runs quoted above, and each fix starts from a red test.
- The ten bullets are seven faults: bullets 1 and 2, 6 and 7, 8 and 9 each describe one.

## Root cause

- Each writer was written for a first run: `5afe8358` (initial public release) has `printf >"$target"`, `pandoc -o` and `mv` over the path with no look at what is there. Oversight, not a decision, except `.envrc`, whose replacement `env/verbs/setup.md` documented.

## Solution

- `_files/keep-copy.sh`: the one copy step (`<path>.bak-<time>`, `--secret` for mode 600 and git-ignore) and the one link follower.
- `.envrc` not written by `/env setup`: left alone, the lines to add printed, no `direnv allow`. One it wrote and the user changed: copied, then replaced.
- HUD toggle and `/hud config`: a file that does not parse or cannot be read is not written.
- Settings and config writers: write into the link's target and keep its mode.
- Compaction: add the new rows to the digest that is there; a digest that cannot be read stops the run before any file moves.
- Patent post-process: an abstract drawing only when a figure group stands before the first section title.
- Skill feedback and eval records of an installed plugin: in the profile folder, not the plugin folder.
- Rejected: asking before each overwrite (several of these run unattended); one backup of `.envrc` and replace anyway (a `.envrc` that is not ours loads variables the template does not).
- Delivery: small PRs in this order: env; HUD and config writers; compaction and records; patent; the rest of the table below, then close.

## Other writers of a user's file

Survey of 2026-12-31 (read from the code; each mend starts from a test).

| File | What it does with an existing one | Here |
|---|---|---|
| `1password-env-setup/scripts/refresh-env.sh` (`.env`) | replaced, a hand edit lost | mend |
| `1password-env-setup/scripts/1password-env-setup.sh` (`refresh-env`) | replaced | mend |
| `agent-pairing/scripts/render-rulebook.sh` via `rulebook-pending.sh` (the team's rule book) | written whole | mend |
| `inbox-clean/scripts/rules.py` | re-dumped, comments lost after the second save | mend |
| `_taskid/epic-links.sh` | a new member is glued to a last line with no newline | mend |
| `_worktree/self-isolate.sh` (`.git/info/exclude`) | appended to a last line with no newline, which un-ignores it | mend |
| `repo-conventions/scripts/mode.sh` | replaces the policy section, the user's own lines too | mend |
| `drive/scripts/claim-pr.sh --keep` | `git checkout --` drops uncommitted edits of the kept task | mend |
| `_session/task_claim.sh` | task file keeps its text, gets mode 600 | mend |
| `_bus/bus.sh`, `autopilot-state.sh`, `_repos/repos.sh`, `rules.py`, `agent-pairing.sh` (agent file) | merged, but a symlink becomes a plain file | mend |
| `_ipm/stamp-scheduled.sh`, `migrate-estimation-to-points.sh`, `lint_identifiers.py`, `lint_links.py`, `lint_refs.py --fix` | CRLF becomes LF, text kept | left: line endings only |
| `check/verbs/docs.md` | replaces its own earlier report | left: the skill's output |
| `_queue/*`, `rebase-pr.sh`, `todo-sweep.sh`, `ipm-cut.sh`, `gcpr-prep.sh`, `midweek-add.sh`, `todo_deps_migrate.py` | edit in place or merge | no fault found |
| `ipm-weekly.sh`, `terms.sh`, `hud/configure.ts`, migrations 7.13.0 and 9.0.0, `migrate-isolation.sh`, `probe.sh`, `slack-fallback.sh`, `md-to-pdf` | refuse, back up, append or warn first | no fault found |
| `pin.sh`, `task/scripts/migrate.sh` | write only in fresh clones | no fault found |

## Repo file references

| File | Lines | Purpose |
|---|---|---|
| `1password-env-setup/scripts/1password-env-setup.sh` | `69` | `.envrc` writer |
| `hud/config.ts` | `144` | the toggle's text |
| `translate/verbs/patent.md` | `35` | pandoc over the Chinese markdown |
| `agent-pairing/scripts/agent-pairing.sh` | `108` | settings writer |
| `translate-patent/scripts/postprocess.py` | `269`, `317` | abstract drawing |
| `_journal/compact.sh` | `230`, `265` | digest writer |
| `skill-conventions/scripts/skill_feedback.py` | `27` | where records go |

## Test plan

- [x] `tests/keep_copy.bats`, `tests/1password_env_setup.bats` (PR 1)
- [x] `hud/hooks.test.tsx`, `tests/agent_pairing.bats` and the config writers' tests (PR 2)
- [x] `tests/journal_compact.bats`, `skill-conventions/scripts/test_skill_quality.py` (PR 3)
- [x] `tests/translate_patent_postprocess.bats` (PR 4)
- [x] the tests of each writer in the table marked mend (PR 5)

## Done criteria

- [x] `.envrc`, `refresh-env`, `.env`: `tests/1password_env_setup.bats` (PR 1)
- [x] HUD settings file and settings links: tests of PR 2
- [x] second compaction keeps the first rows; records survive an update: tests of PR 3
- [x] patent numbers, captions and claims unchanged without an abstract drawing: `tests/translate_patent_postprocess.bats`
- [x] every `mend` row of the table has a test that was red first

## What a user will notice

- `/env setup` leaves your own `.envrc` as it is and prints the lines to add; a changed generated one, a changed `refresh-env` and a hand-edited `.env` are copied to `*.bak-<time>` before they are replaced. Run `/env setup` again in a repo to get the new `refresh-env` there: the installed copy is the old one until then.
- `/hud on|off` leaves a settings file that does not parse or cannot be read, and says so.
- A linked `settings.json`, agent file, bus, autopilot, repo-registry or inbox-rules file stays a link; a rules file with comments is copied to `*.bak-<time>` before the comments go.
- Compacting a month a second time adds the new files to its digest and keeps what was there.
- Skill feedback and eval records of an installed plugin are kept in `ccxp-skill-quality/` in the profile, so an update keeps them. Records an older version wrote into its own folder are not moved. To close one of them from a checkout, set `SKILL_FEEDBACK_LOG` to the profile's log.
- A patent without a separate abstract drawing keeps its figure numbers, captions and claims, and a second `/translate patent` run copies the earlier Chinese markdown to `*.bak-<time>` first.
- A hand-changed team rule book and a branch-policy section with your own lines are copied to `*.bak-<time>` before they are written; `claim-pr.sh --keep` keeps a kept task's uncommitted lines; a new epic member or git exclude line no longer glues to yours; claiming leaves a task file's mode.

## Closed (2026-12-31)

- Shipped in [PR #987](https://github.com/xinzweb/ccxp-skills/pull/987), [#988](https://github.com/xinzweb/ccxp-skills/pull/988), [#989](https://github.com/xinzweb/ccxp-skills/pull/989), [#990](https://github.com/xinzweb/ccxp-skills/pull/990) and the pull request that carries this note: all ten bullets and every `mend` row of the table. No version bump here.
- Not verified: whether the host's `$.fs.write` keeps a linked `ccxp-hud.json` a link; `/translate patent` was not run on a real DOCX (the post-processor was run on made-up ones).
- Quality regression (shellcheck_warning,shellcheck_info,max_fn_lines,file_loc): the probe compares with the last record, which is another task's files; the two warnings in `autopilot-state.sh` were there before this task.

## Skills invoked

- TDD (`ccxp-skills:tdd`): no as a skill; each fault had a red test before its mend
- Verification (`/check done`): by hand, the affected test files and CI on each pull request
- Diagnosing bugs (`/diagnose`): no, did not get stuck
- Receiving code review (`superpowers:receiving-code-review`): no as a skill; an independent review of each pull request, its findings mended
