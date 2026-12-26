# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def go(shared: P):
    parallel for i in range(1000):
        m = M()
        def link(p: P): m.ps.append(p)
        link(shared)
        m.ps[0].n += 1
go(P())
