# Integers at the limits of their types: what is computed without a check must be what the check would let pass.
BIG = 9223372036854775807
def tried(f):
    try: print(f())
    except OverflowError as e: print("OverflowError:", e)
    except IndexError as e: print("IndexError:", e)
def corner(xs: list[int], y: int, w: int) -> int:
    s = 0
    for x in range(3): s += xs[y * w + x]
    return s
def flat(xs: list[int], h: int, w: int) -> int:
    s = 0
    for y in range(h):
        for x in range(w):
            i = y * w + x
            s += xs[i]
    return s
def climb(i: int) -> int:
    n = 0
    while i > 0:
        i += 1
        n += 1
        if n > 5: break
    return i
def half(a: int, b: int) -> int: return (a + b) // 2
def squares(n: int) -> int:
    s = 0
    for i in range(n): s += i * i
    return s
def small(xs: list[u8]) -> list[u8]:
    out: list[u8] = []
    for x in xs: out.append(x + 1)
    return out
def narrow(a: int) -> u8:
    if a < 0 or a > 256: return 0
    return u8(a)
def signs(a: i32) -> i32:
    if a < 0: return -a
    return a - 1
def mixed(a: u64, b: int) -> bool: return a > b
def rest(a: int, n: int) -> tuple[int, int]:
    if n > 0: return a % n, a // n
    return -1, -1
def stairs(xs: list[int], n: int) -> int:
    s = 0
    for i in range(n):
        for j in range(i * n, i * n + n): s += xs[j]
    return s
def far(xs: list[int], start: int) -> int:
    s = 0
    for i, x in enumerate(xs, start): s += x * (i & 1)
    return s
def main():
    xs = list(range(12))
    print(corner(xs, 3, 3), flat(xs, 3, 4), stairs(xs, 3))
    tried(lambda: corner(xs, BIG // 2, 3))
    tried(lambda: corner(xs, 4, 3))
    tried(lambda: corner(xs, -1, 3))
    tried(lambda: flat(xs, BIG // 4, BIG // 4))
    tried(lambda: flat(xs, 4, 4))
    tried(lambda: flat(xs, -4, 4))
    print(climb(1), climb(BIG - 7))
    tried(lambda: climb(BIG - 2))
    print(half(3, 8), half(-3, -8), half(-3, 2))
    tried(lambda: half(BIG, 1))
    print(squares(1000))
    tried(lambda: BIG * 2)
    print([int(x) for x in small([1, 2, 254])])
    tried(lambda: small([1, 255, 2]))
    print(narrow(-1), narrow(0), narrow(255))
    tried(lambda: narrow(256))
    print(signs(5), signs(-5), signs(-2147483647))
    tried(lambda: signs(-2147483648))
    print(mixed(18446744073709551615, -1), mixed(0, -1), mixed(5, 5))
    for a in [0, 1, -1, 7, -7, BIG, -BIG - 1]:
        print(a, rest(a, 1), rest(a, 2), rest(a, 7), rest(a, 8), rest(a, BIG), rest(a, 0))
    print(far([1, 2, 3], 2305843009213693952), far([1, 2, 3], -5))
    tried(lambda: far([1, 2, 3], BIG))
main()
