> `<skills-root>` = this skill's "Base directory" minus its last component; substitute the literal path (`skill-conventions` §9).

Start a local preview server, run automated checks against every route the PR touches, and tick test-plan items the automation can definitively verify. Items that need human judgement (visual hierarchy, copy review, "does this feel right") are left untouched and reported.

## Argument

`<arg>` is optional:

- `/site verify 11` — verify a specific PR
- `/site verify` — use the current branch's open PR

## Prerequisites

Consumer repo must have:

- A build + preview workflow — auto-detected for Astro, Next, Vite (`npm run build` + `npm run preview` on localhost). Override with `.verify-site.json` (see Config below).
- `node`, `npm`, `jq`, `python3` and `gh` on PATH. The first run installs Playwright, axe and Lighthouse into the skill folder and downloads Chromium (~200 MB); later runs are fast.

## Workflow

What could not be read, run or looked at is never a pass. Do not replace the script with steps of your own, and never tick a box by hand for a run that refused or ended early.

### 1. Resolve PR

- If `<arg>` is numeric, use it directly
- If empty, discover from the current branch:

  ```bash
  BRANCH=$(git branch --show-current)
  gh pr list --head "$BRANCH" --state open --json number --jq '.[0].number'
  ```

- If no PR is found, stop and report.

### 2. Stand at the PR's head

The script checks what is checked out, so it refuses (exit `5`) unless `HEAD` is the PR's head and `git status` is empty. In the site's directory: a clean worktree, then `gh pr checkout <PR>`, then install the site's own dependencies (`npm ci`).

### 3. Run it

```bash
bash <skills-root>/verify-site/scripts/verify.sh <PR>
```

One call does everything: reads `.verify-site.json`, installs what is missing, builds, starts the preview, discovers routes, runs the checks, ticks the test-plan items they prove, tears the server down and prints the report. Each run has its own folder (printed), so two runs never write over each other.

| Check | Script | What it verifies |
|------|--------|------------------|
| Build | `preview-up.sh` | the build command exits 0 |
| Routes | `check-routes.sh` | every discovered route returns HTTP 200 |
| Lighthouse | `check-lighthouse.sh` | Performance, Accessibility, Best Practices and SEO on the sample routes |
| A11y | `check-a11y.sh` | axe (wcag2a, wcag2aa) on every route |
| Responsive | `check-responsive.sh` | no horizontal overflow on every route at every width |

### 4. Read the exit code

| Exit | Meaning | Do |
|---|---|---|
| `0` | every check ran to its end (some may have failed) | report |
| `1` | `NOT A PASS`: a check stopped or could not run | report which; fix it and run again |
| `2` | a setting or a usage error | fix `.verify-site.json` |
| `3`, `4` | the preview did not start: port taken, server died or never answered | free the port or set another; run again |
| `5` | the checkout or the PR is not at the head | step 2 |
| `6` | the routes could not be read | a sitemap that is broken: mend it (`routes` does not replace it). Neither sitemap nor `routes`, and `/` does not answer 200: list `routes` |

### 5. What ticks a box

`verify.sh` runs `match-testplan.sh`. An item is ticked only when **every word of it** is about something one check measured. One word more ("menu", "keyboard", "renders", "links", "console") leaves the item for a person. So does a second claim of another kind: write one item per check.

| Write the item like | Ticked when |
|---|---|
| `npm run build` exits 0 / The site builds without errors | this run built the commit |
| Every route returns 200 / No 404s or 500s / `/blog/` returns 200 | the route check passed |
| Lighthouse perf >= 90, a11y >= 95 / Lighthouse scores meet thresholds | every sampled page passed and has each score the item names |
| axe reports no violations | the a11y check passed |
| No horizontal overflow at 375px / No horizontal scroll on mobile | the width check passed, at every width the item names |

- A check ticks nothing when one of its records failed, when it was turned off, or when a result cannot be read
- A path, width or score the item names must have been measured
- "Every page" (and "no 404s") needs the routes from a sitemap or `routes`, not the one-hop crawl, and every one of them checked; Lighthouse's sample rarely covers that
- The item is one line of its own: more text below it, sub-items, or a parent item leave it for a person
- Items after the merge (under `### Post-merge`, `After deploy:` and the like), in code or in a comment are never ticked
- There is no link, image-`alt`, heading-order or keyboard check: those items stay human-only

### 6. Report

The script has already ticked the boxes (only `- [ ]` to `- [x]`, in the description as it is at that moment) and written `verify-site-report.md` in the run folder. Report to the user:

- PR, commit checked and run folder
- **Checks run**: routes, lighthouse, a11y, responsive, with per-route pass/fail counts and any standout numbers (lowest Lighthouse score, a11y violation count)
- **Test plan items auto-ticked**: N of M
- **Test plan items still human-only**: list them (typically "copy review", "does X feel right", "click through each page")
- **New findings**: failing routes and a11y violations that no test-plan item covers

## Config

Optional `.verify-site.json` in the site's directory overrides auto-detection:

```json
{
  "preview": {
    "build": "npm run build",
    "start": "npm run preview -- --host",
    "url": "http://localhost:4321",
    "ready_path": "/"
  },
  "routes": ["/", "/blog/", "/product/acme-cloud"],
  "lighthouse": {
    "enabled": true,
    "thresholds": {
      "performance": 85,
      "accessibility": 90,
      "best-practices": 95,
      "seo": 95
    },
    "sample_routes": ["/", "/blog/", "/product/acme-cloud"]
  },
  "a11y": { "enabled": true },
  "responsive": {
    "enabled": true,
    "widths": [375, 768, 1280]
  }
}
```

Every key is read, and a key or a type the script does not know stops the run (keys starting with `_` or `$` are notes). Absent keys take these defaults:

- Preview: `astro.config.*` gives `npm run preview` on `http://127.0.0.1:4321`; `next.config.*` gives `npm run start` on port 3000; `vite.config.*` gives `npm run preview` on port 4173; `ready_path` is `/`
- `preview.start` must stay in the foreground, and its port must be free; two runs cannot share a port
- Routes: the sitemap (`sitemap-index.xml`, else `sitemap.xml`) plus `routes`; with neither, the links on `/` (one hop); `/` always
- Lighthouse thresholds: 80 / 90 / 90 / 90; `sample_routes`: `/`, the blog index and one product page
- Responsive widths: 375, 768, 1280
- `enabled: false` turns a check off; its items are then never ticked

## Important Notes

- **Never amend the PR author's intent.** Only flip `- [ ]` → `- [x]` when the check passed clean. Never unflip an already-ticked item. Never add or remove items.
- **Concurrency.** The preview server is one process; run checks against it sequentially to keep logs deterministic. Lighthouse in particular is noisy if you run it concurrently.
- **Teardown is unconditional.** `verify.sh` stops its own preview server by `trap`, even on failure. A server left on the port by something else makes the run refuse, not check it.
- **Network-bound assets (e.g. Google Fonts, external images) depress Lighthouse Performance.** Report the score but don't fail the test plan on Perf unless the PR explicitly sets a threshold.
- **One PR = one run.** A push during the run ticks nothing (exit `5`); run again.
- **Tick fidelity over coverage.** When in doubt, leave a box unticked. A false green is worse than a human having to tick three extra boxes.
