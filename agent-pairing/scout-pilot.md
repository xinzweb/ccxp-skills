# Reading-list pilot, 2026-12-24

Result of the pilot: **not on by default.** The owner turned it on by default on 2026-12-25 all the same, with the self-watch as the guard (off at under 9 of 10 good lists). 15 of 19 needed places found (79%, the bar is 9 of 10), and the Claude saving was not measured.

## Method

- 10 merged commits of this repo. Question: the problem in one sentence, no file names; folder: the tree before the commit.
- Needed places: the hunks the commit changed in source files (tests and docs left out; hunks within 20 lines are one place). Found: a listed line within 10 lines of the hunk.
- `scout.py run --force` with one or two search words and one known place planted; `again` once where it said so.
- Model `qwen4:35b-a3b-nvfp4`, default lane config, one Mac. No `--second`.

## Cases

| # | Commit | Found / needed | Listed (outside the changed files) | Verdict of the script | Seconds | Packet bytes |
|---|---|---|---|---|---|---|
| 1 | `881866a5` | 1 / 1 | 7 (6) | check | 33 | 2498 |
| 2 | `3e7b40d7` | 1 / 1 | 10 (6) | check | 35 | 4399 |
| 3 | `db658947` | 1 / 1 | 10 (2) | check | 21 | 1362 |
| 4 | `9a538ef0` | 3 / 3 | 17 (3) | check | 118 | 4273 |
| 5 | `fc4f05f6` | 2 / 2 | 14 (4) | check | 40 | 827 |
| 6 | `92469667` | 0 / 3 (2 before the list was rejected) | none | claude: planted place missed twice | 78 | 992 |
| 7 | `9da2e863` | 2 / 2 | 9 (6) | check | 35 | 4353 |
| 8 | `3e920f8c` | 0 / 1 | none | lane timed out (300 s) | 301 | none |
| 9 | `b059880d` | 1 / 1 | 16 (3) | pass | 79 | 566 |
| 10 | `077e3ef1` | 4 / 4 | 17 (10) | pass | 64 | 704 |

## Totals

- Places: 15 of 19 with the verdict applied; 17 of 19 (89%) on the first answer alone. Cases with every place: 8 of 10.
- Wrong places: 40 of 100 listed lines are in files the commit did not change (context at best). Quotes not on their line in an accepted list: 0.
- Wall time (information only): median about 52 s.
- Watching: packets 566 to 4399 bytes, mean about 2200 (roughly 600 tokens), under the cap in every case. A list adds about 1800 bytes to a brief.
- Local tokens: about 2.1M. Claude tokens spent by the runs themselves: none.

## Not measured

- **Claude tokens in the first 15 turns and in all, with and without the list.** That needs each case done twice by a Claude job; the pilot's job was not allowed to start any. Until those 20 runs exist, no saving is claimed.
- Only one model and no second opinion. Commits of one repo, goals written by the person who ran the pilot.

## Still open

Run the with/without comparison on these ten goals (`scripts/token-sample.sh` reads transcripts), raise the found share to 9 of 10 (try `--second`, a longer `--timeout` for case 8).

## After the pilot

The review changed `again` and the verdict: the second question no longer names the planted file (case 6 ran the older question, which did, and failed even so), and second-opinion differences now make the verdict `check` (no case used `--second`). The numbers above are from the script as it was.
