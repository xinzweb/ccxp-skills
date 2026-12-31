---
status: In Progress
estimation: 1
source: self-check 2026-12-30
type: bug
description: "Writes overwrite the user's own files without asking or a copy"
claimed_by: cc1-9f320372:ff474736d947c461
claimed_role: interactive
claimed_session: 6dc8b215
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
