class P:
    n: int = 0
    xs: list[int] = []
class M:
    p: P? = None
    ps: list[P] = []
    k: int = 0
def link(m: M, p: P): m.p = p
parallel for i in range(100):
    m = M()
    link(m, P())
    if m.p is not None: m.p.n += 1
