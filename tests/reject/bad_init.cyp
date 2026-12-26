# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
class H:
    p: P
    def __init__(self, m: M, p: P):
        self.p = p
        m.ps.append(p)
shared = P()
parallel for i in range(1000):
    m = M()
    h = H(m, shared)
    m.ps[0].n += 1
