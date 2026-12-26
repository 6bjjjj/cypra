# Pieces of texts as keys where it could go wrong: the text changes or goes away, exceptions, generators, closures, recursion, None, texts that are
# not ASCII, every length with one other letter, keys made in every way, ends far outside
import gc, os, sys, random
from collections import Counter, defaultdict, OrderedDict

def make(n: int, seed: int) -> str:
    out = []
    for _ in range(n):
        seed = (seed * 3877 + 29573) % 139968
        out.append("ACGT"[seed * 4 // 139968])
    return "".join(out)

def optional_keys(text: str):
    d: dict[str | None, int] = {}
    s: set[str | None] = set()
    d[None] = 1
    for i in range(0, 60, 7):
        d[text[i:i + 20]] = i
        s.add(text[i:i + 20])
        s.add(None)
        d[None] = d.get(None, 0) + 1
    d[""] = 5
    d[text[5:5]] = d.get(text[9:3], 0) + 1
    print(len(d), d[None], d[""], text[7:27] in d, None in s, "" in s, len(s), text[8:28] in s)
    print([k is None for k in d][:3])

def bytes_keys(data: bytes):
    d: dict[str, int] = {}
    for i in range(0, 200):
        piece = data[i % 50:i % 50 + 20].decode()
        d[piece] = d.get(piece, 0) + 1
    print(len(d), sum(d.values()), sorted(d)[0], data[3:23].decode() in d, data[100:120].decode() in d)

def tuple_keys(text: str):
    d: dict[tuple[str, int], int] = {}
    for i in range(100):
        d[(text[i % 9:i % 9 + 18], i % 2)] = i
    print(len(d), sorted(d.items())[:2])

# every place of every length: one other letter must not be found, the same bytes must be
def one_letter():
    long = "x" * 40 + "abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-+" * 2 + "y" * 40
    bad = 0
    for n in list(range(14, 36)) + [47, 48, 49, 55, 56, 57, 63, 64, 65, 72, 73, 100]:
        d: dict[str, int] = {}
        d[long[40:40 + n]] = n
        whole = "".join(list(long[40:40 + n]))
        if whole not in d or d.get(whole) != n: bad += 1
        for at in range(n):
            other = long[:40 + at] + "#" + long[41 + at:]
            if other[40:40 + n] in d: bad += 1
            d[other[40:40 + n]] = at
            if d[other[40:40 + n]] != at: bad += 1
        if len(d) != n + 1: bad += 1
        if d.get(long[40:40 + n]) != n: bad += 1
        if d.get(long[40:41 + n]) is not None or d.get(long[39:39 + n]) is not None: bad += 1
    print("one letter", bad)

# keys made in every way find each other
def kinds(n: int):
    base = make(400, 7)
    want = base[30:30 + n]
    room = ""
    for c in want: room += c
    room2 = "" + room
    room2 += "tail"
    made = [want, "".join(list(want)), room, room2[:n], want.encode().decode(), f"{want[:3]}{want[3:]}", (base + base)[30:30 + n], (" " + want + " ").strip(), (want + "|" + want).split("|")[1], want.lower().upper(), ("." + want)[1:]]
    ok = 0
    for a in made:
        d: dict[str, int] = {a: 1}
        s: set[str] = {a}
        for b in made: ok += (b in d) + (b in s) + (hash(a) == hash(b))
        ok += (base[30:30 + n] in d) + (base[30:30 + n] in s) + d[base[30:30 + n]] + (base[31:31 + n] in d)
        d[base[30:30 + n]] = 2
        s.add(base[30:30 + n])
        ok += len(d) + len(s) + d[a]
    print(n, ok)

# the text changes while the piece is alive
def changing(k: int):
    text = make(500, 3)
    d: dict[str, int] = {}
    for i in range(300):
        piece = text[i % 100:i % 100 + k]
        text = text[1:] + "ACGT"[i % 4]
        gc.collect() if i % 50 == 0 else None
        waste = [str(i) * 9 for _ in range(20)]
        d[piece] = d.get(piece, 0) + len(waste)
    text = ""
    gc.collect()
    print(k, len(d), sum(d.values()), sorted(d)[:2], "".join(d)[-50:])

class Box:
    text: str
    d: dict[str, int]
    def __init__(self, text: str):
        self.text = text
        self.d = {}
    def change(self, n: int) -> int:
        self.text = make(3000, n)
        for i in range(40): self.d[self.text[i:i + 19]] = i
        gc.collect()
        w = [make(60, i) for i in range(50)]
        return len(w) + n
    def run(self):
        for n in range(20):
            self.d[self.text[5:24]] = self.change(n)
            self.d[self.text[5:24]] += self.change(n + 100)
            self.d.setdefault(self.text[50:70], self.change(n + 200))
        print("box", len(self.d), sum(self.d.values()), sorted(self.d)[:2])

def errors(k: int):
    d: dict[str, int] = {}
    told = []
    for i in range(12):
        text = make(3000, i)
        try:
            piece = text[i:i + k]
            if i % 3 == 0: d[piece] = i
            told.append(str(d[piece]))
        except KeyError as e:
            text = ""
            gc.collect()
            w = [make(50, j) for j in range(30)]
            told.append(str(e) + str(len(w)))
        finally:
            told.append(str(len(d)))
        if i == 9: break
        if i == 4: continue
    print(told)

def early(text: str, k: int, d: dict[str, int]) -> int:
    for i in range(len(text) - k):
        piece = text[i:i + k]
        if piece in d: return i
        try:
            d[piece] = i
            if i == 40: return -i
        finally:
            d[text[i:i + k]] += 1
    else: return -1000

def pieces(n: int, k: int, d: dict[str, int]):
    text = make(n, 11)
    for i in range(n - k):
        piece = text[i:i + k]
        yield i
        if piece in d: d[piece] += 1
        else: d[piece] = 1
    text = ""
    yield -1

def closures(text: str):
    d: dict[str, int] = {}
    fs = []
    for i in range(6):
        piece = text[i:i + 21]
        d[piece] = i
        fs.append(lambda: piece)
        def look(j: int) -> int:
            part = text[j:j + 21]
            return d.get(part, -1)
        fs.append(lambda: str(look(i)))
    print([f() for f in fs][-3:], len(d))

def recurse(text: str, d: dict[str, int], depth: int) -> int:
    piece = text[depth:depth + 17]
    if depth == 200: return d.get(piece, 0)
    d[piece] = depth
    r = recurse(text[1:] if depth % 50 == 0 else text, d, depth + 1)
    return r + d[piece] + d[text[depth:depth + 17]]

def mixed(text: str):
    a: dict[str, list[int]] = {}
    b: dict[str, str] = {}
    known = {"ACGTACGTACGTACGTAA", text[3:21], "AAAAAAAAAAAAAAAAAA"}
    n = 0
    for i in range(300):
        j = i * 7 % 90
        a.setdefault(text[j:j + 18], []).append(i)
        b[text[j:j + 18]] = text[j:j + 18]
        b[text[j:j + 40]] = b.get(text[j:j + 40], "") + text[j:j + 17]
        n += text[j:j + 18] in known
        n += text[j:j + 18] not in {"ACGTACGTACGTACGTAA", "CCCCCCCCCCCCCCCCCC"}
        if i % 5 == 0: del a[text[j:j + 18]]
        if i % 11 == 0: b.pop(text[j:j + 18])
        if (w := text[j:j + 19]) in b: n += 1000
        else: b[w] = "w"
    print(len(a), len(b), n, sum(map(len, a.values())), sum(map(len, b.values())))
    c = {text[i:i + 20]: i for i in range(100)}
    s = {text[i % 13:i % 13 + 20] for i in range(100)}
    f = frozenset(text[i % 14:i % 14 + 20] for i in range(100))
    t = Counter(text[i % 13:i % 13 + 20] for i in range(100))
    u: defaultdict[str, int] = defaultdict(int)
    o: OrderedDict[str, int] = OrderedDict()
    for i in range(100):
        u[text[i % 17:i % 17 + 20]] += 1
        o[text[i % 17:i % 17 + 20]] = i
        if i % 3 == 0: o.move_to_end(text[i % 17:i % 17 + 20], last=i % 2 == 0)
    print(len(c), len(s), len(f), len(f - frozenset(s)), t.most_common(2), len(u), sum(u.values()), list(o.values()))
    e = dict(c)
    e.update({k: 1 for k in list(s)[:4]})
    print(len(e | {text[0:20]: 3}), e == c, c == {text[i:i + 20]: i for i in range(100)}, s <= set(c), len(s & set(f)), len(s ^ set(f)))

def unset(text: str):
    d = {text[2:20]: 4}
    piece = text[2:20]
    print(d[piece])
    del piece
    piece = text[3:21]
    print(piece in d)

def ends(text: str):
    d: dict[str, int] = {}
    big = sys.maxsize
    n = len(text)
    for lo in -big - 1, -big, -n - 3, -n, -20, -1, 0, 1, n - 17, n - 1, n, n + 1, big:
        for hi in -big - 1, -big, -n, -19, -1, 0, 1, 17, n - 1, n, n + 1, big - 1, big:
            piece = text[lo:hi]
            d[piece] = d.get(piece, 0) + 1
            d[text[lo:]] = 1
            d[text[:hi]] = 2
            d[text[lo:hi:2]] = 3
    print(len(d), sum(d.values()), sum(len(k) for k in d))

def not_ascii():
    text = "\u00e9\u4e2d\U0001f600abc\0defgh" * 700
    plain = "0123456789abcdefghijklmnopqrstuvwxyz\0\x7f" * 700
    for x in text, plain, text + plain, plain + text:
        d: dict[str, int] = {}
        for i in range(0, 900):
            for k in 5, 8, 15, 16, 17, 31, 33:
                piece = x[i:i + k]
                d[piece] = d.get(piece, 0) + 1
                if x[len(x) - i - k:len(x) - i] in d: d[x[len(x) - i - k:len(x) - i]] += 1
        print(len(d), sum(d.values()), sum(len(k) for k in d), max(d) == max(list(d)), all("".join(list(k)) in d for k in d))

def rounds():
    d: dict[str, int] = {}
    buf = ""
    for i in range(4000):
        buf += chr(97 + i * i % 26)
        if len(buf) == 170 or len(buf) > 30 and i % 97 == 0:
            d[buf[1:18]] = i
            d[buf[len(buf) - 17:len(buf)]] = i
            buf = "" if i % 2 else buf[5:]
    parts: list[str] = []
    for i in range(3000):
        parts.append(chr(97 + i * 7 % 23))
        if len(parts) == 140:
            line = "".join(parts)
            d[line[3:20]] = d.get(line[3:20], 0) + 1
            parts.clear()
    gc.collect()
    print(len(d), sum(d.values()), sorted(d)[:3], sorted(d)[-3:])

def lines(name: str):
    with open(name, "w") as f:
        for i in range(400): f.write(make(20 + i % 300, i % 60) + "\n")
    d: dict[str, int] = {}
    with open(name) as f:
        for line in f:
            d[line[1:18]] = d.get(line[1:18], 0) + 1
            for w in line.split("A"):
                if len(w) > 17: d[w[0:17]] = 7
    with open(name) as f:
        text = f.read()
    for line in text.splitlines():
        key = line[1:18]
        d[key] += 1
    text = ""
    gc.collect()
    print(len(d), sum(d.values()), sorted(d)[:2])

def shadow(seed: int):
    r = random.Random(seed)
    text = make(2000, seed)
    d: dict[str, int] = {}
    model: dict[tuple[str, ...], int] = {}
    wrong = 0
    for step in range(6000):
        i, k = r.randrange(60), r.choice([3, 15, 16, 17, 20, 24, 25, 32, 33, 64, 70])
        key = tuple(text[i:i + k])
        op = r.randrange(6)
        if op < 2:
            d[text[i:i + k]] = step
            model[key] = step
        elif op == 2:
            if d.get(text[i:i + k], -1) != model.get(key, -1): wrong += 1
        elif op == 3:
            if (text[i:i + k] in d) != (key in model): wrong += 1
            if text[i:i + k] in d:
                del d[text[i:i + k]]
                del model[key]
        elif op == 4:
            if d.setdefault(text[i:i + k], step) != model.setdefault(key, step): wrong += 1
        elif step % 40 == 5: text = make(2000, seed) if step % 80 == 5 else text[:1000] + text[1000:]
    print(seed, wrong, len(d) == len(model), ["".join(k) for k in model] == list(d), list(d.values()) == list(model.values()))

top_text = make(700, 5)
top: dict[str, int] = {}
for top_i in range(200):
    top_piece = top_text[top_i:top_i + 22]
    top[top_piece] = top.get(top_piece, 0) + 1

def main():
    text = make(1200, 42)
    optional_keys(text)
    bytes_keys(text.encode())
    tuple_keys(text)
    one_letter()
    for n in 15, 16, 17, 23, 24, 31, 32, 33, 64, 65, 200: kinds(n)
    for k in 16, 20, 33: changing(k)
    Box(make(3000, 1)).run()
    errors(18)
    errors(40)
    d: dict[str, int] = {}
    print(early(text, 20, d), early(text, 20, d), early(text[50:], 20, d), len(d), sum(d.values()))
    print(sum(pieces(900, 20, d)), len(d), sum(d.values()))
    g = pieces(900, 20, d)
    for x in g:
        if x == 30: break
    g.close()
    gc.collect()
    closures(text)
    print(recurse(text, {}, 0))
    mixed(text)
    unset(text)
    ends(make(60, 9))
    ends(make(600, 9))
    not_ascii()
    rounds()
    lines("_py_dict_text_hostile.tmp")
    os.remove("_py_dict_text_hostile.tmp")
    for seed in 1, 2, 3: shadow(seed)
    print(len(top), sum(top.values()), len(top_piece))
main()
