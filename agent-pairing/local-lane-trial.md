# Trial: pictures and batches on the local lane

2026-12-25, `qwen4:35b-a3b-nvfp4` on one Mac (context 65536), T20261225-413950. The set is drawn and written by script ([`evals/local-lane/trial.py`](evals/local-lane/trial.py)): 33 questions on 26 pictures of shapes, dots, digits and words; 12 short order notes in 4 layouts; one log of 1200 lines (60 KB) with 14 delays. It is small and artificial: it says nothing about photos, scans, handwriting or real prose.

## Pictures

| Setting | Right | Time |
|---|---|---|
| with thinking (what ships) | 32 of 33, the same in 2 runs | about 45 s, 1.4 s a question |
| without thinking | 28 of 33 | about 3 s |
| without thinking, with structured output (`format`) | 27 of 33 | about 100 s |

- **Wrong with thinking**: the large number `4827`, read as `4027` (once `4057`).
- **Wrong without thinking**: 17 dots counted as 18, 23 as 25; `4827` as `4027`; "Is there any shape?" on a blank picture `unclear`, not `no`; two separate circles "touch or overlap": `yes`.
- **With structured output**: broken JSON for 3 of 5 counting pictures (spaces up to the end) and junk text for a fourth, so none is sent.

## Batches

| Set | Right | Quotes found | Time |
|---|---|---|---|
| 12 notes, 4 fields each | 9 of 12 in 4 runs, 8 in 1, 7 in 1 | all | 6 to 11 s |
| the long log, 3 pieces | 14 of 14 in every run | all | 3 to 6 s |
| the long log, 8 pieces | 14 of 14 in every run | all | 3 to 6 s |

- **Wrong on the notes**: all 3 of the layout `<quantity> x <part>, reference <order>`. `note03.txt` and `note07.txt`: the order came back as the quantity and the part as `<part>, reference <order>`; `note11.txt`: the order came back as the quantity. In the runs with 8 and 7 of 12, one and two more notes were also split into 4 objects of one field each (`--expect` caught it).
- **The quotes check does not catch a wrong field**: the three wrong notes had true quotes. It catches invented text, not a mistake in reading it. Check the values that matter against the files.
- **First wording of the request**: items came back without `quote` (7 of 12, 6 of 14, 14 of 14 items); the launcher failed those jobs. Showing the shape of an item fixed it.
- **One more sentence** ("all its keys together in one object"), 6 runs: the notes stayed at 9 of 12 with no split, but the 8-piece log lost a delay (`sensor`, 13 of 14) in 5 of them. A silent miss is worse than a split that `--expect` sees, so the sentence is not in.
- **With thinking** (1 run): 7 of 12 notes, with 20 objects for 12 notes and twice the time, so batch runs without it.

## What this means

- Pictures meet 9 of 10 on this set; counting and reading digits are where it failed.
- Batches meet it on the long log and not on the notes (7 to 9 of 12). Both kinds ship on by default (owner's rule for new features); the self-watch switches one off when its judged jobs are not good enough ([`local-lane.md`](local-lane.md), "Pictures and batches").
- One job with acceptance checks of each kind was run and judged: both passed and show as `good` on the scorecard.

Run it again: `trial.py pictures <dir>` then `trial.py run-pictures <dir>`; `trial.py texts <dir>`, a `--kind batch` job on `<dir>/files` or `<dir>/long`, then `trial.py score-batch <dir> files|long <result>`.

## Flags for a faster local session (Claude Code 2.1.358)

Three made-up lookup and extract jobs with the launcher's own session command and fence, the model already loaded, without and with each flag. Tokens are input, cache and output together. Neither flag is used.

| Flag | Jobs run, each way | Seconds, without and with | Tokens, without and with | Answers that pass, without and with |
|---|---|---|---|---|
| `--bare` | 9 | 96 and 123 | 115,023 and 140,867 | 9 of 9 and 0 of 9 |
| `--exclude-dynamic-system-prompt-sections`, round 1 | 9 | 96 and 49 | 115,023 and 94,577 | 9 of 9 and 9 of 9 |
| `--exclude-dynamic-system-prompt-sections`, round 2 | 18 | 95 and 129 | 199,979 and 187,386 | 18 of 18 and 17 of 18 |

- **`--bare`** offers the session `Read` only: `Grep` and `Glob` are gone, so no answer passed.
- **The other flag** kept the tool list and saved 6 to 18 percent of the tokens. The time followed the length of the model's answer, which changes from run to run: faster in one round, slower in the other. That is no measured gain.
