# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(m: M, p: P):
    t = m.ps
    u = t
    v = p
    u.append(v)
shared = P()
parallel for i in range(1000):
    m = M()
    link(m, shared)
    m.ps[0].n += 1
