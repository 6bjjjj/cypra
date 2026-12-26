# list of bytes += text.encode() in every place where a list can stand, and the text of floats at the limits of the short ways
import json
import hashlib
import struct
import threading
from dataclasses import dataclass, field

class Rng:
    s: int
    def __init__(self, seed: int): self.s = seed
    def next(self) -> int:
        self.s = (self.s * 1048573 + 11) % 8796093022208
        return self.s >> 11
    def below(self, n: int) -> int: return self.next() % n

def md(x: bytes) -> str: return hashlib.md5(x).hexdigest()

# ---- floats
def show(x: float) -> str: return repr(x) + "|" + str(-x) + "|" + f"{x}" + "|" + json.dumps(x) + "|" + str([x, -x])

def floats():
    edge = [0.0, 1e-4, 9.999999999999999e-05, 0.00010000000000000002, 0.0001000000000000001, 0.00010001, 0.00019999, 9999999.99999999, 9999999.999999998, 9999999.999999996, 9999999.99999999, 10000000.0,
            10000000.000000002, 9999999.0, 9999998.99999999, 9999999.9, 99999.99999999, 1.00000001, 1.000000005, 1.000000015, 0.000100005, 0.12345678499999999, 0.123456785, 0.12345679, 4194304.00000001, 8388608.00000001,
            8388607.99999999, 0.5, 0.25, 0.00390625, 0.000244140625, 0.0001220703125, 5e-324, 2.2250738585072014e-308, 1.7976931348623157e308, 9007199254740992.0, 9007199254740993.0, 9007199254740991.0, 4503599627370495.5,
            1e15, 1e16, 1e17, 123456789012345.6, 1e21, 1e22, 1e23, 0.1, 0.2, 0.30000000000000004, 1 / 3, 2 / 3, 100000000.0, 100000000.5, 99999999.99999999]
    for x in edge: print(show(x))
    inf = float("inf")
    print(inf, -inf, inf - inf, -0.0, repr(-0.0), json.dumps([inf, -inf, inf - inf, -0.0]), str((1.5, -0.0)), {0.12345678: -0.00012})
    r = Rng(4711)
    for places in range(0, 19):
        out: list[str] = []
        for k in range(600):
            top = [10, 1000, 100000, 10000000, 100000000, 1000000000000][k % 6]
            x = float(str(r.below(top)) + "." + str(r.below(10 ** min(places, 9))).rjust(min(places, 9), "0") + (str(r.below(1000000000)).rjust(9, "0")[:places - 9] if places > 9 else ""))
            for y in [x, x * 1.0000000000000002, x * 0.9999999999999999, x / 10000.0, x / 100000000.0]:
                out.append(repr(y))
                if float(out[-1]) != y: print("no way back", out[-1])
        print(places, md("\n".join(out).encode()))
    bits: list[str] = []
    for k in range(12000):
        u = (r.below(4294967296) - 2147483648) << 32 | r.below(4294967296)
        if k % 2: u = (u & 0x000FFFFFFFFFFFFF) | (1009 + r.below(40)) << 52
        y = struct.unpack("<d", struct.pack("<q", u))[0]
        if y == y: bits.append(str(y))
    print("bits", len(bits), md("\n".join(bits).encode()))

# ---- bytes that grow by texts
G = bytearray()
WORDS = ["", "a", "\x00", "0123456", "01234567", "0123456789abcd", "0123456789abcde", "0123456789abcdef", "0123456789abcdef0", "\u0627\u0644\u0639", "\u20ac\u20ac\u20ac\u20ac\u20ac", "\U0001f600\U0001f600\U0001f600", "\U0001f600\U0001f600\U0001f600\U0001f600", "x\x00y", "\x7f\x80\xff", "long " * 40]

def lengths():
    total = 0
    parts: list[bytes] = []
    for have in range(0, 70):
        for w in WORDS:
            out = bytearray(b"#" * have)
            other = bytearray(b"@" * have)
            out += w.encode()
            other += b"!"
            out += w.encode()
            snap = bytes(out)
            out += w[1:].encode()
            out += w[:-1].encode()
            assert snap == bytes(out[:len(snap)]) and bytes(other) == b"@" * have + b"!"
            total += len(out)
            parts.append(bytes(out))
    print(total, md(b"".join(parts)))

def param(out: bytearray, w: str, n: int):
    for _ in range(n): out += w.encode()

def grow_global(w: str):
    global G
    G += w.encode()

@dataclass
class Box:
    out: bytearray = field(default_factory=bytearray)
    n: int = 0
    def add(self, w: str): self.out += w.encode()
    def swap(self) -> str:
        self.out = bytearray(b"new")
        self.n += 1
        return "sw" + str(self.n)
    def clear(self) -> str:
        self.out.clear()
        return "cleared"
    def grow(self) -> str:
        for k in range(100): self.out.append(k)
        return "grown"
    def fail(self, k: int) -> str:
        if k % 3 == 2: raise ValueError("no " + str(k))
        return "k" + str(k)

def aliases():
    a = bytearray(b"start")
    b = a
    b += "xy".encode()
    a += "\u20ac".encode()
    print(bytes(a), bytes(b), a is b)
    rows = [bytearray() for _ in range(4)]
    rows.append(rows[0])
    for k in range(40): rows[k % 5] += WORDS[k % len(WORDS)].encode()
    print([len(x) for x in rows], md(b"|".join([bytes(x) for x in rows])))
    named = {"a": bytearray(), "b": bytearray()}
    for k in range(40): named["ab"[k % 2]] += str(k).encode() + WORDS[k % len(WORDS)].encode()
    print({k: md(bytes(v)) for k, v in named.items()})
    try: named["c"] += "x".encode()
    except KeyError as e: print("KeyError", e)
    calls: list[str] = []
    def row(k: int) -> int:
        calls.append("row" + str(k))
        return k
    def text(k: int) -> str:
        calls.append("text" + str(k))
        return "t" + str(k)
    rows[row(1)] += text(2).encode()
    print(calls, len(rows[1]))
    try: rows[row(9)] += text(3).encode()
    except IndexError: print("IndexError", calls)
    s = bytearray(b"abc")
    for _ in range(6): s += s.decode().encode()
    print(len(s), md(bytes(s)))
    s = bytearray(b"0123456789" * 5)
    part = s[3:20]
    keep = bytes(s[4:30])
    del s[5:]
    s += "Z".encode()
    s += "".encode()
    print(bytes(s), bytes(part), keep)
    n = 0
    for x in s:
        if n < 30: s += "ab".encode()
        n += 1
    print(n, len(s))
    while len(s) > 3: s.pop()
    s += "\u0627".encode()
    s += bytes(20)
    print(bytes(s))

def fields():
    b = Box()
    for w in WORDS: b.add(w)
    print(len(b.out), md(bytes(b.out)))
    b.out += b.clear().encode()
    print(bytes(b.out))
    b.out += b.grow().encode()
    print(len(b.out), bytes(b.out[-8:]))
    done = 0
    for k in range(10):
        try:
            b.out += b.fail(k).encode()
            done += 1
        except ValueError as e: b.out += str(e).encode()
        finally: b.out += ";".encode()
    print(done, bytes(b.out[-40:]))

def early(words: list[str], stop: str) -> bytes:
    out = bytearray()
    for w in words:
        if w == "skip": continue
        if w == stop: return bytes(out)
        if w == "break": break
        out += w.encode()
        out += ",".encode()
    else: out += "whole".encode()
    out += "end".encode()
    return bytes(out)

def chunks(words: list[str]):
    out = bytearray()
    for w in words:
        out += w.encode()
        if len(out) > 20:
            yield bytes(out)
            out.clear()
    yield bytes(out)

def closure() -> bytes:
    out = bytearray()
    n = 0
    def put(w: str):
        nonlocal n
        nonlocal out
        out += w.encode()
        n += 1
        if n == 5: out = bytearray(b"other")
    for w in WORDS[:9]: put(w)
    return bytes(out)

def deep(out: bytearray, k: int):
    if k == 0: return
    out += "(".encode()
    out += str(k).encode()
    deep(out, k - 1)
    out += ")".encode()

def maybe(w: str | None, out: bytearray):
    if w is not None: out += w.encode()
    out += (w or "none").encode()
    out += ("yes" if w else "no").encode()

def threads():
    shared = bytearray()
    lock = threading.Lock()
    results: list[bytes] = [b""] * 8
    def work(k: int):
        nonlocal shared
        mine = bytearray()
        for j in range(20000):
            mine += WORDS[(j + k) % 15].encode()
            if j % 100 == 0:
                with lock: shared += "0123456789abc".encode()
        results[k] = bytes(mine)
    ts = [threading.Thread(target=work, args=(k,)) for k in range(8)]
    for t in ts: t.start()
    for t in ts: t.join()
    print(len(shared), bytes(shared) == b"0123456789abc" * 1600, [md(x) for x in results])

def rounds(n: int) -> int:
    total = 0
    for k in range(n):
        out = bytearray()
        for j in range(k % 50):
            out += str(j * k).encode()
            out += ":".encode()
            out += WORDS[j % 16].encode()
        total += sum(out) + len(out)
    return total

def grown():
    for w in WORDS: grow_global(w)
    print(len(G), md(bytes(G)))
    out = bytearray()
    param(out, "ab", 9)
    param(out, "0123456789abcde", 9)
    param(out, "", 9)
    print(len(out), md(bytes(out)))
    print(early(["a", "skip", "b"], "q"), early(["a", "stop", "b"], "stop"), early(["a", "break", "b"], ""), early([], ""))
    print([len(x) for x in chunks(WORDS)], md(b"/".join(chunks(WORDS))))
    print(closure())
    out = bytearray()
    deep(out, 300)
    print(md(bytes(out)))
    maybe(None, out)
    maybe("", out)
    maybe("q", out)
    print(bytes(out[-30:]))
    big = bytearray()
    for k in range(300000): big += "0123456789abcde"[:k & 15].encode()
    print(len(big), md(bytes(big)))
    try: out += "caf\u00e9".encode("ascii")
    except UnicodeEncodeError: print("UnicodeEncodeError", len(out))
    print(rounds(2000))

floats()
lengths()
aliases()
fields()
grown()
threads()
