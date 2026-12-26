# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(m: M, p: P): m.p = p
shared = P()
parallel for i in range(1000):
    m = M()
    link(m, shared)
    if m.p is not None: m.p.n += 1
