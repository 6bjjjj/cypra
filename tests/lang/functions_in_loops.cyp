# small functions inside of loops
from math import sqrt, floor
def at(i, j): return 1.0 / ((i + j) * (i + j + 1) // 2 + i + 1)
def square(x: int) -> int: return x * x
def twice(x: int) -> int: return square(x) + square(x + 1)
def dist(ax: float, ay: float, bx: float, by: float) -> float:
    dx = ax - bx
    dy = ay - by
    return sqrt(dx * dx + dy * dy)
def clamp(v: int, lo: int, hi: int) -> int: return lo if v < lo else hi if v > hi else v
def change(x: int, y: int) -> int:
    x = x + y
    y = x * 2
    x = y - x
    return x
def swap(a: int, b: int) -> int: return a * 100 + b
def pos(n: int, i: int, j: int) -> int: return i * n + j
def div(a: int, b: int) -> int: return a // b
def first(v: list[int], i: int) -> int: return v[i]
def fact(n: int) -> int: return 1 if n < 2 else n * fact(n - 1)
def even(n: int) -> bool: return n % 2 == 0
class P:
    def __init__(self, x: float, w: int):
        self.x = x
        self.w = w
    def weight(self) -> int: return self.w * 2
    def scaled(self, k: float) -> float: return self.x * k
class Q(P):
    def weight(self) -> int: return self.w * 3
    def extra(self) -> int: return self.w + 1
def heavy(p: P) -> int: return p.w * 10
struct S:
    a: int
    b: int
    def sum(self) -> int: return self.a + self.b
def matrix(a: list[int], n: int) -> int:
    t = 0
    for i in range(n):
        for j in range(n): t += a[pos(n, i, j)] * a[pos(n, j, i)]
    return t
def total(n: int) -> float:
    s = 0.0
    for i in range(n):
        for j in range(n): s += at(i, j) * (j + 1)
    return s
def main():
    print(matrix([(i * 7) % 13 for i in range(900)], 30), total(60))
    n = 5
    s = 0
    for i in range(40): s += twice(i) - clamp(i * 3 - 20, 0, 50) + change(i, n) + change(n, i)
    print(s, n)
    for x in range(3): print(swap(x, x + 1), swap(x + 1, x), swap(n, (n := n + 1)), swap((n := n + 1), n))
    xs = [0.5 * i for i in range(60)]
    print(sum(dist(x, 1.0, 2.0, x) for x in xs), max([dist(x, x, 0.0, 0.0) for x in xs]))
    print([square(v) for v in range(20)][-1], sum(square(v) for v in range(1000)), [v for v in range(50) if even(v)][-1])
    ps = [P(1.5, 2), Q(2.5, 3), P(0.5, 4)]
    print([p.weight() for p in ps], [heavy(p) for p in ps], [p.scaled(2.0) for p in ps], [q.extra() for q in [Q(1.0, 5)]], [heavy(q) for q in [Q(1.0, 6)]])
    print([fact(k) for k in range(6)])
    v = [3, 1, 2]
    for i in range(5):
        try: print(first(v, i), div(10, i - 1))
        except IndexError as e: print("index", e)
        except ZeroDivisionError as e: print("zero", e)
    big = 2 ** 40
    try:
        for i in range(30): big = square(big) + i
    except OverflowError: print("overflow", big)
    count = 0
    def bump() -> int:
        nonlocal count
        count += 1
        return count
    for i in range(4): print(swap(count, bump()), swap(bump(), count))
main()
