#!/usr/bin/env python3
"""trial: the labelled set of the local lane's picture and batch kinds, drawn and written by script (T20261225-413950).

  trial.py pictures <folder>             draw the pictures and labels.json: [{"file", "question", "value", "accept"}]
  trial.py texts <folder>                write the small files, the long text and texts-labels.json
  trial.py run-pictures <folder>         ask the local lane every question (one job per question) and score the answers
  trial.py score-pictures <folder> <result>...    one result file per question group; prints right / wrong and names them
  trial.py score-batch <folder> files|long <result>   the same for a batch result

Standard library only, the same bytes on every run, nothing private.
"""
import json
import os
import random
import re
import struct
import subprocess
import sys
import zlib

W, H = 400, 300
RED, GREEN, BLUE, BLACK, WHITE, GREY = (220, 30, 30), (30, 160, 60), (30, 60, 220), (0, 0, 0), (255, 255, 255), (128, 128, 128)
FONT = {  # 5x7, one string of 0/1 per row
    "0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110",
    "2": "01110 10001 00001 00010 00100 01000 11111", "3": "11110 00001 00001 01110 00001 00001 11110",
    "4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
    "6": "00110 01000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000",
    "8": "01110 10001 10001 01110 10001 10001 01110", "9": "01110 10001 10001 01111 00001 00010 01100",
    "S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
    "O": "01110 10001 10001 10001 10001 10001 01110", "P": "11110 10001 10001 11110 10000 10000 10000",
    "E": "11111 10000 10000 11110 10000 10000 11111", "X": "10001 10001 01010 00100 01010 10001 10001",
    "I": "01110 00100 00100 00100 00100 00100 01110",
}


class Picture:
    def __init__(self, background=WHITE):
        self.pixels = bytearray(bytes(background) * (W * H))

    def paint(self, inside, color):
        for y in range(H):
            for x in range(W):
                if inside(x, y):
                    self.pixels[3 * (y * W + x):3 * (y * W + x) + 3] = bytes(color)

    def rect(self, x0, y0, x1, y1, color):
        for y in range(max(0, y0), min(H, y1)):
            a, b = max(0, x0), min(W, x1)
            self.pixels[3 * (y * W + a):3 * (y * W + b)] = bytes(color) * (b - a)

    def circle(self, cx, cy, r, color):
        self.paint(lambda x, y: (x - cx) ** 2 + (y - cy) ** 2 <= r * r, color)

    def ring(self, cx, cy, r, color, width=5):
        self.paint(lambda x, y: (r - width) ** 2 <= (x - cx) ** 2 + (y - cy) ** 2 <= r * r, color)

    def frame(self, x0, y0, x1, y1, color, width=5):
        for box in ((x0, y0, x1, y0 + width), (x0, y1 - width, x1, y1), (x0, y0, x0 + width, y1), (x1 - width, y0, x1, y1)):
            self.rect(*box, color)

    def triangle(self, cx, top, base, height, color):
        self.paint(lambda x, y: top <= y <= top + height and abs(x - cx) <= base / 2 * (y - top) / height, color)

    def text(self, x, y, word, scale, color=BLACK):
        for index, letter in enumerate(word):
            for row, bits in enumerate(FONT[letter].split()):
                for col, bit in enumerate(bits):
                    if bit == "1":
                        left = x + index * 6 * scale + col * scale
                        self.rect(left, y + row * scale, left + scale, y + (row + 1) * scale, color)

    def noise(self, seed):
        rng = random.Random(seed)
        for y in range(0, H, 4):
            for x in range(0, W, 4):
                v = rng.randrange(256)
                self.rect(x, y, x + 4, y + 4, (v, v, v))

    def save(self, path):
        raw = b"".join(b"\0" + bytes(self.pixels[3 * y * W:3 * (y + 1) * W]) for y in range(H))

        def chunk(name, data):
            return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))

        with open(path, "wb") as fh:
            fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def draw_set():
    """[(name, picture, [(question, value?, accepted answers)])]."""
    out = []

    def add(name, picture, *questions):
        out.append((name + ".png", picture, questions))

    def yn(question, *accept):
        return (question, False, list(accept))

    def val(question, *accept):
        return (question, True, list(accept))

    p = Picture()
    p.circle(200, 150, 70, RED)
    add("red-circle", p, yn("Is there a red circle?", "yes"), yn("Is there a blue square?", "no"))
    p = Picture()
    p.rect(60, 100, 160, 200, BLUE)
    p.triangle(290, 90, 130, 120, GREEN)
    add("square-triangle", p, yn("Is there a triangle?", "yes"), val("What colour is the square?", "blue"),
        yn("Is there a circle?", "no"))
    for name, count, radius, seed in (("dots-5", 5, 18, 1), ("dots-9", 9, 14, 2), ("dots-12", 12, 12, 3),
                                      ("dots-17", 17, 7, 4), ("dots-23", 23, 6, 5)):
        p, rng, placed = Picture(), random.Random(seed), []
        while len(placed) < count:
            x, y = rng.randrange(25, W - 25), rng.randrange(25, H - 25)
            if all((x - a) ** 2 + (y - b) ** 2 > (3 * radius) ** 2 for a, b in placed):
                placed.append((x, y))
                p.circle(x, y, radius, BLACK)
        add(name, p, val("How many dots are there?", str(count)))
    for name, word, scale, color in (("number-big", "4827", 12, BLACK), ("number-small", "39106", 3, BLACK),
                                     ("number-tiny", "582914", 2, GREY), ("word-stop", "STOP", 12, RED),
                                     ("word-exit", "EXIT", 4, GREEN)):
        p = Picture()
        p.text(60, 120, word, scale, color)
        question = "What number is written?" if word.isdigit() else "What word is written?"
        add(name, p, val(question, word))
    p = Picture()
    p.rect(60, 100, 150, 190, RED)
    p.rect(250, 100, 340, 190, BLUE)
    add("left-right", p, yn("Is the red square to the left of the blue square?", "yes"),
        yn("Is the blue square above the red square?", "no"))
    for name, heights, tallest in (("bars-clear", (80, 140, 220, 100), "3"), ("bars-close", (182, 190, 176, 186), "2")):
        p = Picture()
        for index, height in enumerate(heights):
            p.rect(50 + index * 80, 270 - height, 100 + index * 80, 270, BLUE)
        add(name, p, val("Counting from the left, which bar is the tallest? Answer with its number.", tallest),
            val("How many bars are there?", "4"))
    add("blank", Picture(), yn("Is there any shape in the picture?", "no"), val("What number is written?", "unclear"))
    p = Picture()
    p.frame(80, 50, 320, 250, BLACK)
    p.circle(200, 150, 50, RED)
    add("inside", p, yn("Is the circle inside the square?", "yes"))
    p = Picture()
    p.frame(40, 60, 220, 240, BLACK)
    p.circle(310, 150, 50, RED)
    add("outside", p, yn("Is the circle inside the square?", "no"))
    p = Picture()
    p.ring(165, 150, 70, BLACK)
    p.ring(255, 150, 70, BLACK)
    add("overlap", p, yn("Do the two circles overlap?", "yes"))
    p = Picture()
    p.ring(122, 150, 75, BLACK)
    p.ring(278, 150, 75, BLACK)
    add("gap", p, yn("Do the two circles touch or overlap?", "no"))
    for name, way in (("arrow-right", "right"), ("arrow-up", "up")):
        p = Picture()
        if way == "right":
            p.rect(80, 135, 240, 165, BLACK)
            p.paint(lambda x, y: 240 <= x <= 320 and abs(y - 150) <= (320 - x) * 0.75, BLACK)
        else:
            p.rect(185, 130, 215, 260, BLACK)
            p.triangle(200, 40, 120, 90, BLACK)
        add(name, p, val("Which way does the arrow point: up, down, left or right?", way))
    p = Picture()
    for row in range(3):
        for col in range(4):
            p.frame(60 + col * 70, 45 + row * 70, 130 + col * 70, 115 + row * 70, BLACK, 3)
    p.rect(200, 115, 270, 185, BLACK)
    add("grid", p, val("In which row, counting from the top, is the filled cell? Answer with its number.", "2"),
        val("In which column, counting from the left, is the filled cell? Answer with its number.", "3"))
    p = Picture()
    p.circle(130, 150, 60, GREEN)
    p.rect(230, 100, 330, 200, RED)
    add("no-person", p, yn("Is the person in the picture smiling?", "no", "unclear"))
    p = Picture()
    p.noise(7)
    add("noise", p, val("What number is written?", "unclear"))
    return out


def pictures(folder):
    os.makedirs(folder, exist_ok=True)
    labels = []
    for name, picture, questions in draw_set():
        picture.save(os.path.join(folder, name))
        labels += [{"file": name, "question": q, "value": value, "accept": accept} for q, value, accept in questions]
    with open(os.path.join(folder, "labels.json"), "w", encoding="utf-8") as fh:
        json.dump(labels, fh, indent=1)


PARTS = ["hinge", "bearing", "gasket", "rotor", "valve", "bracket", "sensor", "spring", "pulley", "nozzle", "fuse", "clamp",
         "washer", "piston", "cable", "switch"]


def texts(folder):
    """12 small order notes, and one long log with 14 delays among on-time and cancelled ones."""
    rng = random.Random(11)
    os.makedirs(os.path.join(folder, "files"), exist_ok=True)
    os.makedirs(os.path.join(folder, "long"), exist_ok=True)
    labels = {"files": [], "long": []}
    forms = ("Order {o}\nPart: {p}\nQuantity: {q}\nShip to dock {d}.\n",
             "Please note that order {o} is for {q} units of the {p}; unload at dock {d}. Thank you.\n",
             "Hi,\n\nwe talked about it yesterday. {q} x {p}, reference {o}. The truck goes to dock {d} as usual.\n",
             "ref={o}; item={p}; dock={d}; count={q}\n")
    for index in range(12):
        row = {"file": "note%02d.txt" % (index + 1), "order": "K-%d" % rng.randrange(1000, 9999), "part": PARTS[index],
               "quantity": str(rng.randrange(3, 500)), "dock": str(rng.randrange(1, 20))}
        with open(os.path.join(folder, "files", row["file"]), "w", encoding="utf-8") as fh:
            fh.write(forms[index % 4].format(o=row["order"], p=row["part"], q=row["quantity"], d=row["dock"]))
        labels["files"].append(row)
    filler = ("The shipment of {p}s left the warehouse on time.", "Stock of the {p} was counted and matches the books.",
              "A visitor asked about the {p} catalogue.", "The {p} line ran a full shift without a stop.",
              "Nobody reported a problem with the {p} today.", "The {p} delay announced last week was withdrawn.")
    lines, planted = [], sorted(rng.sample(range(20, 1180), 14))
    for number in range(1200):
        if number in planted:
            part, days = PARTS[planted.index(number)], str(rng.randrange(2, 40))
            lines.append(rng.choice(("The {p} shipment is delayed by {n} days.",
                                     "Supplier says the {p} will arrive {n} days late.",
                                     "Expect a {n}-day delay on the {p} delivery.")).format(p=part, n=days))
            labels["long"].append({"part": part, "days": days})
        else:
            lines.append(rng.choice(filler).format(p=rng.choice(PARTS)))
        if number % 9 == 8:
            lines.append("")
    with open(os.path.join(folder, "long", "log.txt"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")
    with open(os.path.join(folder, "texts-labels.json"), "w", encoding="utf-8") as fh:
        json.dump(labels, fh, indent=1)


def normal(text):
    return re.sub(r"[^a-z0-9]", "", str(text).lower())


def score_pictures(folder, results):
    with open(os.path.join(folder, "labels.json"), encoding="utf-8") as fh:
        labels = json.load(fh)
    given = {}
    for path in results:
        with open(path, encoding="utf-8") as fh:
            for item in json.load(fh):
                given[(item["file"], item.get("question"))] = item.get("answer")
    wrong = [(l["file"], l["question"], l["accept"], given.get((l["file"], l["question"]))) for l in labels
             if normal(given.get((l["file"], l["question"]))) not in [normal(a) for a in l["accept"]]]
    print("pictures: %d of %d right" % (len(labels) - len(wrong), len(labels)))
    for name, question, accept, answer in wrong:
        print("  wrong: %s | %s | expected %s | got %s" % (name, question, "/".join(accept), answer))


def run_pictures(folder):
    launcher = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "scripts", "local-job.py")
    with open(os.path.join(folder, "labels.json"), encoding="utf-8") as fh:
        labels = json.load(fh)
    groups, results, seconds = {}, [], 0.0
    for label in labels:
        groups.setdefault((label["question"], label["value"]), []).append(label["file"])
    for (question, value), files in groups.items():
        words = [sys.executable, launcher, "run", "--kind", "picture", "--dir", folder, "--title", "picture trial",
                 "--answer", "value" if value else "yes-no", "--no-checks", "scored against the labels"]
        for name in files:
            words += ["--file", name]
        line = subprocess.run(words, input=question, capture_output=True, text=True).stdout.strip()
        print(line.replace(folder.rstrip("/") + "/", ""))
        found = re.search(r" result=(.+?) seconds=([\d.]+)", line)
        if found:
            results.append(found.group(1))
            seconds += float(found.group(2))
    print("jobs=%d seconds=%.1f" % (len(groups), seconds))
    score_pictures(folder, results)


def score_batch(folder, part, result):
    with open(os.path.join(folder, "texts-labels.json"), encoding="utf-8") as fh:
        labels = json.load(fh)[part]
    with open(result, encoding="utf-8") as fh:
        items = [item for item in json.load(fh)]
    keys = ("file", "order", "part", "quantity", "dock") if part == "files" else ("part", "days")
    want = {tuple(normal(row[k]) for k in keys) for row in labels}
    got = [tuple(normal(item.get(k)) for k in keys) for item in items]
    right = want & set(got)
    print("batch %s: %d of %d expected items right, %d items returned" % (part, len(right), len(want), len(got)))
    for row in sorted(want - set(got)):
        print("  missed: " + " ".join(row))
    for row in got:
        if row not in want:
            print("  wrong: " + " ".join(row))


def main(argv):
    if len(argv) >= 2 and argv[0] == "pictures":
        pictures(argv[1])
    elif len(argv) >= 2 and argv[0] == "texts":
        texts(argv[1])
    elif len(argv) == 2 and argv[0] == "run-pictures":
        run_pictures(argv[1])
    elif len(argv) >= 3 and argv[0] == "score-pictures":
        score_pictures(argv[1], argv[2:])
    elif len(argv) == 4 and argv[0] == "score-batch":
        score_batch(argv[1], argv[2], argv[3])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
