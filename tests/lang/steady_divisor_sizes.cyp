# numbers of all sizes, and what only Cypra reports (cgen/steady.rs, bg_inv in gen.h)
def signed[T](xs: list[T], n: T) -> list[str]:
    out: list[str] = []
    for x in xs:
        try: out.append(f"{x // n}:{x % n}")
        except (OverflowError, ZeroDivisionError) as e: out.append(repr(e))
    return out
least = -9223372036854775807 - 1
print(signed([least, least + 1, 0, 9223372036854775807], -1))
print(signed([least, least + 1, -1, 0, 1, 9223372036854775807], least))
print(signed([least, -1, 0, 9223372036854775807], 9223372036854775807))
print(signed([least, 5], 0), signed([least, least + 1, -8, 8], 3))
i8s: list[i8] = [-128, -127, -3, -1, 0, 1, 100, 127]
for n in [1, 2, 3, 7, 127, -1, -2, -128, 0]: print(n, signed(i8s, i8(n)))
i32s: list[i32] = [-2147483648, -5, 0, 5, 2147483647]
for n in [1, 10, 2147483647, -1, -2147483648]: print(n, signed(i32s, i32(n)))
u8s: list[u8] = [0, 1, 99, 128, 255]
for n in [1, 3, 128, 255, 0]: print(n, signed(u8s, u8(n)))
u32s: list[u32] = [0, 1, 99, 2147483648, 4294967295]
for n in [1, 3, 65536, 2147483648, 4294967295]: print(n, signed(u32s, u32(n)))
top: u64 = 18446744073709551615
u64s: list[u64] = [0, 1, 99, 9223372036854775807, 9223372036854775808, top - 1, top]
for n in [u64(1), u64(2), u64(3), u64(4294967296), u64(9223372036854775807), u64(9223372036854775808), top - 1, top, u64(0)]: print(n, signed(u64s, n))

# mixed: the divisor has fewer bits than the number, and the other way round
def mixed(xs: list[int], a: u8, b: i32, c: u32) -> int:
    t = 0
    for x in xs: t += x % a + x // b + x % c
    return t
print(mixed([1000, -1000, 123456789012], 200, -77, 4000000000))
struct Ring:
    size: int
    at: int = 0
    def next(self, n: int) -> int:
        for _ in range(n): self.at = (self.at + 1) % self.size
        return self.at
    def widen(self, n: int) -> list[int]:
        out: list[int] = []
        for _ in range(n):
            out.append(100 % self.size)
            self.size += 1
        return out
r = Ring(7)
print(r.next(100), r.widen(4), r)

# against the ordinary division, for many numbers
@inline
def plain(x: int, n: int) -> (int, int):
    m = n                      # assigned in the loop below, so there is no reciprocal
    return x // m, x % m
def check(seed: u64) -> int:
    s = seed
    good = 0
    for _ in range(3000):
        s ^= s << 13
        s ^= s >> 7
        s ^= s << 17
        n = int(s >> 1) >> int(s % 63)
        if n == 0: n = 1
        xs: list[int] = []
        t = s
        for k in range(20):
            t = t *% 6364136223846793005 +% 1442695040888963407
            xs.append(int(t >> 1) >> k * 3)
        q = 9223372036854775807 // n
        xs += [q, q * n, q * n - 1, n, n - 1, 0]
        for x in xs:
            a, b = x // n, x % n
            assert (a, b) == plain(x, n)
            assert a * n + b == x and 0 <= b < n
            good += 1
        m = -n
        for x in xs:
            a, b = x // m, -x % m
            assert (a, b) == (plain(x, m)[0], plain(-x, m)[1])
            good += 1
    return good
print(check(88172645463325252))
# a divisor that went through a float is another number
def rounded(xs: list[int], n: int) -> int:
    t = 0
    for x in xs: t += x % int(float(n)) - x % n
    return t
print(rounded([9007199254740993, 5], 9007199254740993))
def narrowed(xs: list[int], n: int) -> str:
    t = 0
    try:
        for x in xs: t += int(u8(x) % u8(n))
    except OverflowError as e: return f"{t} {e}"
    return f"{t}"
print(narrowed([200, 100], 7), narrowed([200, 300], 7), narrowed([200], 300), narrowed([], 300), narrowed([200], -7))
