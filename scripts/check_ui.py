"""Compare Icarus captures with the source artwork without using ROM addresses.

The Verilog testbench checks live inks, key numbers and animation separately.
Run after scripts/test.sh from any directory.
"""

from pathlib import Path
from export_ui import ink, lobby, offer, pause_panel, result, ribbon, weapon

CAPTURES = Path(__file__).resolve().parents[1] / "build" / "sim"
RGB = [bytes(int(v, 16) * 17 for v in color) for color in ink]


def check(file, screen, ox=0, oy=0, skip=None):
    frame = (CAPTURES / f"{file}.ppm").read_bytes()
    header = b"P6\n400 300\n255\n"
    assert frame.startswith(header) and len(frame) == len(header) + 400 * 300 * 3
    count = 0
    for j, row in enumerate(screen.px):
        for i, k in enumerate(row):
            x, y = i + ox, j + oy
            if x >= 400 or y >= 300 or k < 8 or (skip and skip(x, y)):
                continue
            start = len(header) + (y * 400 + x) * 3
            got = frame[start : start + 3]
            assert got == RGB[k], f"{file} ({x},{y}): {got.hex()} != {RGB[k].hex()}"
            count += 1
    return count


def verify():
    count = sum(check(f, lobby()) for f in ("title", "lobby-hangar"))
    for i, name in enumerate(("clear", "down", "timeout")):
        count += check(
            name,
            result(i),
            skip=lambda x, y: 176 <= y < 192 and any(abs(x - c) <= 16 for c in (98, 200, 302)),
        )
    for name, cards in (
        ("upgrade", [0, 3, 2]),
        ("pellets", [5, 1, 6]),
        ("two", [5, 1]),
        ("heal", [5, 1, 4]),
    ):
        left = 96 if len(cards) == 2 else 40
        for i, card in enumerate(cards):
            count += check(name, offer(card), left + 112 * i, 112, lambda x, y: 120 <= y < 136)
    for name, model in (("intro", "SG12"), ("hangar", "SG12"), ("battle", "P12"), ("boss", "P12")):
        count += check(name, weapon(model), 232, 10)
    count += check("pause", pause_panel(), 0, 128)
    count += check("boss", ribbon("BOSS 来袭", "f76"), 0, 44)
    count += check("intro", ribbon("限时击败 BOSS", "6fd"), 0, 44)
    print(f"PASS {count} static UI pixels across lobby, cards, weapons, notices, pause and results")


if __name__ == "__main__":
    verify()
