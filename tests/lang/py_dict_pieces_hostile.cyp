# Pieces of a text as keys where the guesses of textkey.h and the masks in front of the loop (bg_width) could be wrong: text and length change in
# the loop, also from other functions; holes, empty texts, zeros in texts; tables that take turns, die at once or cross 8 and 8192 entries

def make(n: int, seed: int) -> str:
    out: list[str] = []
    for _ in range(n):
        seed = (seed * 3877 + 29573) % 139968
        out.append("ACGT"[seed * 4 // 139968])
    return "".join(out)

def show(d: dict[str, int]) -> str:
    h = 7
    for key, n in d.items():
        h = (h * 31 + n + len(key)) % 1000000007
        for c in key: h = (h * 131 + ord(c)) % 1000000007
    return f"{len(d)} {sum(d.values())} {h}"

# a nested function changes the length and the text while the loop runs
def shared(text: str, k: int) -> dict[str, int]:
    d: dict[str, int] = {}
    s = text
    def step(i: int):
        nonlocal k, s
        if i % 5 == 4: k = k % 17 + 1
        if i % 50 == 49: s = s[3:] + "xyz"
    for i in range(300):
        d[s[i:i + k]] = d.get(s[i:i + k], 0) + 1
        step(i)
        piece = s[i:i + k]
        d[piece] = d.get(piece, 0) + 1
    return d

def numbered(text: str, k: int):
    d: dict[str, int] = {}
    for i in range(len(text)):
        d[text[i:i + k]] = d.get(text[i:i + k], 0) + 1
        if i % 40 == 7: yield len(d)
        if i % 90 == 80: k += 1
    yield sum(d.values())

def early(text: str, k: int, stop: str) -> int:
    d: dict[str, int] = {}
    for i in range(len(text) - k + 1):
        piece = text[i:i + k]
        if piece == stop: return i * 1000 + len(d)
        d[piece] = d.get(piece, 0) + 1
        if d[piece] > 40: break
    else:
        return -len(d)
    return sum(d.values())

def raising(text: str, k: int) -> str:
    d: dict[str, int] = {}
    out: list[str] = []
    for i in range(200):
        try:
            d[text[i:i + k]] += 1
        except KeyError as e:
            if i % 3 == 0: d[text[i:i + k]] = i
            elif len(out) < 20: out.append(str(e))
        try:
            d[text[i:i + k]] = d.get(text[i:i + k], 0) + 100 // (i % 7)
        except ZeroDivisionError:
            out.append(str(i))
        finally:
            if i % 31 == 0: d.pop(text[i:i + k], 0)
    return " ".join(out) + show(d)

def descend(text: str, d: dict[str, int], k: int, depth: int) -> int:
    n = 0
    for i in range(0, len(text) - k + 1, 3):
        d[text[i:i + k]] = d.get(text[i:i + k], 0) + depth
        n += d[text[i:i + k]]
        if depth > 0 and i % 60 == 0: n += descend(text[i:], d, k + 1, depth - 1)
        if depth == 1 and i % 100 == 0: d.clear()
    return n % 1000003

# the empty text as a key, and entries that are holes at the same time
def holes(text: str) -> list[str]:
    out: list[str] = []
    d: dict[str, int] = {}
    for r in range(30):
        for k in range(4):
            for i in range(0, 60):
                piece = text[i:i + k]
                d[piece] = d.get(piece, 0) + 1
                if (i * 7 + r) % 5 == 0 and piece in d: del d[piece]
                if i % 13 == 5 and "" in d: del d[""]
                if i % 17 == 3 and len(d) > 0: d.popitem()
        out.append(show(d))
    for i in range(100):
        d[text[i:i + 0]] = d.get(text[i:i + 0], 0) + 1
        if i % 9 == 0: d.pop("", 0)
        if i % 10 == 0: d[text[i:i + 2]] = d.get(text[i:i + 2], 0) + 1
    out.append(show(d))
    return out

def zeros() -> str:
    text = "\0" * 40 + "a\0b\0\0" * 10 + "\0" * 3
    d: dict[str, int] = {}
    for k in range(20):
        for i in range(len(text)):
            piece = text[i:i + k]
            d[piece] = d.get(piece, 0) + 1
            if i % 6 == 1: del d[piece]
    return show(d)

# tables that go over 8 entries, over 8192 entries and back, always with the same keys
def sizes(text: str) -> list[str]:
    out: list[str] = []
    d: dict[str, int] = {}
    for turn in range(3):
        for i in range(12000):
            piece = text[i:i + 9]
            d[piece] = d.get(piece, 0) + 1
        out.append(show(d))
        while len(d) > 5: d.popitem()
        for i in range(12000):
            d[text[i:i + 9]] = d.get(text[i:i + 9], 0) + i
            if i > 9000 and text[i - 9000:i - 8991] in d: del d[text[i - 9000:i - 8991]]
        out.append(show(d))
        d = {x: n for x, n in list(d.items())[::2]}
    return out

class Box:
    def __init__(self):
        self.d: dict[str, int] = {}
        self.k = 3
        self.text = ""
    def fill(self, text: str):
        for i in range(len(text)):
            self.d[text[i:i + self.k]] = self.d.get(text[i:i + self.k], 0) + 1
            if i % 20 == 19: self.wider()
    def fill2(self):
        for i in range(len(self.text)):
            piece = self.text[i:i + self.k]
            self.d[piece] = self.d.get(piece, 0) + 1
            if i % 30 == 29: self.wider(); self.text = self.text[1:] + "\u00e4"
    def wider(self): self.k = self.k % 18 + 1

# the same table with two names, a table that is replaced, small tables that die at once
def names(text: str) -> str:
    a: dict[str, int] = {}
    b = a
    out: list[str] = []
    for i in range(400):
        a[text[i:i + 2]] = a.get(text[i:i + 2], 0) + 1
        b[text[i:i + 2]] += 2
        if i % 100 == 99:
            out.append(show(a)); a = {}
            if i % 200 == 199: b = a
        elif i % 50 == 49: a = dict(b)
        b[text[i + 1:i + 3]] = b.get(text[i + 1:i + 3], 0) + 1
    for i in range(3000):
        t: dict[str, int] = {}
        for j in range(i, i + 6):
            t[text[j:j + 1]] = t.get(text[j:j + 1], 0) + 1
        if i % 500 == 0: out.append(str(t))
    return " ".join(out)

def values(text: str) -> str:
    f: dict[str, float] = {}
    s: dict[str, str] = {}
    l: dict[str, list[int]] = {}
    b: dict[str, bool] = {}
    for i in range(300):
        f[text[i:i + 2]] = f.get(text[i:i + 2], -0.0) - 0.0
        if i % 40 == 9: f[text[i:i + 2]] *= float("inf")
        if i % 41 == 9: f[text[i:i + 2]] = f.get(text[i:i + 2], 1.5) * float("nan")
        s[text[i:i + 1]] = s.get(text[i:i + 1], "") + text[i:i + 3]
        if i % 3 == 0: l[text[i:i + 3]] = l.get(text[i:i + 3], []) + [i]
        piece = text[i:i + 3]
        if piece in l: l[piece] += [i, 1]
    return f"{sorted(f.items())} {[(x, len(y), y[:20]) for x, y in s.items()]} {len(l)} {sum([sum(x) for x in l.values()])}"

def width_in_loop(text: str) -> str:
    d: dict[str, int] = {}
    for i in range(80):
        for k in (1, 2, 15, 16, 17, 3, 0, -1, -5):
            d[text[i:i + k]] = d.get(text[i:i + k], 0) + 1
            d[text[i:k + i]] += 1
        n = i % 5
        for j in range(i, i + n):
            d[text[j:j + n]] = d.get(text[j:j + n], 0) + 1
        for j in range(i, i + n):
            d[text[i:i + n]] += 1
            i += 1
            d[text[i:i + n]] = d.get(text[i:i + n], 0) + 1
    return show(d)

def bounds(text: str) -> str:
    d: dict[str, int] = {}
    n = len(text)
    for k in range(0, 40):
        for i in range(-n - 20, n + 20):
            d[text[i:i + k]] = d.get(text[i:i + k], 0) + 1
        i = n
        while i > -n:
            piece = text[i:k + i]
            d[piece] = d.get(piece, 0) + 1
            i -= 1
    return show(d)

def growing() -> str:
    d: dict[str, int] = {}
    s = ""
    for i in range(300):
        s += "ACGTTGCA"[i * i % 8]
        k = 4
        d[s[i - 3:i - 3 + k]] = d.get(s[i - 3:i - 3 + k], 0) + 1
        j = i - 5
        d[s[j:j + k]] = d.get(s[j:j + k], 0) + 1
    return show(d) + s[:40]

def walrus(text: str) -> str:
    d: dict[str, int] = {}
    i = 0
    k = 3
    while i < 100:
        d[text[i:i + k]] = d.get(text[i:i + k], 0) + (k := k % 5 + 1)
        d[text[(i := i + 1):i + k]] = d.get(text[i:i + k], 0) + 1
    return show(d)

def swapped(text: str) -> str:
    d: dict[str, int] = {}
    e: dict[str, int] = {"A": 5}
    i, j = 0, 5
    while j < 200:
        d[text[i:j]] = d.get(text[i:j], 0) + 1
        d[text[i:j]] = d.get(text[j:i], 0) + 1
        d[text[i:j]] = e.get(text[i:j], 0) + 1
        d[text[i:i + 3]] = d.get(text[i:3 + i], 0) + 1
        d[text[i:i + 3]] = 7 - d.get(text[i:i + 3], 0)
        d[text[i:i + 3]] = d.get(text[i:i + 3], 0) * len(d) + len(text[i:j])
        i += j % 3
        j += 2
    return show(d)

# more tables in turns than are known at a time, and new ones at the addresses of old ones
def many(text: str) -> str:
    tables: list[dict[str, int]] = [{} for _ in range(13)]
    out: list[str] = []
    for i in range(6000):
        d = tables[i % 13 if i % 1000 < 700 else i % 2]
        piece = text[i % 97:i % 97 + 3]
        d[piece] = d.get(piece, 0) + 1
        if i % 401 == 400:
            out.append(show(d))
            tables[i % 13] = {} if i % 2 == 0 else dict(tables[(i + 5) % 13])
    return " ".join(out + [show(d) for d in tables])

G: dict[str, int] = {}
T = make(500, 3)
W = 4
def outside():
    global T, W
    for i in range(400):
        G[T[i:i + W]] = G.get(T[i:i + W], 0) + 1
        if i % 60 == 59: touch()
def touch():
    global T, W
    W = W % 20 + 1
    T = T[5:] + "ACGTA"

def main():
    text = make(20000, 42)
    for k in [1, 4, 14, 16]: print(k, show(shared(text, k)))
    for k in [0, 1, 6, 15]: print(list(numbered(text[:400], k)))
    print(early(text, 3, text[100:103]), early(text, 5, "none"), early(text, 14, text[9000:9014]), early(text[:50], 4, "x"), early("", 3, ""), early("", 0, "x"))
    for k in [1, 2, 7, 15, 16, 30]: print(raising(text, k))
    d: dict[str, int] = {}
    print(descend(text[:400], d, 2, 3), show(d))
    for x in holes(text): print(x)
    print(zeros())
    for x in sizes(text): print(x)
    b = Box(); b.fill(text[:900]); print(show(b.d))
    b = Box(); b.text = text[:200]; b.fill2(); print(show(b.d))
    print(names(text)); print(values(text)); print(width_in_loop(text))
    for t in [text[:15], text[:16], text[:17], text[:40], "\u00e4" + text[:30], text[:30] + "\u4e2d", "", "\U0001F600" * 9]: print(bounds(t))
    print(growing(), walrus(text), swapped(text))
    print(many(text))
    outside(); print(show(G), W, T[:9])
    for i in range(300):
        p = T[i:i + 2]
        G[p] = G.get(p, 0) + 1
    print(show(G))
main()
