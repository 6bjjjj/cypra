# Tables without an index (up to 8 entries, runtime/dict.h) and text parameters under attack: keys whose __eq__ and __hash__ change the table or raise,
# hashes at the limits, keys of every type, changes in the middle of a statement, every operation against a model, copies, threads. Against CPython.
import json, copy, threading
from collections import OrderedDict, defaultdict, Counter
from dataclasses import dataclass
from enum import Enum
from typing import Iterator, Callable, Optional

class Random:
    def __init__(self, x: int): self.x = x
    def below(self, n: int) -> int:
        self.x = (self.x * 1103515245 + 12345) % 2147483648
        return self.x // 65536 % n

# ---------------------------------------------------------------- keys whose __eq__ changes the table, raises, counts
class Evil:
    table: "dict[Evil, int]" = {}
    mode: int = 0
    calls: int = 0
    log: list[str] = []
    def __init__(self, n: int, h: int):
        self.n = n
        self.h = h
    def __hash__(self) -> int: return self.h
    def __eq__(self, o: "Evil") -> bool:
        Evil.calls += 1
        m = Evil.mode
        if m:
            Evil.mode = 0
            if m == 1: Evil.table[Evil(1000 + Evil.calls, 77)] = -1       # grows
            elif m == 2: Evil.table.clear()
            elif m == 3:
                for k in list(Evil.table)[:2]: del Evil.table[k]
            elif m == 4: Evil.table.popitem()
            elif m == 5: raise ValueError(f"eq {min(self.n, o.n)} {max(self.n, o.n)}")
            elif m == 6:
                for i in range(20): Evil.table[Evil(2000 + i, i)] = i
            elif m == 7:
                Evil.table.clear()
                for i in range(3): Evil.table[Evil(3000 + i, self.h)] = i
        return self.n == o.n
    def __repr__(self) -> str: return f"E{self.n}"

def evil(size: int, mode: int, op: int, same: bool) -> str:
    d: dict[Evil, int] = {}
    for i in range(size): d[Evil(i, 5 if same or i % 2 else i)] = i * 10
    Evil.table = d
    Evil.calls = 0
    k = Evil(size // 2, 5 if same or size // 2 % 2 else size // 2)
    other = Evil(99, 5)
    Evil.mode = mode
    r = ""
    try:
        if op == 0: r = str(d.get(k))
        elif op == 1: d[k] = 1
        elif op == 2: r = str(d.pop(k, -5))
        elif op == 3: r = str(other in d)
        elif op == 4: d[other] = 2
        elif op == 5: r = str(d.setdefault(other, 3))
        elif op == 6: d[k] += 100
        elif op == 7: del d[k]
        elif op == 8: r = str({Evil(size // 2, 5): 7} == {other: 3})
    except ValueError as e: r = f"ValueError {e}"
    except KeyError as e: r = f"KeyError {e}"
    Evil.mode = 0
    return f"{r} {len(d)} {sorted(str(k) for k in d)} {sorted(d.values())}"

class BadHash:
    def __init__(self, n: int): self.n = n
    def __hash__(self) -> int:
        if self.n == 3: raise ValueError("no hash")
        return self.n
    def __eq__(self, o: "BadHash") -> bool: return self.n == o.n

def bad_hash() -> None:
    d: dict[BadHash, int] = {}
    for i in range(12):
        try: d[BadHash(i)] = i
        except ValueError as e: print("bad", i, e, len(d))
        try: print(d.get(BadHash(i), -1), BadHash(i) in d, end=" ")
        except ValueError as e: print("bad", i, e)
    print(len(d), list(d.values()))

# ---------------------------------------------------------------- hashes at the limits
class H:
    def __init__(self, n: int, h: int):
        self.n = n
        self.h = h
    def __hash__(self) -> int: return self.h
    def __eq__(self, o: "H") -> bool: return self.n == o.n
    def __repr__(self) -> str: return f"H{self.n}"

def hash_limits() -> None:
    hs = [0, 1, -1, -2, 2**61 - 1, 2**61 - 2, -(2**61), 9223372036854775807, -9223372036854775807 - 1, 255 << 55, 1 << 56, 2, 3]
    for n in range(1, len(hs) + 1):
        d = {H(i, hs[i]): i for i in range(n)}
        found = [d.get(H(i, hs[i]), -9) for i in range(len(hs))]
        wrong = [d.get(H(i, hs[(i + 1) % len(hs)]), -9) for i in range(0, 1)]
        for i in range(0, n, 2): del d[H(i, hs[i])]
        print(n, found, len(wrong), list(d.items()), [H(i, hs[i]) in d for i in range(n)])

# ---------------------------------------------------------------- keys of every type
@dataclass(frozen=True)
class Point:
    x: int
    y: float
    name: str = ""

class Color(Enum):
    RED = 1
    GREEN = 2
    BLUE = 3

def key_types() -> None:
    inf = float("inf")
    f: dict[float, str] = {}
    for x in [0.0, -0.0, inf, -inf, 1.0, 5e-324, -5e-324, 1.7976931348623157e308, 0.1 + 0.2, 0.3]:
        f[x] = f.get(x, "") + str(x) + ";"
        print(len(f), x in f, end=" ")
    print(f)
    del f[-0.0]
    print(0.0 in f, f.pop(-inf), len(f))
    ints: dict[int, int] = {}
    for i, n in enumerate([9223372036854775807, -9223372036854775807 - 1, 0, -1, 1, 2**32, -(2**32), 2**31, 2**62, -(2**62), 255, 256]):
        ints[n] = i
        print(ints[n], (n if n < 0 else n - 1) in ints, end=" ")
    print(ints)
    t: dict[tuple[int, str], int] = {}
    for i in range(10): t[(i % 7, "x" * (i % 3))] = i
    print(t, t.get((1, "x")), (1, "xx") in t)
    p: dict[Point, int] = {}
    for i in range(10): p[Point(i % 6, i % 6 / 2)] = i
    print(p, Point(2, 1.0) in p, Point(2, 1.5) in p)
    c: dict[Color, int] = {}
    for x in [Color.BLUE, Color.RED, Color.BLUE, Color.GREEN]: c[x] = c.get(x, 0) + 1
    print(c)
    o: dict[Optional[str], int] = {}
    for s in [None, "", "a", None, "\0", "\0\0", "a\0", "é", "e\u0301", "日本語テキスト", "🎈" * 4, "🎈" * 3, "x" * 15, "x" * 16, "x" * 15 + "\0"]:
        o[s] = o.get(s, 0) + 1
        print(len(o), o[s], end=" ")
    print(list(o.items()))
    fs: set[frozenset[int]] = set()
    for i in range(12): fs.add(frozenset([i % 4, i % 3, 7]))
    print(len(fs), frozenset([7, 0]) in fs, frozenset([7]) in fs)
    bo = {True: 1, False: 2}
    bo[1 > 0] += 5
    print(bo)

# ---------------------------------------------------------------- the body changes what is read
def mutations(n: int) -> None:
    for what in range(9):
        d = {i: i * i for i in range(n)}
        seen: list[int] = []
        r = ""
        try:
            for k in d:
                seen.append(k)
                if k == n // 2:
                    if what == 0: d[k] = -1
                    elif what == 1: del d[k]
                    elif what == 2:
                        del d[k]
                        d[100] = 1
                    elif what == 3: d.clear()
                    elif what == 4: d.update({100 + j: j for j in range(10)})
                    elif what == 5: d.popitem()
                    elif what == 6: d = {}
                    elif what == 7: break
                    elif what == 8:
                        d[100] = 1
                        del d[100]
        except RuntimeError as e: r = str(e)
        print(n, what, seen if what != 2 and what != 8 else len(seen) > 0, r if what != 2 and what != 8 else "", len(d))
    s = set(range(n))
    try:
        for x in s:
            if x == n // 2: s.add(x + 1000)
    except RuntimeError as e: print(e, len(s))

def grow_by(d: dict[str, int], n: int) -> int:
    for i in range(n): d[f"new{i}"] = i
    return n

def shrink(d: dict[str, int]) -> int:
    while len(d) > 1: d.popitem()
    return 7

def in_the_middle() -> None:
    for n in range(1, 10):
        d = {f"k{i}": i for i in range(n)}
        d["k0"] += grow_by(d, n)
        d["k0"] = d["k0"] * 2 + grow_by(d, 2 * n)
        print(d)
        d["k0"] += shrink(d)
        print(d, d.setdefault("k0", grow_by(d, 3)), d.get("zz", grow_by(d, 9)), len(d))
        x, d["k0"], d["y"] = d["k0"], shrink(d), 5
        print(x, d)

    made: dict[int, list[int]] = {}
    dd: defaultdict[int, list[int]] = defaultdict(list)
    for i in range(30): dd[i * 7 % 11].append(i)
    print(dict(dd), len(made))
    table: defaultdict[int, int] = defaultdict(int)
    calls = 0
    def factory() -> int:
        nonlocal calls
        calls += 1
        for j in range(calls): table[1000 + calls * 10 + j] = j
        return calls
    table.default_factory = factory
    for i in range(6): table[i] += 100
    print(sorted(table.items()), calls)

def aliases() -> None:
    for n in range(0, 11):
        d = {i: str(i) for i in range(n)}
        e = d
        e.update(d)
        d |= d
        f = d | e
        f[99] = "f"
        g = {**d, **f, 98: "g"}
        s = set(d)
        t = s.copy()
        s |= t
        a = s & t
        b = s ^ {0, 1, 50}
        s -= {n - 1}
        print(len(d), len(f), len(g), sorted(a), sorted(b), sorted(t), d == f, set(d.keys()) == set(range(n)), set(d) & set(f) == set(d), sorted(set(f) - set(d)))
        t ^= t
        print(len(s), s == set(), t <= s, set(range(n)) >= set(range(n - 1)), set(range(n)) > set(range(n)), {1, 2}.isdisjoint(set(range(n))))

def ordered(seed: int, n: int) -> int:
    r = Random(seed)
    o: OrderedDict[str, int] = OrderedDict()
    model: list[tuple[str, int]] = []
    h = 0
    for step in range(1500):
        k = "key" * (r.below(4) + 1) + str(r.below(n))
        at = [i for i, x in enumerate(model) if x[0] == k]
        op = r.below(9)
        if op < 3:
            o[k] = step
            if at: model[at[0]] = (k, step)
            else: model.append((k, step))
        elif op == 3 and at:
            o.move_to_end(k)
            model.append(model.pop(at[0]))
        elif op == 4 and at:
            o.move_to_end(k, last=False)
            model.insert(0, model.pop(at[0]))
        elif op == 5 and model:
            assert o.popitem(last=False) == model.pop(0)
        elif op == 6 and model:
            assert o.popitem() == model.pop()
        elif op == 7 and at:
            assert o.pop(k) == model.pop(at[0])[1]
        elif op == 8:
            c = o.copy()
            c["other"] = 1
            for x in list(c)[::2]: del c[x]
            if step % 3 == 0: o = OrderedDict(list(o.items()))
        assert list(o.items()) == model
        assert [x in o for x in ("key0", "keykey1", "zz")] == [any(m[0] == x for m in model) for x in ("key0", "keykey1", "zz")]
        assert list(reversed(o)) == [m[0] for m in reversed(model)]
        for x, v in o.items(): h = (h * 31 + v + len(x)) % 1000000007
    return h

def numbers(seed: int, n: int, spread: int) -> int:
    r = Random(seed)
    d: dict[int, int] = {}
    s: set[int] = set()
    model: list[tuple[int, int]] = []
    h = 0
    for step in range(3000):
        k = (r.below(n) - n // 2) * spread
        at = [i for i, x in enumerate(model) if x[0] == k]
        assert (k in d) == (k in s) == (len(at) > 0)
        op = r.below(8)
        if op < 4 - (step // 500 % 2) * 2:
            d[k] = step
            s.add(k)
            if at: model[at[0]] = (k, step)
            else: model.append((k, step))
        elif op < 6 and at:
            del d[k]
            s.remove(k)
            model.pop(at[0])
        elif op == 6:
            d, s = d.copy(), s.copy()
        elif op == 7 and step % 40 == 0:
            d.clear()
            s.clear()
            model = []
        assert list(d.items()) == model and len(s) == len(model)
        assert s == {m[0] for m in model} and d == dict(model)
        h = (h * 33 + len(d)) % 1000000007
    return h

# ---------------------------------------------------------------- text parameters
def reassigned(s: str, t: str) -> str:
    for i in range(3):
        s = s + t
        t = s[1:]
    return s + "|" + t

def in_try(s: str, n: int) -> str:
    try:
        s += "!"
        if n: raise ValueError(s)
        s = "no"
    except ValueError as e: return s + str(e)
    finally: s = "x"
    return s

def captured(s: str) -> tuple[Callable[[str], str], Callable[[], str]]:
    def add(t: str) -> str:
        nonlocal s
        s += t
        return s
    def get() -> str: return s
    return add, get

def pieces(s: str, sep: str) -> Iterator[str]:
    for x in s.split(sep):
        s = x + s[:3]
        yield s
        if x == "stop": return
    yield sep

def maybe(s: Optional[str], t: Optional[str] = None) -> str:
    if s is None:
        s = t
        if s is None: return "none"
    return s + (t or "-")

def mixed(s: "str | int | None") -> str:
    if isinstance(s, str): return "s" + s
    if s is None: return "n"
    return f"i{s}"

def many(*parts: str, end: str = ".") -> str: return "+".join(parts) + end
def down(s: str, seen: dict[str, int]) -> int:
    if s in seen: return seen[s]
    if not s: return 1
    r = down(s[1:], seen) + (down(s[2:], seen) if len(s) > 1 else 0)
    seen[s] = r
    return r
def raw(b: bytes, c: bytes) -> bytes:
    for i in range(2): b = b + c
    return b
def loop_with_break(s: str) -> str:
    for i in range(10):
        s = s[1:] + s[:1]
        if s.startswith("c"): break
        if i % 2: continue
        s += str(i)
    else: s = "end"
    return s
class Node:
    def __init__(self, name: str, up: "Node | None" = None):
        self.name = name
        self.up = up
        self.kids: dict[str, Node] = {}
    def __getitem__(self, key: str) -> "Node": return self.kids[key]
    def __setitem__(self, key: str, n: "Node") -> None: self.kids[key] = n
    def __contains__(self, key: str) -> bool: return key in self.kids
    def find(self, key: str) -> "Node | None":
        if key in self.kids: return self.kids[key]
        return self.up.find(key) if self.up else None

def texts() -> None:
    for s in ["", "abc", "ä€🎈", "x" * 15, "y" * 16, "z\0z", "long " * 20]:
        for t in ["", "é", "0123456789abcdef"]:
            print(len(reassigned(s, t)), reassigned(s, s)[-9:], in_try(s, 1), in_try(t, 0), maybe(s, t), maybe(None, t), maybe(s), maybe(None))
            add, get = captured(s)
            print(add(t), add(s), get(), list(pieces(s + ",stop,b", ",")), list(pieces(s, "z")), many(s, t, s), many(s, end=t), loop_with_break(s + "abc"))
    print(mixed("a"), mixed(5), mixed(None), raw(b"", b"a"), raw(b"0123456789", b"\xff\0"), down("abcdefghijklmnopqrstuvwxyz", {}))
    print(sorted(["b", "aaa", "cc", ""], key=lambda s: s + s[:1]), sorted({"b": 1, "a": 2}.items(), key=lambda p: p[0]))
    root = Node("root")
    at = root
    for i in range(12):
        for j in range(i % 9 + 1): at[f"kid{j}"] = Node(f"{i}.{j}", at)
        at = at[f"kid{i % 9}"]
    x = at.find("kid5")
    print(at.name, x.name if x else "-", "kid1" in root, "kid0" in root)
    try: print(at["nothing"].name)
    except KeyError as e: print("KeyError", e)

# ---------------------------------------------------------------- json, copies, weak, threads
def documents() -> None:
    for n in [0, 1, 4, 5, 6, 8, 9, 16, 17, 33]:
        text = "{" + ", ".join(f'"k{i}": {i if i % 3 else [i, None, True, {"a": i / 4}]}'.replace("None", "null").replace("True", "true").replace("'", '"') for i in range(n)) + "}"
        v = json.loads(text)
        print(len(v), json.dumps(v), json.dumps(v, sort_keys=True)[:50], v == json.loads(text))
    print(json.dumps(json.loads('{"a": 1, "b": 2, "a": 3, "": {"": {}}, "\\u00e9\\u0000": "\\ud83c\\udf88", "c": 1e400, "d": -0.0}')))
    try: json.loads('{"a": 1, "b"}')
    except ValueError as e: print("ValueError", str(e)[:20])

class Plain:
    def __init__(self, n: int): self.n = n

def copies() -> None:
    for n in [1, 3, 5, 6, 8, 9, 20]:
        d = {Plain(i): [i] for i in range(n)}
        c = copy.deepcopy(d)
        ks = list(c)
        print(n, all(k in c for k in ks), any(k in d for k in ks), [c[k][0] for k in ks], len({id(k) for k in ks}))
        c[ks[0]].append(5)
        e = copy.copy(d)
        del d[list(d)[0]]
        print(len(d), len(e), len(c), sum(len(x) for x in e.values()))

def threads() -> None:
    shared: dict[int, int] = {}
    lock = threading.Lock()
    def work(a: str, n: int) -> None:
        mine: dict[str, int] = {}
        for i in range(400):
            with lock: shared[i % 9] = shared.get(i % 9, 0) + 1
            mine[a + str(i % 7)] = mine.get(a + str(i % 7), 0) + n
            if i % 50 == 49: mine.pop(a + "1")
        with lock: shared[100 + n] = sum(mine.values())
    ts = [threading.Thread(target=work, args=("t" * (k * 5), k)) for k in range(4)]
    for t in ts: t.start()
    for t in ts: t.join()
    print(sorted(shared.items()))

def big() -> None:
    d = {i * 7: i for i in range(200000)}
    s = {i * 3 for i in range(200000)}
    print(len(d), sum(1 for x in s if x in d), len(s & set(d)), len(s - set(d)))
    q: OrderedDict[int, int] = OrderedDict()
    t = 0
    for i in range(300000):
        q[i] = i
        if len(q) > 5: t += q.popitem(last=False)[0]
        if i % 3 == 0: q.move_to_end(i - 2) if i - 2 in q else None
    print(t, list(q))
    q2 = OrderedDict((i, i) for i in range(150000))
    while len(q2) > 4: t += q2.popitem(last=False)[1]
    q2[-1] = 1
    print(t, q2)
    lists = [{j: j for j in range(i % 12)} for i in range(20000)]
    print(sum(len(x) for x in lists), sum(5 in x for x in lists), sum(sum(x.values()) for x in lists))
    words = Counter("a b c a b a dd ee ff gg hh ii jj a".split())
    print(words.most_common(3), words["zz"], len(words))

# Pieces of a longer text as keys, in every operation
def slices(size: int, n: int) -> int:
    text = "".join(chr(97 + k * k % 23) + ("é" if k % 5 == 0 else "") for k in range(size + n + 8))
    o: OrderedDict[str, int] = OrderedDict()
    s: set[str] = set()
    model: list[tuple[str, int]] = []
    r = Random(size * 100 + n)
    h = 0
    for step in range(600):
        i = r.below(n)
        k = text[i:i + size]
        at = [j for j, x in enumerate(model) if x[0] == k]
        assert (text[i:i + size] in o) == (text[i:i + size] in s) == (len(at) > 0)
        op = r.below(8)
        if op < 3:
            o[text[i:i + size]] = step
            s.add(text[i:i + size])
            if at: model[at[0]] = (k, step)
            else: model.append((k, step))
        elif op == 3 and at:
            assert o.pop(text[i:i + size]) == model.pop(at[0])[1]
            s.discard(text[i:i + size])
        elif op == 4 and at:
            del o[text[i:i + size]]
            model.pop(at[0])
            s.remove(text[i:i + size])
        elif op == 5 and at:
            o.move_to_end(text[i:i + size], last=step % 2 == 0)
            x = model.pop(at[0])
            if step % 2 == 0: model.append(x)
            else: model.insert(0, x)
        elif op == 6 and at:
            o[text[i:i + size]] += 1000
            model[at[0]] = (k, model[at[0]][1] + 1000)
        elif op == 7: h += o.setdefault(text[i:i + size], 5) if at else o.get(text[i:i + size + 1], 3)
        assert list(o.items()) == model and s == {m[0] for m in model}
        h = (h * 33 + len(o)) % 1000000007
    return h

def lazily(d: dict[str, int], pre: str) -> Iterator[str]:
    for k, v in d.items():
        pre += k
        yield f"{pre}{v}"

def main() -> None:
    n = 0
    for size in (1, 2, 4, 5, 6, 7, 8, 9, 12):
        for mode in range(8):
            for op in range(9):
                for same in (False, True):
                    n += 1
                    print(n, size, mode, op, same, evil(size, mode, op, same))
    bad_hash()
    hash_limits()
    key_types()
    for k in (1, 2, 5, 6, 8, 9): mutations(k)
    in_the_middle()
    aliases()
    for k in (1, 3, 5, 8, 10): print("ordered", k, ordered(k, k))
    for k in (2, 7, 9, 11, 18):
        for spread in (1, 1000003, 1 << 40): print("numbers", k, spread, numbers(k, k, spread))
    for size in (1, 8, 14, 15, 16, 17, 40, 200):
        for k in (1, 4, 7, 10, 25): print("slices", size, k, slices(size, k))
    texts()
    documents()
    copies()
    threads()
    big()
    g = {"a": 1, "b": 2, "c": 3, "d": 4, "e": 5}
    it = lazily(g, "p")
    print(next(it), next(it))
    g["a"] = 9
    print(list(it))
    it = lazily(g, "")
    next(it)
    g["f"] = 6
    try: print(list(it))
    except RuntimeError as e: print(e)

main()
