# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def mk(m: M, p: P) -> M:
    m.ps.append(p)
    r = M()
    r.ps = m.ps
    return r
shared = P()
parallel for i in range(1000):
    r = mk(M(), shared)
    r.ps[0].n += 1
