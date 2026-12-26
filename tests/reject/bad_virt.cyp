# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
class A:
    def f(self, m: M, p: P): pass
class B(A):
    def f(self, m: M, p: P): m.ps.append(p)
def pick(i: int) -> A: return B() if i >= 0 else A()
shared = P()
parallel for i in range(1000):
    m = M()
    pick(i).f(m, shared)
    m.ps[0].n += 1
