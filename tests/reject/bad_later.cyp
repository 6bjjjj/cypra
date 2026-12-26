# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def mk(p: P) -> M: return M(p)
def put(m: M, p: P): m.ps.append(p)
def go(shared: P):
    parallel for i in range(1000):
        a = P()
        m = mk(a)
        k = M()
        k.ps = m.ps
        put(m, shared)
        k.ps[0].n += 1
go(P())
