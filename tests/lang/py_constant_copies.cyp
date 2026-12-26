# Functions with constant arguments get versions of their own (cgen/special.rs): what the constants decide is gone, everything else stays.
WHITE = 8
BLACK = 16
class Count:
    def __init__(self) -> None:
        self.n = 0
        self.log: list[str] = []
    def hit(self, k: int) -> bool:
        self.n += k
        return k > 1
def inline(f): return f
@inline
def walk(c: Count, xs: list[int], us: int, noisy: bool) -> int:
    them = us ^ 24
    up = 16 if us == WHITE else -16
    total = 0
    for x in xs:
        if noisy: c.log.append(f"{x}{'w' if us == WHITE else 'b'}")
        if us == WHITE and x % 2 == 0: total += x * up
        elif them == WHITE or c.hit(x): total -= up
        if not noisy and x > 5: break
    else: total += 1000
    while us == BLACK and total > 50: total -= them * 3
    return total
def white(c: Count, xs: list[int], noisy: bool) -> int: return walk(c, xs, WHITE, noisy)
def black(c: Count, xs: list[int], noisy: bool) -> int: return walk(c, xs, BLACK, noisy)
def set_inside(n: int, k: int) -> list[int]:        # the parameter changes
    out: list[int] = []
    for i in range(3):
        if k == 2: out.append(n)
        k += 1
        out.append(k * n)
    return out
def down(n: int, first: bool) -> int:               # calls itself with a constant
    if first: print("down from", n)
    if n <= 0: return 0
    total = 0
    for i in range(2):
        if first: total += i * 100
        total += down(n - 1, False)
    return total + n
def zero(n: int, by: int) -> int:
    total = 0
    for i in range(n):
        if by == 0: total += i
        else: total += i // by
    return total
def nothing(n: int, by: int) -> int: return n // by if n > 3 else -1
def defaults(xs: list[int], step: int = 1, twice: bool = False, name: str = "x") -> str:
    out = name
    for x in xs:
        if twice: out += str(x * 2)
        if step == 1: out += "."
        else: out += "-" * step
        out += str(x)
    return out
c = Count()
for xs in ([1, 2, 3], [4, 6, 8, 1], [], [9, 1, 1]):
    print(white(c, xs, True), black(c, xs, False), walk(c, xs, WHITE, False), walk(c, xs, BLACK, True), walk(c, xs, len(xs), len(xs) == 3), c.n)
print("".join(c.log))
print(set_inside(5, 2), set_inside(5, 0), set_inside(5, 7))
print(down(4, True), down(2, False))
print(zero(5, 0), zero(9, 2), zero(9, -2), nothing(2, 0), nothing(9, 2))
try: nothing(4, 0)
except ZeroDivisionError: print("ZeroDivisionError")
print(defaults([1, 2]), defaults([3], 2), defaults([3, 4], 0, True), defaults([5], twice=True, name="y"))
f = walk
print(f(c, [1, 2, 3, 4, 5, 6, 7], WHITE, True), f(c, [2, 3], BLACK, False))
