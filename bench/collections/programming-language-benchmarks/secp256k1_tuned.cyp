# own field arithmetic, ten digits of 26 bits
import sys
from bigint import BigInt, big

P = big(2) ** 256 - 2 ** 32 - 977                        # the field
N = big("fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141", 16)      # the number of points
A1 = big("3086d221a7d46bcde86c90e49284eb15", 16)
B1 = -big("e4437ed6010e88286f547fa90abfe4c3", 16)
A2 = big("114ca50f7a8e2f3f657c1108d9d44cfd8", 16)
KEY = big("2DEE927079283C3C4FCA3EF970FF4D38B64592E3FE0AB0DAD9132D70B5BC7693", 16)
MASK: u64 = 0x3FFFFFF

# A number modulo P in digits of 26 bits, the lowest first. A digit may be a little larger than 26 bits: only number() makes it unique. The product of two
# digits then has room for the sum of ten in 64 bits.
struct Fe:
    a: u64
    b: u64
    c: u64
    d: u64
    e: u64
    f: u64
    g: u64
    h: u64
    i: u64
    j: u64

    @inline
    def __add__(self, b: Fe) -> Fe:
        a = self
        return carry(a.a +% b.a, a.b +% b.b, a.c +% b.c, a.d +% b.d, a.e +% b.e, a.f +% b.f, a.g +% b.g, a.h +% b.h, a.i +% b.i, a.j +% b.j)
    # a + 16 P - b, so that no digit becomes negative
    @inline
    def __sub__(self, b: Fe) -> Fe:
        a = self
        return carry(a.a +% 0x3fffc2f0 -% b.a, a.b +% 0x3ffffbf0 -% b.b, a.c +% 0x3ffffff0 -% b.c, a.d +% 0x3ffffff0 -% b.d, a.e +% 0x3ffffff0 -% b.e, a.f +% 0x3ffffff0 -% b.f, a.g +% 0x3ffffff0 -% b.g, a.h +% 0x3ffffff0 -% b.h, a.i +% 0x3ffffff0 -% b.i, a.j +% 0x3fffff0 -% b.j)
    def __mul__(self, b: Fe) -> Fe: return product(self, b)
    def is_zero(self) -> bool: return number(self) == 0

# Hands on what is above 26 bits; 2**256 is 2**32 + 977 modulo P, and the last digit begins at bit 234
@inline
def carry(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, i: u64, j: u64) -> Fe:
    top = j >> 22
    j &= 0x3FFFFF
    a = a +% top *% 977
    b = b +% (top << 6) +% (a >> 26)
    c = c +% (b >> 26)
    d = d +% (c >> 26)
    e = e +% (d >> 26)
    f = f +% (e >> 26)
    g = g +% (f >> 26)
    h = h +% (g >> 26)
    i = i +% (h >> 26)
    j = j +% (i >> 26)
    return Fe(a & MASK, b & MASK, c & MASK, d & MASK, e & MASK, f & MASK, g & MASK, h & MASK, i & MASK, j)

# The 19 columns of a product, modulo P: 2**260 is 2**36 + 15632 there, so column 10 + k counts 15632 times for column k and 1024 times for column k + 1
@inline
def reduce(c0: u64, c1: u64, c2: u64, c3: u64, c4: u64, c5: u64, c6: u64, c7: u64, c8: u64, c9: u64, c10: u64, c11: u64, c12: u64, c13: u64, c14: u64, c15: u64, c16: u64, c17: u64, c18: u64) -> Fe:
    c11 = c11 +% (c10 >> 26)
    c12 = c12 +% (c11 >> 26)
    c13 = c13 +% (c12 >> 26)
    c14 = c14 +% (c13 >> 26)
    c15 = c15 +% (c14 >> 26)
    c16 = c16 +% (c15 >> 26)
    c17 = c17 +% (c16 >> 26)
    c18 = c18 +% (c17 >> 26)
    c19 = c18 >> 26
    c0 = c0 +% (c10 & MASK) *% 15632
    c1 = c1 +% (c11 & MASK) *% 15632 +% (c10 & MASK) *% 1024 +% (c0 >> 26)
    c2 = c2 +% (c12 & MASK) *% 15632 +% (c11 & MASK) *% 1024 +% (c1 >> 26)
    c3 = c3 +% (c13 & MASK) *% 15632 +% (c12 & MASK) *% 1024 +% (c2 >> 26)
    c4 = c4 +% (c14 & MASK) *% 15632 +% (c13 & MASK) *% 1024 +% (c3 >> 26)
    c5 = c5 +% (c15 & MASK) *% 15632 +% (c14 & MASK) *% 1024 +% (c4 >> 26)
    c6 = c6 +% (c16 & MASK) *% 15632 +% (c15 & MASK) *% 1024 +% (c5 >> 26)
    c7 = c7 +% (c17 & MASK) *% 15632 +% (c16 & MASK) *% 1024 +% (c6 >> 26)
    c8 = c8 +% (c18 & MASK) *% 15632 +% (c17 & MASK) *% 1024 +% (c7 >> 26)
    c9 = c9 +% (c19 & MASK) *% 15632 +% (c18 & MASK) *% 1024 +% (c8 >> 26)
    # what is left above 2**260: the last carry and c19 * 1024
    top = (c9 >> 26) +% c19 *% 1024
    return carry((c0 & MASK) +% top *% 15632, (c1 & MASK) +% top *% 1024, c2 & MASK, c3 & MASK, c4 & MASK, c5 & MASK, c6 & MASK, c7 & MASK, c8 & MASK, c9 & MASK)

def product(a: Fe, b: Fe) -> Fe:
    c0 = a.a *% b.a
    c1 = a.a *% b.b +% a.b *% b.a
    c2 = a.a *% b.c +% a.b *% b.b +% a.c *% b.a
    c3 = a.a *% b.d +% a.b *% b.c +% a.c *% b.b +% a.d *% b.a
    c4 = a.a *% b.e +% a.b *% b.d +% a.c *% b.c +% a.d *% b.b +% a.e *% b.a
    c5 = a.a *% b.f +% a.b *% b.e +% a.c *% b.d +% a.d *% b.c +% a.e *% b.b +% a.f *% b.a
    c6 = a.a *% b.g +% a.b *% b.f +% a.c *% b.e +% a.d *% b.d +% a.e *% b.c +% a.f *% b.b +% a.g *% b.a
    c7 = a.a *% b.h +% a.b *% b.g +% a.c *% b.f +% a.d *% b.e +% a.e *% b.d +% a.f *% b.c +% a.g *% b.b +% a.h *% b.a
    c8 = a.a *% b.i +% a.b *% b.h +% a.c *% b.g +% a.d *% b.f +% a.e *% b.e +% a.f *% b.d +% a.g *% b.c +% a.h *% b.b +% a.i *% b.a
    c9 = a.a *% b.j +% a.b *% b.i +% a.c *% b.h +% a.d *% b.g +% a.e *% b.f +% a.f *% b.e +% a.g *% b.d +% a.h *% b.c +% a.i *% b.b +% a.j *% b.a
    c10 = a.b *% b.j +% a.c *% b.i +% a.d *% b.h +% a.e *% b.g +% a.f *% b.f +% a.g *% b.e +% a.h *% b.d +% a.i *% b.c +% a.j *% b.b
    c11 = a.c *% b.j +% a.d *% b.i +% a.e *% b.h +% a.f *% b.g +% a.g *% b.f +% a.h *% b.e +% a.i *% b.d +% a.j *% b.c
    c12 = a.d *% b.j +% a.e *% b.i +% a.f *% b.h +% a.g *% b.g +% a.h *% b.f +% a.i *% b.e +% a.j *% b.d
    c13 = a.e *% b.j +% a.f *% b.i +% a.g *% b.h +% a.h *% b.g +% a.i *% b.f +% a.j *% b.e
    c14 = a.f *% b.j +% a.g *% b.i +% a.h *% b.h +% a.i *% b.g +% a.j *% b.f
    c15 = a.g *% b.j +% a.h *% b.i +% a.i *% b.h +% a.j *% b.g
    c16 = a.h *% b.j +% a.i *% b.i +% a.j *% b.h
    c17 = a.i *% b.j +% a.j *% b.i
    c18 = a.j *% b.j
    return reduce(c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, c16, c17, c18)

def square(a: Fe) -> Fe:
    c0 = a.a *% a.a
    c1 = 2 *% a.a *% a.b
    c2 = 2 *% a.a *% a.c +% a.b *% a.b
    c3 = 2 *% a.a *% a.d +% 2 *% a.b *% a.c
    c4 = 2 *% a.a *% a.e +% 2 *% a.b *% a.d +% a.c *% a.c
    c5 = 2 *% a.a *% a.f +% 2 *% a.b *% a.e +% 2 *% a.c *% a.d
    c6 = 2 *% a.a *% a.g +% 2 *% a.b *% a.f +% 2 *% a.c *% a.e +% a.d *% a.d
    c7 = 2 *% a.a *% a.h +% 2 *% a.b *% a.g +% 2 *% a.c *% a.f +% 2 *% a.d *% a.e
    c8 = 2 *% a.a *% a.i +% 2 *% a.b *% a.h +% 2 *% a.c *% a.g +% 2 *% a.d *% a.f +% a.e *% a.e
    c9 = 2 *% a.a *% a.j +% 2 *% a.b *% a.i +% 2 *% a.c *% a.h +% 2 *% a.d *% a.g +% 2 *% a.e *% a.f
    c10 = 2 *% a.b *% a.j +% 2 *% a.c *% a.i +% 2 *% a.d *% a.h +% 2 *% a.e *% a.g +% a.f *% a.f
    c11 = 2 *% a.c *% a.j +% 2 *% a.d *% a.i +% 2 *% a.e *% a.h +% 2 *% a.f *% a.g
    c12 = 2 *% a.d *% a.j +% 2 *% a.e *% a.i +% 2 *% a.f *% a.h +% a.g *% a.g
    c13 = 2 *% a.e *% a.j +% 2 *% a.f *% a.i +% 2 *% a.g *% a.h
    c14 = 2 *% a.f *% a.j +% 2 *% a.g *% a.i +% a.h *% a.h
    c15 = 2 *% a.g *% a.j +% 2 *% a.h *% a.i
    c16 = 2 *% a.h *% a.j +% a.i *% a.i
    c17 = 2 *% a.i *% a.j
    c18 = a.j *% a.j
    return reduce(c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15, c16, c17, c18)

def squares(a: Fe, times: int) -> Fe:
    for _ in range(times): a = square(a)
    return a

# 1 / a = a ** (P - 2), whose bits are 223 ones, 0, 22 ones, 0000101101
def invert(a: Fe) -> Fe:
    x2 = square(a) * a
    x3 = square(x2) * a
    x6 = squares(x3, 3) * x3
    x9 = squares(x6, 3) * x3
    x11 = squares(x9, 2) * x2
    x22 = squares(x11, 11) * x11
    x44 = squares(x22, 22) * x22
    x88 = squares(x44, 44) * x44
    x176 = squares(x88, 88) * x88
    x220 = squares(x176, 44) * x44
    x223 = squares(x220, 3) * x3
    t = squares(squares(x223, 23) * x22, 5) * a
    return squares(squares(t, 3) * x2, 2) * a

def fe(x: BigInt) -> Fe:
    d = [u64(int(x >> 26 * k & 0x3FFFFFF)) for k in range(10)]
    return Fe(d[0], d[1], d[2], d[3], d[4], d[5], d[6], d[7], d[8], d[9])
def number(a: Fe) -> BigInt:
    n = big(0)
    for d in [a.j, a.i, a.h, a.g, a.f, a.e, a.d, a.c, a.b, a.a]: n = (n << 26) + int(d)
    return n % P

ZERO, ONE = fe(big(0)), fe(big(1))
GX = fe(big("79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798", 16))
GY = fe(big("483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8", 16))
BETA = fe(big("7ae96a2b657c07106e64479eac3434e99cf0497512f58995c1396c28719501ee", 16))

# A point of the curve y^2 = x^3 + 7: (x / z^2, y / z^3). `none` is the point at infinity
struct Point:
    x: Fe
    y: Fe
    z: Fe
    none: bool = False

    def double(self) -> Point:
        a = square(self.x)
        b = square(self.y)
        c = square(b)
        d = square(self.x + b) - a - c
        d = d + d
        e = a + a + a
        x = square(e) - d - d
        c = c + c
        c = c + c
        yz = self.y * self.z
        return Point(x, e * (d - x) - c - c, yz + yz, self.none)

    def __add__(self, o: Point) -> Point:
        if o.none: return self
        if self.none: return o
        z1z1, z2z2 = square(self.z), square(o.z)
        u1, s1 = self.x * z2z2, self.y * o.z * z2z2
        h = o.x * z1z1 - u1
        r = o.y * self.z * z1z1 - s1
        z = self.z * o.z * h
        if z.a & 0xFF == 0 or z.a & 0xFF == 0x2F:        # may be 0 or P: look closely
            if h.is_zero(): return self.double() if r.is_zero() else INFINITY
        hh = square(h)
        hhh = h * hh
        v = u1 * hh
        x = square(r) - hhh - v - v
        return Point(x, r * (v - x) - s1 * hhh, z)

    def __neg__(self) -> Point: return Point(self.x, ZERO - self.y, self.z, self.none)

    # k times this point: k is split into two halves, k = k1 + k2 * lambda (mod N), that share the doublings
    def __mul__(self, k: BigInt) -> Point:
        negative1, k1, negative2, k2 = split(k)
        p1, p2, d = INFINITY, INFINITY, self
        bits1, bits2 = words(k1), words(k2)
        for i in range(max(k1.bit_length(), k2.bit_length())):
            if bits1[i >> 5] >> (i & 31) & 1 == 1: p1 = p1 + d
            if bits2[i >> 5] >> (i & 31) & 1 == 1: p2 = p2 + d
            d = d.double()
        if negative1: p1 = -p1
        if negative2: p2 = -p2
        p2.x = p2.x * BETA
        return p1 + p2

    # The same point with z = 1
    def affine(self) -> Point:
        i = invert(self.z)
        ii = square(i)
        return Point(self.x * ii, self.y * ii * i, ONE)

INFINITY = Point(ZERO, ONE, ZERO, True)

def words(x: BigInt) -> list[int]: return [int(x >> 32 * k & 0xFFFFFFFF) for k in range(5)]

def nearest(a: BigInt, b: BigInt) -> BigInt: return (a + b // 2) // b

def split(k: BigInt) -> (bool, BigInt, bool, BigInt):
    c1 = nearest(A1 * k, N)
    c2 = nearest(-B1 * k, N)
    k1 = (k - c1 * A1 - c2 * A2) % N
    k2 = (-c1 * B1 - c2 * A1) % N
    negative1, negative2 = k1.bit_length() > 128, k2.bit_length() > 128
    return (negative1, N - k1 if negative1 else k1, negative2, N - k2 if negative2 else k2)

def main():
    p = Point(GX, GY, ONE)
    for _ in range(int(sys.argv[1])): p = (p * KEY).affine()
    print(f"{number(p.x):x},{number(p.y):x}")
main()
