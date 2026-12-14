# Autopilot target repo, binding and stale runs

> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Reference for `/autopilot` (decisions d100000031 and d100000034). The helper is `autopilot-state.sh`; tests: `tests/autopilot_binding.bats`.

## Target repo

- The target is this session's **active repo**: the session record's `active_repo_path`, else its `active_repo` folder name matched exactly against the registry, else the cwd repo (`_repos/active.sh resolve`). A name that is unknown, ambiguous or gone falls back to the cwd repo and prints why; it is never guessed.
- The profile-wide pointer file is never used, so another session's `/repo switch` cannot move this session.
- Test override: `AUTOPILOT_TARGET_ROOT`. `AUTOPILOT_REPO_ROOT` keeps its meaning (the dispatch clone, `ap-work-root`).

## The binding

- `start` and `resume` store `autopilot_bind {slug, path}` in this session's record (`session.sh autopilot-bind`, one field, under the registry lock). Slug: `owner/repo` from origin; no origin: `local-<folder>-<8 hex of the path>`.
- While the binding exists (on or paused) every call and every wake acts on the bound clone, whatever the cwd, and nothing re-resolves. `config show|set|reset` use the bound repo, or the resolved one when unbound, and never bind.
- `repos.sh switch`, in every form, exits 8 with `autopilot binding exists (autopilot on|paused for <repo>); run /autopilot off first` and writes nothing. It reads only this session's record: another session's binding, a crashed session's old record or a missing registry never block.

## `off`

- `off` clears the binding on every route and always works: a missing dispatch clone (no pull; the final report comes from `$ROOT`, the path `target --path` printed first), no wake armed (`ScheduleWakeup(stop: true)` with nothing armed is not an error), a missing or already-off state (`noop`, binding still cleared) and a bound folder that is gone.
- It also clears a stale binding left in a restarted session's record.

## Stale runs and a new session

- The state belongs to the repo, not to a session. A new session's `/autopilot on` resolves the active repo and binds itself.
- State `on`: `start` prints `dispatch` once `next_wake_at` has passed (the run is adopted, this session arms its own wake) and `already-on` before that (say `already on, next cycle at <time>`; type `on` again after that time).
- State `paused`: `start` prints `paused` and binds nothing; `resume` binds like `on`.
- A stale run in another repo: soft switch there first (no binding blocks a new session), then `off`. A repo the soft switch refuses (another account) cannot be cleaned from here: open it with `cd <path> && ccx --anchor <name>` and run `off` there.
