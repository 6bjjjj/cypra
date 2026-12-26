# Loops over sized numbers, which get a version for newer processors. Each result is compared with that of a way that has none:
# one element at a time through a list of functions, so that nothing can be put together.
import math

def saturate(a: list[u8], b: list[u8], out: list[u8]):
    for i in range(len(a)): out[i] = u8(min(int(a[i]) + int(b[i]), 255))
def opaque(a: list[u32], out: list[u32]):
    for i in range(len(a)): out[i] = a[i] | 0xFF000000
def mix(a: list[u32], b: list[u32], out: list[u32]):
    for i in range(len(a)):
        f = a[i] >> 24
        g = 256 - f
        lo = (a[i] & 0xFF00FF) *% f +% (b[i] & 0xFF00FF) *% g >> 8 & 0xFF00FF
        hi = (a[i] >> 8 & 0xFF00FF) *% f +% (b[i] >> 8 & 0xFF00FF) *% g & 0xFF00FF00
        out[i] = lo | hi
def count(a: list[u64]) -> int:
    n = 0
    for x in a: n += x.bit_count()
    return n
def halve(a: list[f32], out: list[f32]):
    for i in range(len(a)): out[i] = a[i] * f32(0.3) + f32(1.0)
def widen(a: list[u8], out: list[f32]):
    for i in range(len(a)): out[i] = f32(a[i])
def squares(a: list[i32], out: list[i64]):
    for i in range(len(a)): out[i] = i64(a[i]) * i64(a[i])
def apart(a: list[u32], out: list[u32], t: int):
    parallel for i in range(len(a)): out[i] = a[i] ^ u32(t)

class Rows:
    data: list[u32]
    w: int
    def __init__(self, w: int, h: int):
        self.w = w
        self.data = [u32(i * 2654435761 % 4294967296) for i in range(w * h)]
    def turn(self, y: int):
        for x in range(self.w): self.data[y * self.w + x] ^= 0xFFFFFFFF

def check(name: str, n: int, ok: bool):
    if not ok: print("different:", name, n)

def main():
    for n in list(range(0, 70)) + [255, 256, 1001]:
        a = [u8(i * 91 % 256) for i in range(n)]
        b = [u8(i * 57 % 256) for i in range(n)]
        o = [u8(0)] * n
        saturate(a, b, o)
        slow = lambda x, y: x + y if x + y < 255 else 255
        check("saturate", n, all(int(o[i]) == slow(int(a[i]), int(b[i])) for i in range(n)))
        p = [u32(i * 2654435761 % 4294967296) for i in range(n)]
        q = [u32(i * 40503 * 65537 % 4294967296) for i in range(n)]
        r = [u32(0)] * n
        opaque(p, r)
        check("opaque", n, all(int(r[i]) == int(p[i]) % 16777216 + 255 * 16777216 for i in range(n)))
        mix(p, q, r)
        channel = lambda x, y, k, f: ((x >> k) % 256 * f + (y >> k) % 256 * (256 - f)) // 256 % 256
        same = lambda i: all(int(r[i]) >> k & 255 == channel(int(p[i]), int(q[i]), k, int(p[i]) >> 24) for k in (0, 8, 16, 24))
        check("mix", n, all(same(i) for i in range(n)))
        w = [u64(int(x)) << 31 ^ u64(int(x)) for x in p]
        check("count", n, count(w) == sum(bin(int(x)).count("1") for x in w))
        f = [f32(i) / f32(3.0) for i in range(n)]
        g = [f32(0)] * n
        halve(f, g)
        check("halve", n, all(g[i] == f32(f32(f[i] * f32(0.3)) + f32(1.0)) for i in range(n)))
        widen(a, g)
        check("widen", n, all(int(g[i]) == int(a[i]) for i in range(n)))
        s = [i32(i * 40000 - 20000000) for i in range(n)]
        t = [i64(0)] * n
        squares(s, t)
        check("squares", n, all(t[i] == int(s[i]) ** 2 for i in range(n)))
        apart(p, r, n)
        check("apart", n, all(int(r[i]) == int(p[i]) ^ n for i in range(n)))
    z = Rows(33, 5)
    before = z.data[:]
    z.turn(2)
    print(sum(int(z.data[i] != before[i]) for i in range(len(before))), z.data[66] == before[66] ^ 0xFFFFFFFF)
    try: saturate([u8(1), u8(2), u8(3)], [u8(1), u8(2)], [u8(0)] * 3)
    except IndexError as e: print("IndexError", e)
    try: z.turn(5)
    except IndexError as e: print("IndexError", e)
    print("done")
main()
