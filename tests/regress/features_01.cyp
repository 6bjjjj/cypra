# EXPECTED: 2 6 5 7 (at every optimisation level)
# ACTUAL:   1 6 5 -6 at the default -O3: strict aliasing, a field reached through a base-class and a subclass reference is two C struct types (right with --fast)
class A:
    n: int
    f: float = 0
class B(A):
    m: int = 0
class D(B):
    k: int = 0
def f(a: A, b: B) -> int:
    b.n = 1
    a.n = 2
    return b.n
def g(a: A, b: D, n: int) -> int:
    t = 0
    for i in range(n):
        b.n = i
        a.n += 1
        t += b.n
    return t
class L:
    xs: list[int]
class L2(L):
    y: int = 0
def h(a: L, b: L2) -> int:
    b.xs = [1]
    a.xs = [5]
    return b.xs[0]
trait T:
    def v(self) -> int
class C(T):
    n: int
    def v(self): return self.n
class E(C):
    q: int = 0
def k(c: C, e: E, t: T) -> int:
    e.n = 6
    c.n = 7
    return t.v() if e.n == 7 else -e.n
def main():
    b = B(0)
    d = D(0)
    l = L2([0])
    e = E(1)
    print(f(b, b), g(d, d, 3), h(l, l), k(e, e, e), "expected 2 6 5 7")
main()
