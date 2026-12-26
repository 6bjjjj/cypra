# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(p: P, m: M):
    m.k = 1
    m.ps = [p]
shared = P()
parallel for i in range(1000):
    m = M()
    link(shared, m)
    m.ps[0].xs.append(i)
