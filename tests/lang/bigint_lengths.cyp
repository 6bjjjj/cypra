# products, squares, & and comparisons of large numbers: every way through cyn_mul (one digit, even and odd lengths, both sides of
# Karatsuba's limit), an operand used twice, operands that others still hold. The expected text was computed by CPython.
import bigint
import zlib
from bigint import BigInt, big

seed = 12345
def rnd() -> int:
    global seed
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed >> 7

# a number of n limbs of 32 bits, whose highest limb is not 0
def make(n: int, kind: int) -> BigInt:
    if n == 0: return big(0)
    if kind == 0: return (big(1) << 32 * n) - 1
    if kind == 1: return big(1) << 32 * n - 32
    if kind == 2: return (big(1) << 32 * n - 1) + 1
    if kind == 3: return (big(0xFFFFFFFF) << 32 * n - 32) + (1 if n > 1 else 0)
    x = big(rnd() | 1)
    for i in range(n - 1): x = (x << 32) + ((rnd() << 16 ^ rnd()) & 0xFFFFFFFF)
    if kind == 5 and n > 3: x = (x >> 64) << 64
    return x

def feed(h: int, s: str) -> int: return (h * 1000003 + zlib.crc32(s.encode())) % 1000000007

def lengths():
    for kind in range(6):
        h = 0
        for na in range(0, 67, 5):
            a = make(na, kind)
            for nb in range(0, 67, 1 if na < 9 or na > 52 else 5):
                b = make(nb, (kind + nb) % 6)
                p = a * b
                q = b * -a
                if p + q != 0: print("signs", na, nb, kind)
                h = feed(h, (p + na).__str__())
                if nb and (p // b != a or p % b != 0): print("division", na, nb, kind)
                if nb and na: h = feed(h, str((p + a - 1) // b) + str((-p - 1) % b))
        print("lengths", kind, h)

def squares():
    h = 0
    for n in list(range(0, 70, 7)):
        for kind in range(6):
            a = make(n, kind)
            m = make(8, 4)
            s = a * a
            t = -a
            if s != a ** 2 or s != bigint.pow(a, 2) or s != t ** 2 or s != a ** big(2) or s != t * t: print("squares", n, kind)
            h = feed(h, str(s))
            h = feed(h, str(pow3(a, m)) + str(pow3(t, m)) + str(a ** 3) + str(t ** 3))
    print("squares", h)
    for v in [0, 1, -1, 2, -2, 3037000499, 3037000500, -3037000500, 4294967296, 9223372036854775807, -9223372036854775807 - 1]:
        print(bigint.pow(v, 2), big(v) ** 2, big(v) ** 0, big(v) ** 1, big(v) ** 3, v * big(v))
def pow3(a: BigInt, m: BigInt) -> BigInt: return bigint.pow(a, 2, m)

def edges() -> list[BigInt]:
    xs: list[BigInt] = []
    for k in [0, 1, 32, 63, 64, 96, 200]:
        for d in [-1, 0, 1]:
            xs.append((big(1) << k) + d)
            xs.append(-((big(1) << k) + d))
    return xs

def pairs():
    xs = edges()
    h = 0
    k = 0
    for a in xs:
        for b in xs:
            h = feed(h, f"{a * b} {a & b} {a | b} {a ^ b} {a + b} {a - b}")
            h = feed(h, f"{int(a < b)}{int(a <= b)}{int(a > b)}{int(a >= b)}{int(a == b)}{int(a != b)}")
            if b != 0: h = feed(h, f"{a // b} {a % b}")
        for i in [0, 1, -1, 2, 255, 65535, 4294967295, 4294967296, 9223372036854775807, -9223372036854775807, -9223372036854775807 - 1, 6148914691236517205]:
            h = feed(h, f"{a * i} {i * a} {a & i} {i & a} {a | i} {i | a} {a ^ i} {a + i} {a - i} {i - a}")
            h = feed(h, f"{int(a < i)}{int(a <= i)}{int(a > i)}{int(a >= i)}{int(a == i)}{int(a != i)}")
        for f in [0.0, -0.0, 1.5, -1.5, 9223372036854775808.0, -9223372036854775808.0, 9223372036854774784.0, 1.8446744073709552e19, 3.402823669209385e38, 1e300, -1e300, 1e400, -1e400, nan]:
            h = feed(h, f"{int(a < f)}{int(a <= f)}{int(a > f)}{int(a >= f)}{int(a == f)}{int(a != f)}")
            k += 1
        h = feed(h, f"{a * -0.0!r} {a * 0.5!r}")
    print("pairs", h, k)
nan = float("nan")

def large():
    h = 0
    for na, nb in [(54, 54), (55, 55), (56, 56), (57, 57), (54, 300), (55, 301), (56, 300), (56, 301), (57, 1000), (1, 1), (2, 2), (110, 112), (900, 902), (1023, 1025)]:
        for kind in [0, 4, 5]:
            a = make(na, kind)
            b = make(nb, 0 if kind == 0 else 4)
            p = a * b
            q = b * a
            if p != q: print("order", na, nb)
            m = big("18446744073709551557")
            if p % m != (a % m) * (b % m) % m: print("modulo", na, nb)
            h = feed(h, f"{p % m} {p >> max(32 * (na + nb) - 90, 0)} {p & 9223372036854775807} {-p & 4294967295}")
            if na == nb and (a * a != a ** 2 or (a + b) ** 2 != a ** 2 + 2 * p + b ** 2): print("binomial", na)
    print("large", h)

# others hold the old value while a name is changed
struct Cell:
    v: BigInt
def sharing():
    x = big(3) ** 90
    c = Cell(x)
    xs = [x, x, -x]
    d = {"é": x, "ص": -x}
    old = x
    for i in range(7):
        x *= 4294967299
        xs[0] *= x
        c.v = c.v * 10 + c.v
        d["ص"] *= 2 * i + 1
        x **= 2
    print(old == big(3) ** 90, xs[1] == old, xs[2] == -old, d["é"] == old)
    print(x % 1000000007, xs[0] % 1000000007, c.v, d["ص"])
    y = big(5) ** 60
    z = y * 1
    w = 1 * y
    z += 1
    w *= 0
    print(y, z, w, y & y, (y & 0), y * 0 == 0)

def main():
    lengths(); squares(); pairs(); large(); sharing()
main()
