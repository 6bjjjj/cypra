# Bytes of a text that are only looked at, and numbers read out of bytes
def count(s: str, c: int) -> int:
    b = s.encode()
    n = 0
    for x in b:
        if x == c: n += 1
    return n + len(b) * 100
def last(s: str) -> int:
    b = s.encode()
    return int(b[-1]) if b else -1
def rounds(words: list[str]) -> list[int]:
    out = []
    total = 0
    for w in words:
        b = (w + "!").encode()
        total += int(b[0]) * 3 + int(b[-1])
        out.append(total + len(w.encode()))
        t = f"{w}{len(b)}".encode()
        total += int(t[len(t) // 2]) + sum([int(x) for x in t])
    return out
def changed(s: str) -> str:
    b = bytearray(s.encode())
    c = s.encode()
    b.append(33)
    if len(b) > 3 and b[0] < 128: b[0] = 63
    d = c
    return b.decode() + c.decode() + d.decode() + s
def handed(s: str) -> int:
    b = s.encode()
    return look(b, 0) * 2 + look(b, len(b) // 2)
def look(b: bytes, i: int) -> int: return int(b[i]) if i < len(b) else -7
def kept(words: list[str]) -> list[bytes]:
    out = []
    for w in words:
        b = w.encode()
        out.append(b)
    return out
def branch(s: str, t: str) -> list[int]:
    b = s.encode()
    if len(b) > 10: b = t.encode()
    n = b.count(97)
    b = (s + t).encode()
    return [n, int(b[0]) if b else 0, len(b)]
def guarded(s: str) -> str:
    b = "start".encode()
    try:
        b = s.encode()
        return str(b[20])
    except IndexError: return f"{len(b)} {b[0] if b else None}"

def parts(s: str, a: int, b: int) -> str:
    out = bytearray()
    out += s.encode()[a:b]
    out += s.encode()[:a]
    out += s.encode()[b:]
    x = s.encode()[a:b].decode() if len(s) == len(s.encode()) else "-"
    return f"{len(s.encode()[a:])} {out.decode() if x != '-' else len(out)} {x} {s.encode()[a:b] == b'ex'}"
def cut(s: str, a: int, b: int) -> str:
    try: return s.encode()[a:b].decode()
    except ValueError: return "cut through"
for s in ["", "a", "caf\u00e9 au lait", "x" * 20 + "\u20ac" + "y" * 20, "\U0001f600 and a long text behind it, longer than the others"]:
    n = len(s.encode())
    print([cut(s, a, b) for a in range(-2, n + 2, 3) for b in range(0, n + 3, 5)][:40], cut(s, 0, n), cut(s, n, 0))
print([parts(s, a, b) for s in ["", "text", "a longer text with many letters", "h\u00e9llo"] for a in (0, 1, 5, 40, -3) for b in (0, 3, 16, -1)])

words = ["", "a", "text", "fifteen letters", "sixteen letters!", "a longer text with many letters", "h\u00e9llo w\u00f6rld", "\u20ac" * 9, "x" * 300]
for w in words: print(count(w, 97), last(w), changed(w)[:90], handed(w), branch(w, "abab"), guarded(w), len(w.encode()))
print(rounds(words))
print([len(b) + (int(b[0]) if b else 0) for b in kept(words)])

data = b"12;-7;+003;12345678901234567; 88 ;1.5;-2.25e3;0.1;3.141592653589793238;1e400;123456789.123456789;nan;-inf;.5;5.;1_000;\xd9\xa3;0x10;;abc;\xff;99999999999999999999;1.5.2;12 3"
def cell(d: bytes, a: int, b: int) -> str:
    try: i = str(int(d[a:b]))
    except ValueError: i = "no int"
    except OverflowError: i = "no int"
    try: f = repr(float(d[a:b]))
    except ValueError: f = "no float"
    return f"{i} {f}"
start = 0
for k in range(len(data) + 1):
    if k == len(data) or data[k] == 59:
        if start != k and data[start:k] != b"99999999999999999999": print(cell(data, start, k))
        start = k + 1
print(int(b"7f", 16), int(bytes([49, 50])), float(b"  2.5\n"), float(bytearray(b"1e3")))
