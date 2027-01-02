# html.escape goes through a text once in the library and several times in CPython: the answers are the same for every special character at every place of
# every length, for slices and grown texts, and the results stay what they are while other things are made.
import html

def checksum(h: int, s: str) -> int:
    for c in s: h = (h * 131 + ord(c)) % 1000000000000037
    return h

def every_place() -> None:
    total = 0
    for n in range(0, 66):
        base = "".join(["abcdefghij"[i % 10] for i in range(n)])
        assert html.escape(base) == base
        for at in range(0, n + 1):
            for m in ["&", "<", ">", "\"", "'", "é"]:
                s = base[:at] + m + base[at:]
                total = checksum(checksum(total, html.escape(s)), html.escape(s, False))
    print(total)

def mixed() -> None:
    alphabet = ["&", "<", ">", "\"", "'", "a", "b", " ", "é", "€", "😀", ";", "#", "=", "/", "\t", "c", "d", "e", "f", "g", "h", "i", "j", "k"]
    x = 12345
    kept: list[str] = []
    grown = ""
    total = 0
    for k in range(1500):
        parts: list[str] = []
        x = (x * 1103515245 + 12345) % 2147483648
        for i in range(x % 120):
            x = (x * 1103515245 + 12345) % 2147483648
            y = x >> 16
            parts.append(alphabet[y % len(alphabet)] if y % 3 == 0 or k % 2 == 0 else "z")
        s = "".join(parts)
        grown += s[:3]
        e = html.escape(s)
        total = checksum(total, e)
        total = checksum(total, html.escape(s[2:-2], quote=False))
        total = checksum(total, html.escape(s + "<" + s))
        if k % 100 == 0:
            print(k, len(s), len(e), repr(e[:60]))
            kept.append(e)
        if k % 250 == 0: total = checksum(total, html.escape(grown))
        waste = [f"{i} {s}" for i in range(20)]
        assert len(waste) == 20
    print(total, len(grown), checksum(0, "".join(kept)))

def twice() -> None:
    s = "a & b < c > d \" e ' f"
    once = html.escape(s)
    print(once)
    print(html.escape(once))
    print(repr(html.escape("")), repr(html.escape("&")), repr(html.escape("'", False)), repr(html.escape("\"", True)))

class Box:
    def __init__(self):
        self.name = "old"

def store(out: list[str]) -> None: out.append(html.escape("a<b>&'\""))
def rename(b: Box, i: int) -> None: b.name = html.escape("x<" + str(i))

# What a round of a loop, or a call, makes is given back when it ends; what an older object holds has to stay
def in_regions() -> None:
    rows = [f"row <{i}> & more" for i in range(3000)]
    total = 0
    last = ""
    for r in rows:
        b = html.escape(f"{r} ' {r}")
        total = checksum(total, html.escape(b)[:60])
        if r.endswith("7> & more"): last = html.escape(f"{r} \" {r}")
    out: list[str] = []
    boxes = [Box() for _ in range(3)]
    for i in range(3000):
        t = f"{i} {i} " * 4
        if i % 5 == 0: store(out)
        if i % 7 == 0: rename(boxes[i % 3], i)
        total = checksum(total, html.escape(t + "<>"))
    print(total, last, len(out), out[0], out[len(out) - 1], [b.name for b in boxes])

every_place()
mixed()
twice()
in_regions()
