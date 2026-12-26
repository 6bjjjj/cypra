"""Writes input.json, the document of json_roundtrip (deterministic: the same bytes on every run).

usage: python gen.py [items]      (default 4000 items, about 4.3 MB)

The document is pretty-printed by Python's json module with sorted keys and ensure_ascii=True, so the file is pure ASCII and
every non-ASCII character is a \\uXXXX escape (a surrogate pair above U+FFFF). The numbers are chosen so that every language
prints them the same way with its shortest round-trip formatting: integers, and floats with one or two decimals that are not
whole numbers, between 0.01 and 10^6 in magnitude (no exponents). Keys are sorted inside every object, so an ordered map
(std::map, BTreeMap) and an insertion-ordered one (Python's dict) print them in the same order."""
import json, os, random, sys

HERE = os.path.dirname(os.path.abspath(__file__))
rng = random.Random(20261224)

WORDS = ("alpha beta gamma delta lightning storm river cloud stone garden window market silver copper engine signal "
         "harbor bridge lantern meadow orbit pixel quartz rocket saddle timber vessel wander yellow zephyr anchor "
         "basket candle dragon ember falcon glacier hollow island jungle kettle ladder mirror nectar oyster").split()
UNICODE = ["мир", "снег", "весна", "café", "naïve", "Ελλάδα", "東京", "⚡", "😀", "über", "Zürich", "ñandú", "∑x²"]
ESCAPES = ['"', "\\", "\n", "\t", "\r", "/", "\b", "\f", "\x01", "\x7f"]
CITIES = ["Baghdad", "Basra", "Mosul", "Erbil", "Najaf", "Karbala", "Kirkuk", "Hilla", "Ramadi", "Samarra"]


def word():
    return rng.choice(WORDS)


def sentence(n):
    parts = []
    for _ in range(n):
        r = rng.random()
        if r < 0.06:
            parts.append(rng.choice(UNICODE))
        elif r < 0.10:
            parts.append(word() + rng.choice(ESCAPES) + word())
        else:
            parts.append(word())
    return " ".join(parts)


def a_float(lo, hi):
    """a float with 1 or 2 decimals, not a whole number, |x| >= 0.01, printed without an exponent"""
    while True:
        x = round(rng.uniform(lo, hi), rng.choice((1, 2, 2)))
        s = repr(x)
        if "e" not in s and not s.endswith(".0") and abs(x) >= 0.01:
            return x


def an_int():
    r = rng.random()
    if r < 0.7:
        return rng.randint(0, 1000)
    if r < 0.95:
        return rng.randint(-1_000_000, 1_000_000_000)
    return rng.randint(2**31, 2**40)


def history():
    return [{"delta": rng.randint(-50, 50), "t": 1_700_000_000 + rng.randint(0, 50_000_000), "v": a_float(-1000, 1000),
             "note": sentence(rng.randint(1, 4)) if rng.random() < 0.5 else None} for _ in range(rng.randint(0, 6))]


def item(i):
    d = {
        "id": i,
        "name": f"{word()} {word()} {i}",
        "active": rng.random() < 0.5,
        "price": a_float(0, 100_000),
        "quantity": an_int(),
        "ratio": a_float(-1, 1),
        "tags": [word() for _ in range(rng.randint(0, 5))],
        "dims": {"height": a_float(0, 300), "width": a_float(0, 300), "depth": a_float(0, 300)},
        "history": history(),
        "note": sentence(rng.randint(3, 14)),
        "owner": None if rng.random() < 0.3 else {"id": rng.randint(1, 99999), "name": f"{word().title()} {word().title()}",
                                                  "city": rng.choice(CITIES), "email": f"{word()}{rng.randint(1, 999)}@example.com",
                                                  "verified": rng.random() < 0.8},
        "matrix": [[an_int() for _ in range(3)] for _ in range(rng.choice((0, 0, 2, 3)))],
    }
    if rng.random() < 0.1:
        d["extra"] = {"empty_list": [], "empty_obj": {}, "nested": [[[]], [{}], [None, True, False]], "text": ""}
    return d


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 4000
    doc = {"generated": "2026-12-24", "version": 3, "source": "JSON bench suite \u26a1", "items": [item(i) for i in range(n)]}
    text = json.dumps(doc, indent=2, sort_keys=True, ensure_ascii=True) + "\n"
    with open(os.path.join(HERE, "input.json"), "w", encoding="ascii", newline="\n") as f:
        f.write(text)
    print(f"input.json: {len(text)} bytes, {n} items")


if __name__ == "__main__":
    main()
