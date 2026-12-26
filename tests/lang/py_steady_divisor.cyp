# x % n and x // n in loops that leave n alone: the compiler divides once in front of the loop (cgen/steady.rs)
import random

BIG = 9223372036854775807
edges = [0, 1, 2, 3, 5, 6, 7, 9, 10, 40, 63, 64, 65, 255, 256, 1000, 1000003, 2147483647, 2147483648, 4294967295, 4294967296, 4294967297, 1000000007, 10**18, 3037000500, BIG // 2, BIG - 1, BIG]

def rests(xs: list[int], n: int) -> list[int]:
    out: list[int] = []
    for x in xs: out.append(x % n)
    return out
def quotients(xs: list[int], n: int) -> list[int]: return [x // n for x in xs]
def both(xs: list[int], n: int) -> int:
    h = 0
    i = 0
    while i < len(xs):
        x = xs[i]
        q, r = x // n, x % n
        if abs(x) < 2**61 and abs(n) < 2**61: assert q * n + r == x
        assert 0 <= r < n if n > 0 else n < r <= 0
        h = (h * 31 + (q & 0xFFFF) + r % 1000) % 1000003
        i += 1
    return h

random.seed(7)
for n in edges[1:] + [-e for e in edges[1:]]:
    xs = edges + [-e for e in edges]
    for k in (1, 2, 3, 1000, BIG // abs(n) - 1, BIG // abs(n)):
        for d in (-1, 0, 1):
            m = k * (abs(n) // 2 if k > 3 else abs(n)) if k <= BIG // abs(n) else k
            if m < BIG: xs.append(m + d)
    xs += [random.randrange(BIG) >> random.randrange(63) for _ in range(50)]
    print(n, both(xs, n), sum(r % 9973 for r in rests(xs, n)), sum(q % 9973 for q in quotients(xs, n)))

# a divisor of 0 is only an error when it is used
def count(xs: list[int], n: int) -> str:
    done = 0
    try:
        for x in xs:
            if x > 2: done += x % n
            done += 1
        return f"{done}"
    except ZeroDivisionError: return f"stopped after {done}"
print(count([], 0), count([1, 2], 0), count([1, 2, 3, 4], 0), count([1, 2, 3, 4], 3))
def halves(x: int, n: int) -> int:
    k = 0
    while x > 0 and k < 5:
        x //= n
        k += 1
    return k
print(halves(100, 3), halves(100, 1), halves(0, 0))

# divisors that do change
class Wheel:
    def __init__(self, n: int):
        self.n = n
        self.items = [1, 2, 3]
    def grow(self): self.n += 1
    def walk(self) -> list[int]:
        out: list[int] = []
        for x in range(20, 30):
            out.append(x % self.n)
            if x % 4 == 0: self.grow()
        return out
    def steady(self) -> int: return sum(x * x % self.n for x in range(1000)) + sum(x % len(self.items) for x in range(100))
w = Wheel(3)
print(w.walk(), w.n, w.steady())
def two(a: Wheel, b: Wheel) -> list[int]:
    out: list[int] = []
    for x in range(10):
        out.append(100 % a.n)
        b.n = x + 2
    return out
print(two(w, Wheel(9)), two(w, w))
class Fast(Wheel):
    def grow(self): self.n += 5
def through_base(a: Fast, b: Wheel) -> list[int]:
    out: list[int] = []
    for x in range(5):
        out.append(1000 % a.n)
        b.grow()
    return out
f = Fast(4)
print(through_base(f, f), f.n)

def growing(xs: list[int]) -> list[int]:
    out: list[int] = []
    for i in range(8):
        out.append(50 % len(xs))
        if i % 3 == 0: xs.append(i)
    return out
def growing_twice(xs: list[int], ys: list[int]) -> list[int]:
    out: list[int] = []
    for i in range(8):
        out.append(50 % len(xs))
        ys.append(i)
    return out
def add(xs: list[int]): xs.append(0)
def growing_elsewhere(xs: list[int]) -> int:
    t = 0
    for i in range(8):
        t += 77 % len(xs)
        add(xs)
    return t
a = [1, 2]
print(growing(a), growing_twice(a, a), growing_twice(a, [1]), growing_elsewhere(a), len(a))

modulus = 7
def change():
    global modulus
    modulus += 2
def outer() -> list[int]:
    out: list[int] = []
    for i in range(5):
        out.append(100 % modulus)
        change()
    return out
def still() -> int:
    t = 0
    for i in range(1000): t += i * i % modulus
    return t
print(outer(), still())
def nested(n: int) -> list[int]:
    out: list[int] = []
    def bump():
        nonlocal n
        n += 3
    for i in range(5):
        out.append(100 % n)
        bump()
    return out
print(nested(4))
def loops(n: int, m: int) -> int:
    t = 0
    for i in range(20):
        for j in range(20):
            t += (i * j) % n + j // m
            for k in (1, 2):
                t += (t + k) % m
        m = m % 5 + 2
    else: t = t % n * 1000 + t % m
    return t
print(loops(7, 3), loops(-7, 9), [loops(n, m) for n in (2, 5) for m in (1, 4)])
def digits(x: int, base: int) -> str:
    s = ""
    while x:
        s = "0123456789abcdefghijklmnopqrstuvwxyz"[x % base] + s
        x //= base
    return s or "0"
print([digits(BIG, b) for b in (2, 3, 7, 10, 16, 36)], digits(0, 10))
def walrus(n: int) -> list[int]:
    out: list[int] = []
    i = 0
    while (r := 97 % n) != 0 and i < 9:
        out.append(r)
        if i > 2: n += 1
        i += 1
    return out
print(walrus(10))
def lazily(n: int):
    for x in range(6):
        yield x * 100 % n
        n += 1
print(list(lazily(7)))
def caught(xs: list[int], n: int) -> int:
    t = 0
    for x in xs:
        try:
            t += x // n
            if x == 3: raise ValueError("three")
        except ValueError:
            t += 100
        except ZeroDivisionError:
            t -= 1
        finally: t += x % 7
    return t
print(caught([1, 2, 3, 4], 2), caught([1, 2, 3, 4], 0))

# the divisor is a variable of the loop itself, with a value left over from an earlier loop
def combs(n: int) -> list[int]:
    out: list[int] = []
    for d in [1557, 1617]:
        for i in range(n): out.append(i % d)
    for d in [225, 556, 3]:
        for i in range(n): out.append(i % d + i // d)
    return out
v = combs(700)
print(len(v), sum(v), v[1400 + 225], v[-1])
def trial(n: int) -> list[int]:
    d = 1000
    found = [n % d, n // d]
    for d in range(2, n):
        if n % d == 0: found.append(d)
    for i, d in enumerate([4, 5, 6]): found.append(n % d + i)
    for (a, d) in [(9, 2), (9, 4)]: found.append(a % d)
    for a, d in zip([7, 8], [3, 5]): found.append(a // d)
    found += [n % d for d in (7, 8, 9)] + [n % d * e for d in (5, 6) for e in range(1, 3)]
    for d in {2: "x", 3: "y"}: found.append(n % d)
    for e, d in {1: 4, 2: 5}.items(): found.append(n % d - e)
    return found
print(trial(60), trial(97))
def primes(limit: int) -> int:
    known = [2]
    for n in range(3, limit, 2):
        for p in known:
            if n % p == 0: break
            if p * p > n:
                known.append(n)
                break
        else: known.append(n)
    return len(known)
print(primes(10000))
def gcd(a: int, b: int) -> int:
    while b: a, b = b, a % b
    return a
print([gcd(a, b) for a in (12, 18, 1000000007) for b in (8, 27, 0, 97)])

# the header of a loop changes the divisor: when it is evaluated, or between the rounds
class Meter:
    def __init__(self, n: int):
        self.n = n
        self.items = [1, 2]
    def grow(self, k: int) -> int:
        self.n += k
        self.items.append(k)
        return 5
    def ticks(self, k: int):
        for i in range(k):
            yield i * 100
            self.n += 1
            self.items.append(i)
    def header(self) -> list[int]:
        out: list[int] = []
        for i in range(self.grow(3)): out.append(100 % self.n + 50 % len(self.items))
        for x in [self.grow(4), 90, 91]: out.append(x % self.n)
        i = 0
        while i < self.grow(1):
            out.append(1000 % self.n)
            i += 1
        return out
    def between(self) -> list[int]:
        out: list[int] = []
        for x in self.ticks(5): out.append(x % self.n + 77 % len(self.items))
        return out + [x // self.n for x in self.ticks(3)]
print(Meter(6).header(), Meter(6).between())
def inline(n: int) -> list[int]:
    out: list[int] = []
    for i in range(n := n + 3): out.append(50 % n)
    for x in [y * (n := 9) for y in range(3)]: out.append(x % n + 50 % n)
    while (n := n + 1) < 13: out.append(50 % n)
    return out
print(inline(4))

# a divisor that is only known to be more than 0 where it is used
def guarded(xs: list[int]) -> int:
    t = 0
    for a in range(4):
        i = 0
        while i < 3:
            t = t * 3 + (xs[i] % a if a != 0 else 54) + (xs[i] // a if a > 0 else 1)
            i += 1
    return t
print(guarded([10, 11, 12]))
