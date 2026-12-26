# Texts that go on from each other in every order, pieces with errors in the middle, generators, closures and recursion that share the end of one buffer, and strip with every
# kind of space: each text is compared with the list of its pieces, and all of it with CPython
class Dice:
    state: int = 7
    def __init__(self, seed: int): self.state = seed
    def next(self, n: int) -> int:
        self.state = (self.state * 1103515245 + 12345) % 2147483648
        return (self.state >> 8) % n

def h(s: str) -> str:
    v = 0
    for c in s: v = (v * 131 + ord(c)) % 1000000007
    return f"{len(s)}:{len(s.encode())}:{v}:{hash(s) == hash(''.join([x for x in s]))}"

PARTS = ["", "a", "bc", "\u00e9", "\u20ac", "\U0001f600", "0123456", "01234567", "012345678901234", "0123456789012345", "x\u00fc", "\x00", "\x7f", " ", "\x80", "abcdefghijklmnopqrstuvwxyz abcdefghijklmnopqrstuvwxyz"]

# many texts that go on from each other in all ways; every one is kept and checked against its list of pieces
def forest(d: Dice, rounds: int):
    texts: list[str] = [""] * 12
    lists: list[list[str]] = [[] for _ in range(12)]
    for i in range(rounds):
        a, b = d.next(12), d.next(12)
        way = d.next(10)
        if way < 4:
            for _ in range(d.next(30)):
                p = PARTS[d.next(len(PARTS))]
                texts[a] += p
                lists[a].append(p)
        elif way == 4: texts[a], lists[a] = texts[b], lists[b][:]
        elif way == 5 and len(texts[b]) < 3000:
            texts[a] += texts[b]
            lists[a] = lists[a] + lists[b]
        elif way == 6 and texts[b]:
            t = texts[b]
            for _ in range(d.next(20)):
                k = d.next(len(t))
                texts[a] += t[k]
                lists[a].append(t[k])
                texts[a] += t[k - len(t)]
                lists[a].append(t[k - len(t)])
        elif way == 7:
            n = d.next(len(texts[a]) + 1)
            whole = texts[a]
            texts[a] = whole[:n]
            lists[a] = [c for c in "".join(lists[a])[:n]]
        elif way == 8 and texts[a]:
            for _ in range(d.next(9)):
                texts[a] += texts[a][-1]
                lists[a].append(lists[a][-1][-1] if lists[a][-1] else texts[a][-2])
        elif len(texts[a]) > 6000: texts[a], lists[a] = "", []
        if texts[a] != "".join(lists[a]): print("WRONG", i, a, way)
        if i % 50 == 0: print(i, h(texts[a]))

# two pieces, errors in the middle, the order of evaluation
log: list[str] = []
grown = "grown text of more than sixteen "
def place(k: int, name: str) -> int:
    global grown
    log.append(name)
    grown += name
    if k == 99: raise ValueError(name)
    return k
def order(t: str, u: str, i: int, j: int) -> str:
    global grown
    s = "start of a text that is long "
    s += "x"
    s += "y"
    before = s
    try:
        s += t[place(i, "i")] + u[place(j, "j")]
        s += t[place(i, "k")]
    except IndexError as e: s += "!I" + str(e)
    except ValueError as e: s += "!V" + str(e)
    s += "z"
    before += "q"
    grown += t[place(0, "m")]
    return s + "|" + before + "|" + grown[-12:] + "|" + ",".join(log[-4:])
def two(t: str, u: str, i: int, j: int) -> str:
    s = "another text that is quite long, too"
    s += t[0]
    keep = s
    try: s += t[i] + u[j]
    except IndexError: s += "E"
    keep += u[0]
    s += s[-1]
    s += s[len(s) - 1] + s[0]
    return s + keep

def gen(t: str):
    s = "a generator's text, more than 15"
    for i in range(len(t)):
        s += t[i]
        yield s
        s += "."
def fold(t: str) -> list[str]:
    s = "a list of texts, all from one buffer"
    out: list[str] = []
    for i in range(len(t)):
        s += t[i]
        out.append(s)
        if i % 7 == 6: s = out[i - 3]
        if i % 11 == 10: break
    else: s += "end"
    out.append(s)
    return out
def closure(t: str):
    s = "text of a closure, long enough...."
    def add(i: int) -> str:
        nonlocal s
        s += t[i]
        return s
    return add
def rec(t: str, s: str, n: int) -> str:
    if n == 0: return s
    s += t[n % len(t)]
    a = rec(t, s, n - 1) if n % 2 else s
    s += t[(n + 1) % len(t)]
    return a if len(a) > len(s) else s + a[-1]

SPACES = ["\t", "\n", "\x0b", "\x0c", "\r", "\x1c", "\x1d", "\x1e", "\x1f", " ", "\x85", "\xa0", "\u1680", "\u2000", "\u2028", "\u3000", "\x00", "\x08", "\x0e", "\x1b", "!", "\x7f", "\x80", "\u200b", "\ufeff"]
def strips(d: Dice):
    v = 0
    for i in range(1500):
        n, a, b = d.next(40), d.next(5), d.next(5)
        body = "".join([chr(33 + d.next(94)) for _ in range(n)])
        if d.next(3) == 0 and n: body = body[:n // 2] + SPACES[d.next(len(SPACES))] + body[n // 2:]
        m = 16 if d.next(2) else len(SPACES)
        s = "".join([SPACES[d.next(m) if m > 16 else d.next(10)] for _ in range(a)]) + body + "".join([SPACES[d.next(m) if m > 16 else d.next(10)] for _ in range(b)])
        if d.next(4) == 0:
            g = ""
            for c in s: g += c
            s = g
        x, y, z = s.strip(), s.lstrip(), s.rstrip()
        r = x + "|" + y + "|" + z
        if x != y.rstrip() or x != z.lstrip() or hash(x) != hash("".join([c for c in x])) or {x: 1}.get("".join([c for c in x]), 0) != 1: print("WRONG strip", ascii(s))
        y += "tail"
        x += "t"
        for c in r + x + y: v = (v * 131 + ord(c)) % 1000000007
        if i % 200 == 0: print(i, v, ascii(r))
    for n in range(0, 36):
        s = " " * n
        print(n, repr(s.strip()), repr(s.lstrip()), repr(s.rstrip()), repr((s + "x" + s).strip()), len((s + "x" + s).lstrip()), len((s + "x" + s).rstrip()), end=";")
    print()

d = Dice(1)
forest(d, 1500)
strips(d)
T = "0123456789 abcdefghijklmnop"
for t in (T, "short", "h\u00e9llo w\u00f6rld and more than sixteen", T + "\u20ac"):
    for i, j in ((0, 1), (3, 50), (50, 3), (50, 50), (99, 1), (1, 99), (-1, -2), (-50, 0), (99, 99)): print(ascii(order(t, T, i, j)))
    for i, j in ((0, 1), (3, 50), (50, 3), (50, 50), (-1, -2), (-50, 0), (-9223372036854775807, 9223372036854775807)): print(ascii(two(t, T, i, j)))
    print([h(x) for x in gen(t)][-3:], [x for x in gen(t)][2])
    a, b = gen(t), gen(t[::-1])
    print(ascii([x + y for x, y in zip(a, b)][-1]))
    f = fold(t)
    print(ascii(f[-1]), ascii(f[4]), sum([len(x) for x in f]))
    c1, c2 = closure(t), closure(t)
    x1, x2 = c1(0), c2(1)
    print(ascii(c1(2) + c2(3) + x1 + x2 + c1(-1)))
    print(h(rec(t, "beginning, more than fifteen ", 60)))
# one huge text and what is cut from it
big = ""
for i in range(300000): big += T[i % 27]
old = big
big += "\u00e9"
for i in range(1000): big += T[i % 27]
old += "end"
print(h(big), h(old), old[-5:], big[299998:300003] == T[299998 % 27] + T[299999 % 27] + "\u00e9" + "01")
table: dict[str, int] = {}
w = ""
for i in range(20000):
    c = T[i * 7 % 27]
    if c == " ":
        table[w] = (table[w] if w in table else 0) + 1
        w = ""
    else: w += c
    if i % 5000 == 77: w += "long word that needs a buffer"
print(len(table), sorted(table.items(), key=lambda x: (-x[1], x[0]))[:4])
