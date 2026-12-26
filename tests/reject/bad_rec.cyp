# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(d: int, m: M, p: P):
    if d == 0: m.ps.append(p)
    else: link(d - 1, m, p)
shared = P()
parallel for i in range(1000):
    m = M()
    link(3, m, shared)
    m.ps[0].n += 1
