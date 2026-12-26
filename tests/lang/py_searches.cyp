# Loops that end at the first byte of some kind: found 16 at a time, and with the same result as one after the other
def plain(d: bytes, i: int) -> int:
    while d[i] >= 32 and d[i] != 34 and d[i] != 92: i += 1
    return i
def bounded(d: bytes, i: int, n: int) -> int:
    while i < n and d[i] != 44: i += 1
    return i
def least(d: bytes, i: int, n: int) -> int:
    while i + 1 <= n and n > i and not (d[i] == 42 and d[i + 1] == 47): i += 1
    return i
def spaces(s: str, i: int) -> int:
    while i < len(s) and s[i] in " \t\n": i += 1
    return i
def word(s: str, i: int) -> int:
    while i < len(s) and (s[i].isalnum() or s[i] == "_"): i += 1
    return i
def kinds(s: str, i: int) -> list[int]:
    out = []
    j = i
    while j < len(s) and s[j].isdigit(): j += 1
    out.append(j)
    j = i
    while j < len(s) and s[j].isalpha(): j += 1
    out.append(j)
    j = i
    while j < len(s) and s[j].isspace(): j += 1
    out.append(j)
    j = i
    while j < len(s) and s[j].isupper(): j += 1
    out.append(j)
    j = i
    while j < len(s) and not s[j].islower(): j += 1
    out.append(j)
    j = i
    while j < len(s) and "a" <= s[j] <= "f": j += 1
    out.append(j)
    j = i
    while j < len(s) and s[j] > "Z": j += 1
    out.append(j)
    return out
def until(s: str, i: int, end: str) -> int:
    while i < len(s) and s[i] != end: i += 1
    return i
def of_two(d: bytes, i: int, a: int, b: int) -> int:
    n = len(d)
    while i < n and d[i] != a and d[i] != b: i += 1
    return i
def masked(d: bytes, i: int) -> int:
    n = len(d)
    while i != n and d[i] & 0xC0 != 0x80 and d[i] | 32 != 113: i += 1
    return i
def walrus(d: bytes, i: int) -> str:
    c = -1
    while i < len(d) and (c := int(d[i])) != 34: i += 1
    return f"{i} {c}"
def middle(d: bytes, i: int) -> str:
    last = -1
    n = len(d)
    while i < n:
        c = int(d[i])
        if c == 34 or c == 92: break
        last = c
        i += 1
    else: return f"end {i} {last}"
    return f"{i} {last} {c}"
def endless(d: bytes, i: int) -> str:
    while True:
        c = d[i]
        if c < 32: return f"control {c} at {i}"
        if c == 34: break
        i += 1
    return f"quote at {i}, {c}"
def flags(xs: list[bool], i: int) -> int:
    while i < len(xs) and not xs[i]: i += 1
    return i
def choice(d: bytes, i: int, ascii: bool) -> int:
    n = len(d)
    while i < n and d[i] >= 32 and (d[i] < 127 or not ascii): i += 1
    return i
def otherwise(d: bytes, i: int) -> int:
    while i < len(d) and d[i] in b"abcdefghijklm nopqrstuvwxyz": i += 1
    else: i += 1000
    return i

class Lexer:
    def __init__(self, text: str):
        self.text = text
        self.pos = 0
        self.other = 0
    def skip(self) -> int:
        while self.pos < len(self.text) and self.text[self.pos] in " \n\t": self.pos += 1
        return self.pos
    def name(self) -> str:
        start = self.pos
        while self.pos < len(self.text) and (self.text[self.pos].isalnum() or self.text[self.pos] == "_"): self.pos += 1
        return self.text[start:self.pos]

def trying(d: bytes, i: int) -> str:
    try:
        while d[i] != 1: i += 1
    except IndexError: return f"none, {i}"
    return str(i)

# ---- for loops
def first(d: bytes, a: int, n: int, c: int) -> int:
    i = -5
    for i in range(a, n):
        if d[i] == c: break
    else: return -1000 - i
    return i
def index_of(d: bytes, c: int) -> str:
    x = 0
    for x in d:
        if x == c: return "yes"
    return f"no {x}"
def numbered(d: bytes) -> str:
    i = -1
    x = 0
    for i, x in enumerate(d):
        if x == 34 or x < 32: break
    return f"{i} {x}"
def letters(s: str) -> str:
    c = "?"
    for c in s:
        if c == "Q" or c.isdigit(): break
    n = -1
    for n, x in enumerate(s):
        if not (x.isalpha() or x in " _"): return f"{c} {n} {x!r}"
    return f"{c} {n}"
def pairs(d: bytes) -> int:
    for i in range(len(d) - 1):
        if d[i] == 42 and d[i + 1] == 47: return i
    return -1
def two_ends(d: bytes) -> int:
    for i in range(len(d)):
        if d[i] == 44: return i
        c = d[i]
        if c == 92: return -i
    return 10 ** 6
def tested(d: bytes, i: int) -> str:
    hit = low = False
    while i < len(d):
        hit = d[i] == 34 or d[i] == 92
        low = d[i] < 32
        if hit or low: break
        i += 1
    return f"{i} {hit} {low}"
def whole(d: bytes, s: str) -> list[bool]:
    return [any(c == 34 for c in d), all(c >= 32 for c in d), all(c.isalnum() for c in s), any(c in "\"'" for c in s), all(c != "x" for c in s)]

state = 77
def rand(n: int) -> int:
    global state
    state = (state * 1103515245 + 12345) % 2147483648
    return state // 65536 % n

for round in range(400):
    n = rand(70)
    d = bytes([97 + rand(26) if rand(40) else [34, 92, 44, 10, 42, 47, 200, 130, 1, 95][rand(10)] for _ in range(n)])
    s = "".join([chr(c) if c < 128 else ["é", "\u20ac", " "][rand(3)] if round % 9 == 0 else " " for c in d])
    if round % 4 == 0: s = s.upper()
    if round % 4 == 1: s = " " * rand(40) + "\t" + s[:20] + "\n" * rand(40) + "0123456789" * rand(5) + "x"
    m = len(s)
    total = [0] * 12
    for i in range(0, n + 1, 1 + round % 3):
        total[0] = total[0] * 3 + bounded(d, i, n)
        total[1] = total[1] * 3 + of_two(d, i, 44, 300) + of_two(d, i, -1, 10)
        total[2] = total[2] * 3 + masked(d, i)
        total[3] = total[3] * 3 + choice(d, i, True) + choice(d, i, False)
        total[4] = total[4] * 3 + otherwise(d, i)
        total[5] = total[5] * 3 + len(walrus(d, i)) + len(middle(d, i))
        total = [x % 1000003 for x in total]
    print(total, walrus(d, 0), middle(d, 0), walrus(d, n // 2), middle(d, n // 2))
    total = [0] * 4
    for i in range(0, m + 1, 1 + round % 3):
        total[0] = (total[0] * 3 + spaces(s, i)) % 1000003
        total[1] = (total[1] * 3 + word(s, i)) % 1000003
        total[2] = (total[2] * 3 + until(s, i, "\"") + until(s, i, "xy") + until(s, i, "é") + until(s, i, "")) % 1000003
        for x in kinds(s, i): total[3] = (total[3] * 3 + x) % 1000003
    print(total, trying(d, 0), trying(d, n // 3))
    e = d + b"\x01*/\""
    print(plain(e, 0), plain(e, n // 2), endless(e, 0), endless(e, n), least(e, 0, len(e) - 1), least(e, 0, 5), bounded(d, 0, -3), bounded(d, 5, 2))
    print(first(d, 0, n, 34), first(d, n // 3, n, 97 + round % 26), first(d, 3, 2, 1), index_of(d, 34), index_of(d, 1), numbered(d), letters(s), pairs(e), two_ends(d), whole(d, s), tested(d, 0), tested(d, n // 2), tested(d, n))
    xs = [rand(30) == 0 for _ in range(n)]
    print([flags(xs, i) for i in range(0, n + 1, 5)])
    lx = Lexer(s)
    names = []
    while lx.pos < len(s):
        lx.skip()
        w = lx.name()
        names.append(w)
        if not w: lx.pos += 1
    print(len(names), [w for w in names if w][:6], lx.pos)

big = b"x" * 1000003 + b"\"" + b"y" * 40
print(plain(big, 0), bounded(big, 17, len(big)), until("a" * 100000 + "b", 3, "b"))
for i in (-1, -20, -44, 1000044):
    try: print(plain(big, i))
    except IndexError as x: print("IndexError")
