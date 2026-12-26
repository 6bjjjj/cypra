# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(d: int, a: M, b: M, p: P):
    if d == 0: a.ps.append(p)
    else: link(d - 1, b, a, p)
shared = P()
parallel for i in range(1000):
    a = M()
    b = M()
    link(3, a, b, shared)
    b.ps[0].n += 1
