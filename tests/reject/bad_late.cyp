# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(m: M, p: P): m.p = p
class Box:
    p: P? = None
def go(shared: P):
    parallel for i in range(1000):
        b = P()
        m = M()
        link(m, b)
        w = Box(b)
        w.p = shared
        q = w.p
        if q is not None: q.n += 1
go(P())
