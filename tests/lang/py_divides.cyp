# n % i == 0 is decided without a remainder (cgen/divides.rs); % and // of small numbers divide in 32 bits.
import random
EDGE = [0, 1, 2, 3, 5, 7, 12, 255, 256, 65535, 65536, 46340, 46341, 2147483646, 2147483647, 2147483648, 2147483649, 4294967295, 4294967296, 4294967297, 1 << 53, (1 << 53) + 1, 9223372036854775806, 9223372036854775807]
def tests(a: int, b: int) -> int:
    r = 0
    if a % b == 0: r |= 1
    if a % b != 0: r |= 2
    if 0 == a % b: r |= 4
    if a % b: r |= 8
    if not a % b: r |= 16
    return r
def positive(a: int, b: int) -> tuple[int, int, bool]:
    if a < 0 or b < 1: return 0, 0, False
    return a % b, a // b, a % b == 0
def signed(a: int, b: int) -> tuple[int, int, bool]:
    if b < 1: return 0, 0, False
    return a % b, a // b, a % b == 0
def negative(a: int, b: int) -> bool:
    if b >= 0: return False
    return a % b == 0
def divisors(n: int) -> int:
    c = 0
    for i in range(1, n + 1):
        if n % i == 0: c += 1
    return c
def shares(n: int, lo: int, hi: int, step: int) -> int:
    t = 0
    for i in range(lo, hi, step):
        if n % i == 0: t += i & 1023
        elif (n + 1) % i == 0: t -= 1
    return t
def rests(xs: list[int], n: int) -> list[int]:
    a = b = c = 0
    for x in xs:
        if x % 7 == 0: a += 1
        if n % 5 == 0: b += 1
        if x & 1 and (x & 0xFFFF) % 9 == 3: c += 1
    return [a, b, c]
def digits(n: int) -> int:
    s = 0
    n &= 0xFFFFFFFF
    while n > 0:
        s = s * 7 + n % 10 & 0xFFFFFF
        n //= 10
    return s
def prime(n: int) -> bool:
    if n < 2: return False
    for i in range(2, int(n ** 0.5) + 1):
        if n % i == 0: return False
    return True
def first(n: int) -> int:
    i = 2
    while i * i <= n:
        if not n % i: return i
        i += 1
    return n
def perfect(n: int) -> int: return sum(i for i in range(1, n) if n % i == 0)
def zero(a: int, b: int) -> str:
    try: return "yes" if a % b == 0 else "no"
    except ZeroDivisionError as e: return "ZeroDivisionError"

h = 0
for a in EDGE:
    for b in EDGE[1:]:
        for x, y in ((a, b), (-a, b), (a, -b), (-a, -b)):
            h = (h * 31 + tests(x, y)) % 1000000007
            p, q = positive(x, y), signed(x, y)
            h = (h * 31 + p[0] % 1009 + p[1] % 1013 + int(p[2]) + q[0] % 1009 + q[1] % 1013 + int(q[2]) + int(negative(x, y))) % 1000000007
print(h, tests(-9223372036854775807 - 1, -1), negative(-9223372036854775807 - 1, -1), tests(2147483648, -1), tests(-2147483648, -1))
r = random.Random(5)
for bits in (8, 31, 32, 33, 53, 62):
    k = 0
    for i in range(3000):
        a, b = r.getrandbits(bits) - (1 << bits - 1), r.getrandbits(r.randrange(1, bits + 1)) + 1
        c = a * b if bits < 32 else a
        k = (k * 33 + tests(c, b) + tests(c + 1, b) + signed(a, b)[0] % 97) % 1000000007
    print(bits, k)
print([divisors(n) for n in range(1, 40)], divisors(5040), divisors(100000))
print(shares(720720, 1, 3000, 1), shares(720720, 3000, 1, -1), shares(720720, 7, 3000, 7), shares(2147483647, 1, 50000, 1), shares(2147483648 * 6, 1, 5000, 1), shares(-5040, 1, 5000, 1))
print(rests([r.randrange(-1000, 100000) for i in range(1000)], 35), [digits(n) for n in (0, 7, 1234567890, 4294967295, -1)])
print([n for n in range(200) if prime(n)], first(2147483647), first(999983 * 1000003), first(91), perfect(28), perfect(496))
print(zero(4, 2), zero(4, 3), zero(4, 0), zero(0, 0), zero(1 << 40, 0))
try: print(shares(10, 0, 5, 1))
except ZeroDivisionError as e: print("ZeroDivisionError")
