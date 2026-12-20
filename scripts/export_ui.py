"""Compile the game's original pixel artwork into a tiled VGA character ROM.

Run with Python 3.10+ from any directory. The committed glyphs and ROMs keep
the normal build independent of host fonts. Indices 0..7 are live inks used
by the renderer. All geometry uses half-open bounds in 400x300 game pixels.
"""

from pathlib import Path
import json
import random

ROOT = Path(__file__).resolve().parents[1]
glyphs = json.loads((ROOT / "art/ui_glyphs.json").read_text(encoding="utf8"))
# Deep blue, steel, mint, gold, red, indigo and sky ramps in RGB444.
ink = ["000", "fff", "fff", "fff", "fff", "fff", "fff", "fff"]
colors = """
012 112 113 123 124 134 135 145 146 157 168 269 38a 49b 6bc 9de cff eff fff
223 224 234 235 245 246 256 257 367 378 489 59a 6ab 8bc abc bcd cde def ffe fed
021 043 064 085 0a7 1c9 3eb 6fd 9fe bff 052 086 2b8 6ec
320 630 951 c72 e93 fa4 fb5 fc6 fd7 fe9 ffb
312 423 624 835 a36 c46 e56 f65 f76 f97 fa8 fba fdc
214 324 325 336 436 447 558 669 77b 99e baf dcf fdf 428 749 96b c8c f9b
126 147 159 16b 28e 4bf 7df bef 289 3ac 5ce 7ef
431 642 864 976 b87 ca8 db9 a75 533 b55 745 f84 f52
""".split()
ink += list(dict.fromkeys(colors))
assert len(ink) <= 128, len(ink)
colors = {s: i for i, s in enumerate(ink) if i >= 8}
colors.update({"~": 0, "*": 1, "^": 2, "%": 3, "!": 4, "=": 5, "?": 6, "@": 7})
NIGHT, FRAME, WHITE, MINT, GOLD = "012", "246", "eff", "6fd", "fd7"


class Art:
    def __init__(self, w, h, bg="~"):
        self.w, self.h = w, h
        self.px = [[colors[bg]] * w for _ in range(h)]

    def dot(self, x, y, c):
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[y][x] = colors[c]

    def rect(self, x, y, w, h, c):
        a, b = max(0, x), min(self.w, x + w)
        if a >= b:
            return
        line = [colors[c]] * (b - a)
        for row in range(max(y, 0), min(y + h, self.h)):
            self.px[row][a:b] = line

    def line(self, x, y, u, v, c, t=1):
        n = max(abs(u - x), abs(v - y), 1)
        for i in range(n + 1):
            self.rect(x + (u - x) * i // n, y + (v - y) * i // n, t, t, c)

    def box(self, x, y, w, h, c, r=3):
        self.rect(x, y + r, w, h - 2 * r, c)
        for i in range(r):
            self.rect(x + r - i, y + i, w - 2 * (r - i), 1, c)
            self.rect(x + r - i, y + h - i - 1, w - 2 * (r - i), 1, c)

    def disc(self, x, y, r, c):
        for j in range(-r, r + 1):
            dx = int((r * r - j * j) ** 0.5)
            self.rect(x - dx, y + j, 2 * dx + 1, 1, c)

    def paste(self, src, x, y):
        for j, row in enumerate(src.px):
            for i, val in enumerate(row):
                if val and 0 <= x + i < self.w and 0 <= y + j < self.h:
                    self.px[y + j][x + i] = val

    def mark(self, x, y, rows, palette, scale=1):
        for dy, s in enumerate(rows):
            for dx, k in enumerate(s):
                if k != ".":
                    self.rect(x + dx * scale, y + dy * scale, scale, scale, palette[k])

    def text(self, cx, cy, s, c, size=14, spacing=1, scale=1, bold=False):
        # Center on ink bounds, not on the advance width or trailing spaces.
        pixels = []
        pen = 0
        for ch in s:
            rows = glyphs[str(size)][ch]
            # The Chinese masks are cropped individually. Their blank
            # bottom rows vary, so center the ink in a full square em
            # before centering the whole label (especially 一 and 三).
            lines = [j for j, row in enumerate(rows) if "1" in row]
            offset = (size - lines[0] - lines[-1]) // 2 if lines and size >= 14 else 0
            for j, row in enumerate(rows):
                for i in range(len(row)):
                    if row[i] == "1":
                        pixels.append((pen + i, j + offset))
            pen += len(rows[0]) + spacing
        xs, ys = zip(*pixels)
        x = cx - ((min(xs) + max(xs) + 1) * scale + int(bold)) // 2
        y = cy - ((min(ys) + max(ys) + 1) * scale) // 2
        for i, j in pixels:
            self.rect(x + i * scale, y + j * scale, scale + int(bold), scale, c)

    def key(self, cx, cy, s, w, fill="245", fg=WHITE):
        self.box(cx - w // 2, cy - 8, w, 19, NIGHT, 2)
        self.box(cx - w // 2, cy - 9, w, 18, "8bc" if fill == "245" else "367", 2)
        self.box(cx - w // 2 + 1, cy - 8, w - 2, 16, fill, 1)
        self.text(cx, cy, s, fg, 10, 1)


def stars(a, seed, n, h):
    rng = random.Random(seed)
    for i in range(n):
        x, y = rng.randrange(a.w), rng.randrange(h)
        a.dot(x, y, rng.choice(["367", "49b", "59a", "447", "^"]))
        if i % 11 == 0:
            a.line(x - 2, y, x + 2, y, "378")
            a.line(x, y - 2, x, y + 2, "378")
            a.dot(x, y, "^")


def street():
    a = Art(154, 77, "126")
    rng = random.Random(402)
    for j, c in enumerate(["147", "159", "16b", "28e", "4bf", "5ce", "7ef", "bef", "cff"]):
        a.rect(0, 8 + j * 5, 154, 6, c)
    stars(a, 2, 50, 25)
    a.disc(97, 22, 15, "5ce")
    a.disc(97, 22, 13, "bff")
    a.disc(97, 22, 12, "ffe")
    for j in range(28):
        a.rect(
            rng.randrange(155),
            rng.randrange(11, 40),
            rng.randrange(3, 24),
            1,
            rng.choice(["5ce", "7ef", "bef"]),
        )
    for layer, c in enumerate(["38a", "146", "124"]):
        for x in range(-2, 154, 7 + layer * 2):
            y = rng.randrange(24, 44) + layer * 3 - abs(78 - x) // (6 - layer)
            w = rng.randrange(7, 13) + layer
            a.rect(x, y, w, 53 - y, c)
            if x % 3:
                a.rect(x + 2, y - 3, 4, 3, c)
                a.rect(x + 3, y - 8, 1, 7, c)
                a.dot(x + 3, y - 8, "f76")
            for j in range(y + 2, 51, 4):
                for i in range(x + 2, x + w - 1, 3):
                    if rng.randrange(3) == 0:
                        a.rect(i, j, 2, 2, rng.choice(["5ce", "7df", "fe9", "289"]))
    a.rect(0, 51, 154, 26, "135")
    for side in [0, 1]:

        def flip(x):
            return 153 - x if side else x

        for x, y, w in [(0, 4, 19), (16, 19, 16), (31, 31, 12), (42, 39, 11)]:
            xx = 154 - x - w if side else x
            a.rect(xx, y, w, 56 - y, "112")
            a.rect(xx, y, w, 1, "269")
            for k in range(y + 3, 46, 5):
                a.rect(xx + 2, k, w - 4, 2, rng.choice(["135", "168", "146", "257"]))
            a.rect(xx + 1, 46, w - 2, 6, "157")
            a.rect(xx, 44, w, 2, "4bf" if side else "6fd")
            a.rect(xx, 49, w, 1, "289")
            a.rect(flip(x + w - 3), 45, 2, 10, "112")
        a.line(flip(37), 52, flip(0), 66, "012", 6)
        for i, c in [(1, "367"), (2, "59a"), (4, "146")]:
            a.line(flip(53), 51 + i, flip(0), 60 + i, c)
        a.line(flip(59), 52, flip(3), 76, "3ac")
        for k in range(32):
            x = rng.randrange(65)
            y = 54 + (65 - x) // 4 + rng.randrange(15)
            a.rect(flip(x), y, rng.randrange(1, 7), 1, rng.choice(["124", "146", "147", "245", "289"]))
        for i in [21, 46]:
            h = 18 if i == 21 else 11
            a.line(flip(i), 56, flip(i), 56 - h, "012", 2)
            a.line(flip(i), 56 - h, flip(i + 8), 56 - h, "012", 2)
            a.line(flip(i + 3), 58 - h, flip(i + 8), 58 - h, "ffb", 2)
        a.line(flip(0), 11, flip(30), 26, "012")
        a.line(flip(30), 26, flip(55), 32, "012")
        a.line(flip(0), 15, flip(30), 27, "012")
    for x, y, c in [(26, 19, "6fd"), (121, 24, "f9b"), (14, 30, "fd7"), (109, 32, "7ef")]:
        a.rect(x - 1, y - 1, 8, 14, "012")
        a.rect(x, y, 6, 12, c)
        for j in range(3):
            a.rect(x + 1 + (j % 2), y + 2 + 3 * j, 3, 2, "135")
    for y, h, w in [(53, 2, 1), (57, 3, 2), (63, 4, 3), (71, 6, 4)]:
        a.rect(77 - w // 2, y, w, h, "fe9")
    for i in range(10):
        a.line(54 + i * 5, 57, 52 + i * 5, 59, "6ab", 2)
    return a


def hangar():
    a = Art(154, 77, "a36")
    rng = random.Random(110)
    for j, c in enumerate(["c46", "e56", "f65", "f76", "f97", "fa8", "fc6", "fd7", "fe9"]):
        a.rect(0, 6 + j * 5, 154, 7, c)
    a.disc(84, 31, 16, "fc6")
    a.disc(84, 31, 15, "ffb")
    for y in range(33, 48, 4):
        a.rect(66, y, 38, 1, "fc6")
    for j in range(15):
        a.rect(rng.randrange(150), rng.randrange(12, 37), rng.randrange(6, 36), 1, "f97")
    for x, y, r in [(56, 31, 23), (35, 24, 22), (109, 34, 20), (121, 28, 23), (84, 42, 20)]:
        for i in range(-r, r):
            a.rect(x + i, y + abs(i) * 2 // 3, 1, 25, "c46")
    for x in range(20, 135, 6):
        y = rng.randrange(42, 50)
        a.rect(x, y, 6, 56 - y, "624")
        a.rect(x + 2, y - 4, 2, 7, "624")
        a.rect(x + 1, y + 2, 2, 1, "fd7")
    a.rect(0, 53, 154, 24, "324")
    for i in [-90, -53, -35, -14, 14, 35, 53, 90]:
        a.line(77 + i // 3, 53, 77 + i, 77, "835")
    for y in (55, 59, 65, 74):
        a.rect(0, y, 154, 1, "214")
        a.rect(0, y + 1, 154, 1, "436")
    # Backlit parked shuttle, wing tips, twin fins and landing gear.
    for side in [0, 1]:
        d = 1 if side else -1
        a.line(77, 46, 77 + d * 28, 45, "112", 2)
        a.line(77, 43, 77 + d * 24, 45, "214", 2)
        a.line(77 + d * 9, 47, 77 + d * 13, 34, "112", 3)
        a.line(77 + d * 7, 48, 77 + d * 9, 54, "112", 2)
        a.disc(77 + d * 8, 47, 4, "112")
        a.disc(77 + d * 8, 47, 2, "e56")
        a.rect(76 + d * 8, 46, 3, 2, "fe9")
        a.rect(76 + d * 28, 44, 3, 1, "fe9")
        a.line(77 + d * 16, 54, 77 + d * 44, 76, "fa4", 2)
        for y in [54, 57, 62, 70]:
            a.rect(76 + d * (y - 37), y, 3, 2, "ffb")
    a.disc(77, 44, 6, "112")
    a.rect(75, 36, 5, 6, "112")
    a.rect(75, 38, 5, 3, "f76")
    a.rect(76, 38, 3, 1, "ffb")
    a.rect(76, 49, 2, 6, "112")
    a.rect(0, 0, 154, 8, "112")
    a.rect(0, 9, 154, 3, "324")
    for x in range(0, 154, 15):
        a.line(x, 5, x + 8, 11, "112", 2)
        a.line(x + 8, 11, x + 14, 5, "112", 2)
        a.rect(x + 2, 5, 9, 1, "f97")
    for side in (0, 1):

        def flip(i):
            return 153 - i if side else i

        for x in range(0, 52):
            a.rect(flip(x), 0, 1, 46 - x * 3 // 4, "112")
            a.rect(flip(x), 41 - x * 3 // 4, 1, 2, "624")
        for x, w, h in [(0, 19, 59), (20, 8, 55), (34, 6, 54)]:
            xx = 154 - x - w if side else x
            a.rect(xx, 10, w, h - 10, "112")
            for y in range(14, h, 8):
                a.rect(xx + 2, y, w - 3, 6, "324")
                a.rect(xx + 1, y, w - 1, 1, "745")
            a.rect(flip(x + w), 19, 1, h - 20, "f84")
            a.rect(flip(x + w - 3), 26, 2, 13, "fd7")
        for x, y in [(0, 45), (16, 51), (30, 49)]:
            xx = 154 - x - 16 if side else x
            a.rect(xx, y, 17, 13, "112")
            a.rect(xx + 1, y + 1, 15, 10, "436")
            a.rect(xx + 1, y + 1, 15, 1, "a75")
            a.line(xx + 2, y + 2, xx + 13, y + 10, "214", 2)
            a.line(xx + 2, y + 10, xx + 13, y + 2, "214", 2)
        for i in range(5):
            a.line(flip(3 + i * 6), 73, flip(8 + i * 6), 69, "e93", 3)
    return a


def wings(a, cx, cy, w, c):
    for d in (-1, 1):
        for j in range(3):
            x = cx + d * (w // 2 + 6 + j * 7)
            a.line(x - 2, cy + 4, x + 2, cy - 5, c if j == 0 else ("378" if j == 1 else "245"), 3)


def badge(a, x, y, c):
    a.box(x - 9, y - 9, 18, 18, NIGHT, 4)
    a.box(x - 8, y - 8, 16, 16, c, 3)
    a.line(x - 5, y - 1, x - 2, y + 2, "?", 2)
    a.line(x - 2, y + 2, x + 4, y - 4, "?", 2)


def lobby():
    a = Art(400, 304, NIGHT)
    for y in range(0, 304, 24):
        a.rect(0, y, 400, 1, "113")
    for x in range(8, 400, 24):
        a.rect(x, 0, 1, 300, "113")
    for y in range(0, 304, 24):
        for x in range(8, 400, 24):
            a.rect(x - 1, y, 3, 1, "124")
            a.rect(x, y - 1, 1, 3, "124")
    stars(a, 34, 90, 60)
    # Layered skyline behind the title.
    rng = random.Random(8)
    for i in range(2):
        for x in range(0, 400, 9 + i * 6):
            if 128 < x < 266:
                continue
            top = 52 - rng.randrange(6, 24) + 7 * i - abs(x - 200) // 11
            a.rect(x, top, 8 + i * 6, 66 - top, "124" if not i else "135")
            if x % 3:
                a.rect(x + 3, top - 5, 1, 6, "146")
                a.dot(x + 3, top - 5, "^")
            for y in range(top + 3, 62, 5):
                for k in range(x + 2, x + 7 + i * 6, 4):
                    if rng.randrange(3) == 0:
                        a.rect(k, y, 2, 2, "157" if rng.randrange(5) else "38a")
    for x in (30, 218):
        a.rect(x, 62, 152, 1, "269")
    a.rect(0, 65, 400, 3, NIGHT)
    for j in range(2):
        a.text(201, 31 + j, "暴走计划", "064", 16, 3, 2, True)
    a.text(200, 29, "暴走计划", "ffe", 16, 3, 2, True)
    wings(a, 200, 29, 156, "6fd")
    a.box(150, 51, 100, 24, NIGHT, 6)
    a.text(200, 62, "选择关卡", "9de", 14, 3)
    for x, scene, title, i in [(28, street(), "街区", "1"), (210, hangar(), "机库", "2")]:
        a.box(x - 2, 80, 166, 113, "112", 6)
        a.box(x, 76, 162, 114, "*", 5)
        a.box(x + 2, 78, 158, 110, "%", 4)
        a.paste(scene, x + 4, 80)
        a.rect(x + 4, 157, 154, 2, "*")
        a.box(x + 10, 86, 31, 17, NIGHT, 2)
        a.text(x + 25, 94, "0" + i, "*", 10, 2)
        badge(a, x + 141, 95, "!")
        a.text(x + 81, 173, title, "=", 16, 3, bold=True)
        for d in (-1, 1):
            a.rect(x + 80 + d * 42 - 8, 173, 18, 1, "*")
    for x, d in [(13, -1), (386, 1)]:
        a.line(x - d * 3, 126, x + d * 2, 132, "@", 2)
        a.line(x + d * 2, 132, x - d * 3, 138, "@", 2)
    # The two permanent loadout slots are mutually exclusive.
    a.box(28, 201, 344, 38, "246", 4)
    a.box(29, 202, 342, 36, "123", 3)
    a.key(61, 220, "TAB", 42)
    a.rect(91, 208, 1, 24, "367")
    for x, label in [(100, "手枪"), (236, "霰弹枪")]:
        a.box(x, 205, 128, 30, "*", 3)
        a.box(x + 1, 206, 126, 28, "%", 2)
        badge(a, x + 14, 220, "!")
        a.text(x + 49, 220, label, "=", 14, 0)
        a.text(x + 96, 220, "P12" if x == 100 else "SG12", "*", 10, 2)
    a.box(84, 254, 232, 35, "064", 6)
    a.box(84, 250, 232, 35, "6fd", 6)
    a.rect(90, 250, 220, 2, "bff")
    a.box(114, 258, 53, 19, "043", 3)
    a.text(140, 267, "ENTER", "9fe", 10, 2)
    a.text(216, 267, "开始游戏", "012", 16, 2, bold=True)
    for x in (268, 275):
        a.line(x, 262, x + 4, 267, "@", 2)
        a.line(x + 4, 267, x, 272, "@", 2)
    return a


def hud():
    a = Art(400, 40, "012")
    a.rect(0, 35, 400, 1, "269")
    a.rect(0, 34, 400, 1, "146")
    a.rect(0, 36, 400, 4, "~")
    heart = [".rr..rr.", "rwwrrrrr", "rwrrrrrr", "rrrrrrrr", ".rrrrrr.", "..rrrr..", "...rr..."]
    for j in range(5):
        a.mark(10 + 18 * j, 11, heart, {"r": "*", "w": "%"}, 2)
    a.rect(104, 8, 1, 20, "256")
    a.text(125, 13, "LV", "7ef", 10, 2)
    a.box(113, 22, 50, 6, "246", 1)
    a.box(172, 4, 56, 28, "*", 4)
    a.box(173, 5, 54, 26, "123", 3)
    # Current weapon and skull tally.
    a.rect(310, 8, 1, 20, "256")
    a.mark(
        325,
        10,
        ["..wwwww..", ".wwwwwww.", "wwwwwwwww", "ww..w..ww", "ww..w..ww", ".wwwwwww.", "..w.w.w.."],
        {"w": "fd7"},
        2,
    )
    return a


def ribbon(title, accent):
    a = Art(400, 32)
    a.box(104, 3, 192, 26, accent, 4)
    a.box(105, 4, 190, 24, NIGHT, 3)
    for i in range(4):
        for x in (112 + 5 * i, 268 + 5 * i):
            a.line(x, 21, x + 5, 10, accent, 2)
    a.text(200, 16, title, WHITE, 14, 1)
    return a


def panel(a, y, h, c):
    a.box(24, y + 4, 352, h, "112", 8)
    a.box(24, y, 352, h, c, 8)
    a.box(25, y + 1, 350, h - 2, "135", 7)
    a.box(28, y + 4, 344, h - 8, "012", 6)
    for x in [39, 357]:
        a.rect(x, y + 11, 4, 4, "367")
        a.rect(x, y + 12, 4, 1, "9de")


def upgrade():
    a = Art(400, 304)
    panel(a, 52, 208, MINT)
    a.text(200, 80, "选择强化", "ffe", 16, 2, bold=True)
    wings(a, 200, 80, 80, MINT)
    a.rect(46, 99, 308, 1, "246")
    a.rect(46, 236, 308, 1, "246")
    for j in range(3):
        a.rect(186 + 10 * j, 244, 8, 3, MINT if j == 1 else "378")
    return a


def offer(n):
    a = Art(96, 112)
    title, info, c, base, icon = [
        (
            "伤害",
            "单发更强",
            "f97",
            "423",
            [
                ".....x...",
                "..x..x..x",
                "...x...x.",
                "xx...x...",
                "...xxx..x",
                "..xxxxx..",
                ".xxxx....",
                "xxx...x..",
                "xx......x",
            ],
        ),
        (
            "射速",
            "开火更快",
            "7ef",
            "135",
            [
                ".....xxx.",
                "....xxx..",
                "...xxx...",
                "..xxx....",
                ".xxxxxxx.",
                "....xxx..",
                "...xxx...",
                "..xx.....",
                ".x.......",
            ],
        ),
        (
            "三弹道",
            "三路齐发",
            "fd7",
            "431",
            [
                "....x....",
                ".x.xxx.x.",
                "xxxxxxxxx",
                "xxx.x.xxx",
                ".x..x..x.",
                ".x..x..x.",
                ".x..x..x.",
                "....x....",
                ".........",
            ],
        ),
        (
            "移速",
            "移动更快",
            "6fd",
            "043",
            [
                "...xxx...",
                "....xxx..",
                ".....xxx.",
                "xx....xxx",
                ".....xxxx",
                "xx..xxxx.",
                "...xxxx..",
                "..xxxx...",
                ".xxxx....",
            ],
        ),
        (
            "回血",
            "最多两心",
            "f76",
            "423",
            [
                ".xx...xx.",
                "xxxx.xxxx",
                "xxxxxxxxx",
                "xxxxxxxxx",
                ".xxxxxxx.",
                "..xxxxx..",
                "...xxx...",
                "....x....",
                ".........",
            ],
        ),
        (
            "射程",
            "飞得更远",
            "dcf",
            "325",
            [
                "....x....",
                "..xxxxx..",
                ".x..x..x.",
                ".x.....x.",
                "xx..x..xx",
                ".x.....x.",
                ".x..x..x.",
                "..xxxxx..",
                "....x....",
            ],
        ),
        (
            "弹丸",
            "七发齐射",
            "fd7",
            "431",
            [
                "...xxx...",
                "xx.xxx.xx",
                "xx.....xx",
                "....x....",
                "...xxx...",
                ".xx.x.xx.",
                ".xx...xx.",
                "...xxx...",
                "...xxx...",
            ],
        ),
    ][n]
    a.box(0, 0, 96, 112, c, 5)
    a.box(1, 1, 94, 110, base, 4)
    a.box(4, 4, 88, 104, "123", 3)
    a.rect(19, 0, 58, 2, c)
    a.box(33, 6, 30, 21, c, 3)
    a.mark(35, 32, icon, {"x": c}, 3)
    a.text(48, 72, title, WHITE, 16, 1, bold=True)
    a.text(48, 95, info, c, 14, 0)
    return a


def result(outcome):
    a = Art(400, 304)
    win = outcome == 0
    accent = "fd7" if win else "f97"
    panel(a, 48, 222, accent)
    if win:
        icon = [
            "...xxxxxxxxx...",
            "xxxxwwxxxxxgxxx",
            "x..xwwxxxxxg..x",
            "x..xwxxxxxxg..x",
            ".x.xxxxxxxxg.x.",
            "..xxxgggggxxx..",
            ".....xgggx.....",
            "......xxx......",
            ".......x.......",
            "......xgx......",
            "....xxxxxxx....",
        ]
    elif outcome == 1:
        icon = [
            "....xxxxxxx....",
            "...xxxxxxxxx...",
            "..xxxxxxxxxxx..",
            "..xxxxxxxxxxx..",
            "..xx...x...xx..",
            "..xx...x...xx..",
            "..xxxxxxxxxxx..",
            "...xxxx.xxxx...",
            "....xxxxxxx....",
            "....x.x.x.x....",
            "....x.x.x.x....",
        ]
    else:
        icon = [
            "..xxxxxxxxxxx..",
            "...x.......x...",
            "...xxxxxxxxx...",
            "....xxxxxxx....",
            ".....xxxxx.....",
            ".......x.......",
            "......x.x......",
            ".....x.x.x.....",
            "....x..x..x....",
            "...xxxxxxxxx...",
            "..xxxxxxxxxxx..",
        ]
    a.mark(178, 60, icon, {"x": accent, "w": "ffb", "g": "e93"}, 3)
    wings(a, 200, 77, 62, accent)
    a.text(200, 116, ["挑战成功", "挑战失败", "时间耗尽"][outcome], "ffe", 16, 3, 2)
    a.rect(45, 143, 310, 1, "246")
    for i, s in enumerate(["击倒", "等级", "剩余时间"]):
        a.text(98 + i * 102, 161, s, "9de", 14, 2)
        if i:
            a.rect(47 + i * 102, 154, 1, 40, "246")
    a.rect(45, 205, 310, 1, "246")
    a.box(46, 221, 138, 34, "124", 4)
    a.box(46, 218, 138, 34, "378", 4)
    a.box(47, 219, 136, 32, "135", 3)
    a.key(84, 235, "ESC", 36)
    a.text(143, 235, "回大厅", WHITE, 14, 1)
    a.box(196, 221, 158, 34, "951" if win else "a36", 4)
    a.box(196, 218, 158, 34, accent, 4)
    a.rect(200, 218, 150, 1, "ffb" if win else "fdc")
    a.box(215, 226, 46, 18, NIGHT, 2)
    a.text(238, 235, "ENTER", accent, 10, 1)
    a.text(305, 235, "再来一局", NIGHT, 14, 1)
    return a


def pause_panel():
    # The last eight tile rows hold one centered overlay.
    a = Art(400, 64)
    a.box(88, 3, 224, 60, "112", 6)
    a.box(88, 0, 224, 60, MINT, 6)
    a.box(89, 1, 222, 58, "135", 5)
    a.box(92, 4, 216, 52, NIGHT, 3)
    wings(a, 200, 16, 80, MINT)
    for x in (174, 181):
        a.rect(x, 10, 4, 14, MINT)
    a.text(211, 16, "暂停", "ffe", 16, 2, bold=True)
    a.rect(108, 30, 184, 1, "246")
    a.key(125, 43, "P", 24)
    a.text(161, 43, "继续", MINT)
    a.key(212, 43, "ESC", 36)
    a.text(263, 43, "回大厅", WHITE)
    return a


def weapon(name):
    a = Art(64, 16, "012")
    a.text(32, 8, name, "7ef", 10, 2, 2)
    return a


def compile_rom():
    tiles = {}
    layout = [0] * 16384
    occupied = set()

    def place(a, row, stride=64):
        assert a.w % 8 == 0 and a.h % 8 == 0
        for y in range(0, a.h, 8):
            for x in range(0, a.w, 8):
                key = tuple(p for j in range(y, y + 8) for p in a.px[j][x : x + 8])
                addr = (row * 64) + (y // 8) * stride + x // 8
                assert addr not in occupied, f"UI map overlap at {addr}"
                occupied.add(addr)
                layout[addr] = tiles.setdefault(key, len(tiles))

    tiles[(0,) * 64] = 0  # Address 63 in row zero always maps to a transparent tile.
    for i, page in enumerate((lobby(), upgrade(), result(0), result(1), result(2))):
        place(page, 40 * i)
    place(hud(), 200)
    place(ribbon("BOSS 来袭", "f76"), 205)
    place(ribbon("限时击败 BOSS", "6fd"), 209)
    place(weapon("P12"), 244)
    place(weapon("SG12"), 246)
    place(pause_panel(), 248)
    for i in range(7):
        place(offer(i), 216 + 4 * i, 16)
    print(f"{len(tiles)} unique 8x8 tiles")
    assert len(tiles) <= 2048

    def rom(name, data, width):
        (ROOT / "rtl" / f"ui_{name}.mem").write_text(
            "".join(f"{v:0{width}x}\n" for v in data), encoding="ascii", newline="\n"
        )

    # Digit ROM indexed by {BCD value, row}. Eight rows per glyph.
    digits = [int(row, 2) for i in range(10) for row in glyphs["10"][str(i)] + ["00000"]]
    rom("digits", digits + [0] * (128 - len(digits)), 2)
    rom("map", layout, 3)
    pixels = [v for tile in tiles for v in tile]
    rom("tiles", pixels + [0] * (2048 * 64 - len(pixels)), 2)
    rom("palette", [int(v, 16) for v in ink], 3)


if __name__ == "__main__":
    compile_rom()
