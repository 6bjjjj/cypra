# error: data race
class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(a: M, b: P, c: list[M]):
    a.p = b
    c.append(a)
shared = P()
parallel for i in range(1000):
    c: list[M] = []
    link(M(), shared, c)
    q = c[0].p
    if q is not None: q.n += 1
